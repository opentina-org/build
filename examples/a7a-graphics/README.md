# Radxa A7A 图形配置与回归测试

本示例适用于 A7A 的 Debian 13 和 Ubuntu 24.04 arm64 桌面。它通过 OEM 目录提供 Weston 看板配置、Xorg 软件光标、独立 Chromium 启动器和 GStreamer 视频脚本。默认镜像不加载本目录。

真机验证使用 A7A、4 GiB 内存、`6.18.14-a733-screen` 内核、OpenTina Mesa 26.3.2 回移版和 Chromium 156。Debian 使用发行版 Chromium，Ubuntu 使用 xtradeb 包。其他内核和板型需单独验证。

## 构建

在 SDK 根目录运行以下命令。宿主机需要 Docker Buildx。首次构建前按 SDK 说明同步源码。

```sh
export OPENTINA_OEM_DIR="$PWD/examples/a7a-graphics/oem"
./build.sh --force --profile desktop radxa_a7a debian build
```

构建 Ubuntu 时将 `debian` 换成 `ubuntu`。已有 OEM 目录时，将本例的 `rootfs-overlay/` 合入现有目录，并检查同名文件。环境变量指定的目录会覆盖 SDK 的板级目录选择。

本示例不安装 Mesa 或切换显示会话。复现实测软件组合需要 [SDK 的 Mesa 参数支持](https://github.com/opentina-org/build/pull/31) 和对应的 [Debian](https://github.com/opentina-org/debian/pull/13) 或 [Ubuntu](https://github.com/opentina-org/ubuntu/pull/13) 构建脚本。构建前设置对应发行版归档的 `OPENTINA_MESA_DEBS_TAR_URL` 与 `OPENTINA_MESA_DEBS_TAR_SHA256`。

## Weston 看板

`canvas.conf` 仅修改 `opentina-kiosk.service` 的 Chromium 命令。它关闭 Canvas 2D 硬件加速和 GPU 栅格化，并跳过首次启动界面。两套系统各完成一小时的 WebGL 1 看板测试，期间未复现 PowerVR 任务超时。该配置不能保证所有页面都能稳定运行。

服务沿用系统原有的 root 启动方式和 `--no-sandbox` 参数。仅用于可信的本地内容。若项目已修改启动命令，请先核对完整的 `ExecStart`，避免覆盖项目参数。

## 原生 X11

原生 Xorg 和 Xfce 会话需要对应的 [Debian 会话支持](https://github.com/opentina-org/debian/pull/11) 或 [Ubuntu 会话支持](https://github.com/opentina-org/ubuntu/pull/11)。Xorg 使用软件光标，避免指针周围出现黑块。

在 X11 会话内以普通用户执行 `opentina-a7a-x11`，默认打开离线测试页。也可执行 `opentina-a7a-x11 /path/to/page.html`。启动器使用临时配置目录，指定 `--use-angle=gles-egl` 并关闭 GPU 合成。实测 PowerVR 负责 WebGL 绘制，Chromium 回读画面后显示。检查页面中的 `renderer` 字段确认实际后端。

## WebGL 2 变换反馈

浏览器可直接打开 [xfb.html](oem/rootfs-overlay/usr/local/share/opentina/xfb.html)。页面依次测试八种组合。掩码的第 0、1、2 位分别控制 60 次绘制、单次变换反馈和多渲染目标测试。每一行 JSON 对应一种组合。

| 页面选项 | 预期结果 |
| --- | --- |
| Pause and resume | 一次查询跨越暂停和恢复，`resume.prims` 为 2 |
| two separate captures | 两段独立捕获使用不同的缓冲区范围，`resume.segments` 为 `[1,1]` |

两种模式均需检查输出数组、GL 错误码和上下文状态。若启用单次捕获，`first.primsWritten` 应为 1。任一检查失败时，该行的 `pass` 为 `false`。

A7A 的原始组合曾在写入正确数据时只计到 1 个图元。分段捕获改变了调用顺序。判断原问题是否修复时，须检查暂停和恢复模式。

## Weston 视频同屏

准备一张 960 × 540 的 PNG 背景图和一段 608 × 342、每秒 15 帧、时长 18 秒的 VP8 WebM 视频。视频左上角位于背景图的 `(32,118)`。脚本用 `vp8dec` 软件解码，将合成画面转换成 1920 × 1080 BGRx 后送入 `waylandsink`。

实测时看板已停止，Weston 保持运行。脚本不管理系统服务。请使用有权访问该 Wayland 套接字的账户运行。

```sh
XDG_RUNTIME_DIR=/run/opentina-hmi WAYLAND_DISPLAY=wayland-1 \
    opentina-a7a-video layout.png clip.webm
```

播放结束后检查播放器日志和显示器画面。播放器计数无法反映 HDMI 链路上的每一帧。
