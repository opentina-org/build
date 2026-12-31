#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise the image recipe and inspect GPT p4 without building firmware."""

import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


REPO = Path(__file__).resolve().parents[1]
MIB = 1024 * 1024


def check_image(board, length, expected_mib):
    """Pack a sparse rootfs and check its last bytes in the image."""
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        shutil.copy2(REPO / "build.sh", tree)
        for name in ("configs", "scripts"):
            shutil.copytree(REPO / name, tree / name)
        firmware = tree / "sources/awbin/bin/a733" / board
        firmware.mkdir(parents=True)
        (firmware / "boot0_sdcard.fex").write_bytes(b"boot0")
        out = tree / "output" / board
        (out / "root/boot").mkdir(parents=True)
        (out / "root/boot/vmlinuz").write_bytes(b"linux")
        (out / "u-boot.fex").write_bytes(b"uboot")
        for component in ("uboot", "bootfs", "debian"):
            (out / (".done." + component)).touch()
        with (out / "rootfs.ext2").open("wb") as rootfs:
            rootfs.seek(length - 4)
            rootfs.write(b"last")

        subprocess.run(
            ["./build.sh", "--profile", "desktop", board, "debian", "build", "image"],
            cwd=tree, check=True, env=dict(os.environ, OPENTINA_DOCKER=""),
        )
        with (out / "sdcard.img").open("rb") as disk:
            # The primary GPT header gives the LBA and stride of the entries.
            disk.seek(512 + 72)
            table, count, stride = struct.unpack("<QII", disk.read(16))
            assert count >= 4
            disk.seek(table * 512 + 3 * stride + 32)
            start, end = struct.unpack("<QQ", disk.read(16))
            assert start * 512 == 148 * MIB, start
            assert (end - start + 1) * 512 == expected_mib * MIB, (start, end)
            disk.seek(start * 512 + length - 4)
            assert disk.read(4) == b"last"
        print(f"PASS {board}: {length} bytes, p4 = {expected_mib} MiB", flush=True)


if __name__ == "__main__":
    for target in ("radxa_a7a", "demo_aiot_a733_v3"):
        check_image(target, 512 * MIB, 2048)
        check_image(target, 2048 * MIB, 2048)
        check_image(target, 2048 * MIB + 4096, 2049)
        check_image(target, 2180 * MIB, 2180)
