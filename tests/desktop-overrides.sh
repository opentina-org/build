#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Run with no arguments to check the SDK. Pass Debian and Ubuntu source
# paths to also exercise their buildx wrappers with a stub Docker CLI.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 0 && $# != 2 ]]; then
    echo "Usage: $0 [debian-source ubuntu-source]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/docker" <<'SH'
#!/usr/bin/env bash
case "$1 $2" in
  'buildx version') exit 0 ;;
  'buildx build') printf '%s\n' "$@" >"$WRAPPER_ARGS"; exit 91 ;;
  'image inspect') echo 2040-01-01T00:00:00Z ;;
  'run --help') echo --user ;;
  'run --rm') printf '%s\n' "$@" >"$WRAPPER_ARGS" ;;
  *) exit 89 ;;
esac
SH
chmod +x "$tmp/docker"
export HOME="$tmp/home" PATH="$tmp:$PATH" QEMU_BINFMT_SETUP=0 WRAPPER_ARGS="$tmp/args"
unset OPENTINA_CHROMIUM_DEB_URL OPENTINA_CHROMIUM_DEB_SHA256 OPENTINA_OEM_DIR OPENTINA_CUSTOM_DEBS_DIR
export OPENTINA_TARGET_BOARD=radxa_a7a DESKTOP=1 ARCH=arm64
echo 'test bundle' >"$tmp/mesa.tar.gz"
export OPENTINA_MESA_DEBS_TAR_URL=file://$tmp/mesa.tar.gz
export OPENTINA_MESA_DEBS_TAR_SHA256
OPENTINA_MESA_DEBS_TAR_SHA256=$(sha256sum "$tmp/mesa.tar.gz" | cut -d' ' -f1)
try_build() {
    local expect=$1 rc=0
    : >"$WRAPPER_ARGS"
    bash "$tmp/$os/docker/build-rootfs-buildx.sh" "$release" >"$tmp/run" 2>&1 || rc=$?
    if [[ $rc != "$expect" ]]; then cat "$tmp/run"; exit 1; fi
    [[ ! -e "$tmp/$os/.mesa-staging" ]]
}
for os in debian ubuntu; do
    [[ $# == 2 ]] || break
    source_dir=$1
    if [[ $os == ubuntu ]]; then source_dir=$2; fi
    mkdir "$tmp/$os"
    cp -a "$source_dir/docker" "$tmp/$os/"
    release=trixie
    if [[ $os == ubuntu ]]; then release=24.04; fi
    try_build 91
    grep -qx 'MESA_DEBS_TAR_URL=file:///run/mesa/mesa.tar.gz' "$WRAPPER_ARGS"
    grep -qx "MESA_DEBS_TAR_SHA256=$OPENTINA_MESA_DEBS_TAR_SHA256" "$WRAPPER_ARGS"
    if [[ $os == ubuntu ]]; then grep -qx 'CHROMIUM_DEB_URL=' "$WRAPPER_ARGS"; fi
    OPENTINA_TARGET_BOARD=demo_aiot_a733_v3 try_build 91
    if [[ $os == ubuntu ]]; then
        OPENTINA_CHROMIUM_DEB_URL=https://example.org/legacy.deb OPENTINA_CHROMIUM_DEB_SHA256="$OPENTINA_MESA_DEBS_TAR_SHA256" try_build 91
        grep -qx 'CHROMIUM_DEB_URL=https://example.org/legacy.deb' "$WRAPPER_ARGS"
        OPENTINA_CHROMIUM_DEB_SHA256="$OPENTINA_MESA_DEBS_TAR_SHA256" try_build 1
    fi
    OPENTINA_TARGET_BOARD=unrelated try_build 1
    OPENTINA_MESA_DEBS_TAR_URL=http://example.org/mesa.tar.gz try_build 1
    OPENTINA_MESA_DEBS_TAR_SHA256='' try_build 1
    OPENTINA_MESA_DEBS_TAR_SHA256=$(printf '%064d' 0) try_build 1
    OPENTINA_MESA_DEBS_TAR_URL='' try_build 1
    OPENTINA_MESA_DEBS_TAR_URL=https://example.org/a.tar.gz try_build 91
    grep -qx 'MESA_DEBS_TAR_URL=https://example.org/a.tar.gz' "$WRAPPER_ARGS"
    for setting in 'DESKTOP=0' 'ARCH=armhf' 'release=bookworm'; do
        if [[ $os == ubuntu && $setting == release=* ]]; then setting=release=22.04; fi
        (export "${setting?}"; try_build 91; if grep -q 'MESA_DEBS' "$WRAPPER_ARGS"; then exit 2; fi)
    done
    OPENTINA_MESA_DEBS_TAR_URL='' OPENTINA_MESA_DEBS_TAR_SHA256='' try_build 91
    if grep -Eq 'MESA_DEBS|CHROMIUM_DEB_URL=' "$WRAPPER_ARGS"; then exit 3; fi
    echo "$os wrapper + fallback PASS"
done
export OPENTINA_BUILD_ROOT="$repo" boardConfigDir=radxa_a7a
# shellcheck source=scripts/opentina-boards.sh
source "$OPENTINA_BUILD_ROOT/scripts/opentina-boards.sh"
export OPENTINA_DEBIAN_PROFILE=desktop OPENTINA_UBUNTU_PROFILE=desktop
export DEBIAN_ARCH=arm64 UBUNTU_ARCH=arm64
for os in debian ubuntu; do
    before=$(opentina_component_stamp "$os")
    [[ "$before" != "$(OPENTINA_CHROMIUM_DEB_URL='' opentina_component_stamp "$os")" ]]
    [[ "$before" != *"$OPENTINA_MESA_DEBS_TAR_URL"* ]]
    [[ "$before" != "$(OPENTINA_MESA_DEBS_TAR_SHA256=other opentina_component_stamp "$os")" ]]
    [[ "$before" != "$(OPENTINA_MESA_DEBS_TAR_URL=other opentina_component_stamp "$os")" ]]
    [[ "$(OPENTINA_DEBIAN_PROFILE=lite OPENTINA_UBUNTU_PROFILE=lite opentina_component_stamp "$os")" != *mesa=* ]]
    echo "$os cache invalidation PASS"
done

OPENTINA_CHROMIUM_DEB_URL='' bash "$OPENTINA_BUILD_ROOT/scripts/docker-exec.sh" --shell
for name in OPENTINA_MESA_DEBS_TAR_URL OPENTINA_MESA_DEBS_TAR_SHA256 OPENTINA_CHROMIUM_DEB_URL; do
    grep -qx "$name" "$WRAPPER_ARGS"
done
if grep -q OPENTINA_CHROMIUM_DEB_SHA256 "$WRAPPER_ARGS"; then exit 4; fi
echo "docker override forwarding PASS"
