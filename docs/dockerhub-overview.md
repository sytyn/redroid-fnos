# Docker Hub 仓库 README 文案

仓库：<https://hub.docker.com/r/sytyn/redroid>

## 怎么添加到 Docker Hub

Docker CLI 的 `docker push` **不会**上传仓库 README，需要单独在网页或 API 设置：

1. 打开 <https://hub.docker.com/r/sytyn/redroid>
2. 在页面顶部找到 **Edit**（或 Overview 区域的编辑按钮 / Add a README）
3. 填写：
   - **Short description**（不超过 100 字符）：`Android 10-17 ANGLE redroid (arm64, RK3588/fnOS) · 安卓10-17 ANGLE 镜像`
   - **Full description / About**：粘贴下方 `DOCKERHUB-README` 标记之间的 Markdown
4. `Save` 即可。
5. 顺便在仓库设置里加 Topics：`redroid`, `android`, `angle`, `mali`, `rk3588`, `fnos`, `docker`

也可以用 Docker Hub API 更新描述（需要先在 Docker Hub → Account settings → Security 创建 Personal Access Token，并建议按 Windows DPAPI 方式保存；本仓库已提供脚本 `tools/update-dockerhub-readme.ps1` 自动完成）：

```powershell
# 从 DPAPI 文件或 $env:DOCKER_HUB_PAT 读取 PAT，换取短期 token 并 PATCH 描述和 README
.\tools\update-dockerhub-readme.ps1
```

> Docker Hub API 要求先用 `POST https://hub.docker.com/v2/auth/token` 提交
> `{"identifier":"sytyn","secret":"<PAT>"}` 换取短期 `access_token`，再以
> `Authorization: Bearer <access_token>` 调用 `PATCH /v2/repositories/sytyn/redroid/`。
> 仅推镜像不需要 PAT；更新仓库说明/设置需要 PAT 或网页登录。

## 可直接粘贴的 Docker Hub README

<!-- DOCKERHUB-README:START -->
# redroid-fnos — Android 10–17 ANGLE images for RK3588 / fnOS

**English** | [简体中文](#简体中文)

---

## English

### Overview

Self-built **arm64** Android container images for [redroid](https://github.com/remote-android/redroid-doc),
covering **Android 10 through Android 17**, with hardware rendering through
**ANGLE over Vulkan on Mali-G610** for Rockchip **RK3588 / RK3588S**.

Each image is built from AOSP + redroid patches with the Mali-G610 graphics userspace
and ANGLE injected. They are produced for and used by the fnOS redroid console
project ([redroid-fnos](https://github.com/sytyn/redroid-fnos)), verified on an Orange Pi 5 Plus running fnOS.

- **Renderer:** ANGLE over Vulkan (Mali-G610); `ro.hardware.egl=angle`, `ro.hardware.vulkan=rk3588`
- **Architecture:** `linux/arm64` only — no `amd64`, no `armv7`, no 32-bit-only image
- **Verified platform:** fnOS 1.2.1011, kernel `6.18.18.c1276-trim`, RK3588 / Orange Pi 5 Plus,
  Mali CSF kernel driver `/dev/mali0`
- **Included:** AOSP system + vendor, redroid container patches, Mali-G610 userspace, ANGLE
- **Not included:** Google Play / GApps; the old fake WiFi/Bluetooth/GNSS userspace stack
  (normal Android networking still works through container networking)

### Images

| Tag | Android | Renderer | GPU mode | Status |
|---|---|---|---|---|
| `17.0.0-angle` | Android 17 | ANGLE (Vulkan / Mali-G610) | `guest` | **Recommended** — fresh `/data` boot verified |
| `16.0.0-angle` | Android 16 | ANGLE (Vulkan / Mali-G610) | `guest` | Boot verified (`sys.boot_completed=1`); needs `/dev/ashmem` |
| `15.0.0-angle` | Android 15 | ANGLE (Vulkan / Mali-G610) | `guest` | Published; same ANGLE build matrix |
| `14.0.0-angle` | Android 14 | ANGLE (Vulkan / Mali-G610) | `guest` | Published; same ANGLE build matrix |
| `13.0.0-angle` | Android 13 | ANGLE (Vulkan / Mali-G610) | `mali` | Published; same ANGLE build matrix |
| `12.0.0-angle` | Android 12 | ANGLE (Vulkan / Mali-G610) | `mali` | Published; same ANGLE build matrix |
| `11.0.0-angle` | Android 11 | ANGLE (Vulkan / Mali-G610) | `mali` | Published; same ANGLE build matrix |
| `10.0.0-angle` | Android 10 | ANGLE (Vulkan / Mali-G610) | `mali` | Published; same ANGLE build matrix |

> Android 17 was verified with a completely fresh `/data` partition:
> `sys.boot_completed=1`, `ro.hardware.egl=angle`,
> `GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)`,
> zero `logcat -b crash` lines, zero tombstones, and QuickstepLauncher focused.
> Android 16 was verified to reach `sys.boot_completed=1` (with host `/dev/ashmem`).
> The other versions are built from the same ANGLE matrix and published, but have not
> each been long-run soak tested.

### Pinned digests (`linux/arm64` manifest)

| Tag | Digest |
|---|---|
| `17.0.0-angle` | `sha256:869193a37f7b7eaefe057d1b2f7666a9f439a1d55ab7c43c86b56d2ff2b5d784` |
| `16.0.0-angle` | `sha256:43f22018b8053fe5d9eb8d46a96f65bc0b22056f2b0714f7daed76ef6e09c131` |
| `15.0.0-angle` | `sha256:4a5b7e7cbcbfb8728c753d89215555af3459fa153acad3fcc2f9ba659f08340b` |
| `14.0.0-angle` | `sha256:67be2116c29f0411a3c9cd7160434e0e2736f4240eaafb2aad231bffe0c58f85` |
| `13.0.0-angle` | `sha256:677088994a275dab834b1588f40417091f32be2c5d44c3f2c4b662a53f85f1db` |
| `12.0.0-angle` | `sha256:342b02e4a56a018d5430800992f10aaf22eebaba12abc7afb922e0356fbd538a` |
| `11.0.0-angle` | `sha256:4f86ff6ca879dfc3451742b8689ffbe4281aa23f8f8493c882a0317ed1406ef5` |
| `10.0.0-angle` | `sha256:b32210ffb4cc8ef92f52760458d2f381c17678ec842a4deeff6998cc625f3591` |

### Requirements

| Item | Requirement |
|---|---|
| SoC / GPU | Rockchip RK3588 or RK3588S with Mali-G610 |
| Kernel | Exposes `/dev/mali0` (Mali CSF driver) and `/dev/dma_heap`; tested with `6.18.18.c1276-trim` on fnOS 1.2.1011 |
| Userspace | Mali-G610 Vulkan-capable userspace in the image (included) |
| Host `/dev/ashmem` | Required for Android 15 / 16 / 17 (`ashmem_linux` module loaded on the host) |
| Docker | Docker with `--privileged`, or equivalent device + capability access to `/dev/mali0`, `/dev/dma_heap`, and binder/ashmem |
| Disk | ~2 GB per image, plus storage for each instance's `/data` directory |
| Other hardware | Not supported — the ANGLE Vulkan backend targets Mali-G610 on RK3588; other GPUs/SoCs will not render correctly |

### Quick start — Android 17 (recommended, `guest` GPU mode)

```bash
docker pull sytyn/redroid:17.0.0-angle

docker run -d --name redroid17 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5597:5555 \
  -v /data/android17angle:/data \
  sytyn/redroid:17.0.0-angle \
  androidboot.redroid_gpu_mode=guest \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### Quick start — Android 10–13 (`mali` GPU mode)

Use the same command with the version tag and `androidboot.redroid_gpu_mode=mali`:

```bash
docker pull sytyn/redroid:13.0.0-angle

docker run -d --name redroid13 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5586:5555 \
  -v /data/android13angle:/data \
  sytyn/redroid:13.0.0-angle \
  androidboot.redroid_gpu_mode=mali \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### Boot parameters

| Parameter | Recommended value | Description |
|---|---|---|
| `androidboot.redroid_gpu_mode` | `guest` for Android 14–17; `mali` for Android 10–13 | Selects the GPU path that works with ANGLE on each Android version |
| `androidboot.use_memfd` | `false` | **Required** for the Mali/ANGLE graphics stack |
| `androidboot.redroid_width` | `720` | Display width in pixels |
| `androidboot.redroid_height` | `1280` | Display height in pixels |
| `androidboot.redroid_dpi` | `320` | Display density |
| `androidboot.redroid_fps` | `60` | Target frame rate |
| `ro.adb.secure` | `0` | Disables ADB authentication for easy `adb connect`; only use on trusted networks |
| `--cap-drop=SYS_BOOT` | always recommended | Prevents the Android container from triggering a host poweroff/reboot (especially Android 15–17) |
| `--security-opt label=disable` | always recommended | Avoids SELinux label conflicts with the mounted host paths/devices |

Default resolution is **720×1280 @ 320 dpi, 60 fps**; it can be overridden with the
`androidboot.redroid_*` parameters above. On this board 720p is the tested stable streaming
resolution — higher resolutions can be tried but may produce no frames in the encoder.

### Verify boot and ANGLE rendering

```bash
adb connect 127.0.0.1:5597
adb -s 127.0.0.1:5597 shell getprop sys.boot_completed
# 1

adb -s 127.0.0.1:5597 shell getprop ro.hardware.egl
# angle

adb -s 127.0.0.1:5597 shell dumpsys SurfaceFlinger | grep -i GLES
# GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)

adb -s 127.0.0.1:5597 shell 'logcat -b crash -d | wc -l'
# 0
```

### Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| Container exits, boot loops, or system/launcher crashes with `EGL_BAD_ACCESS` | `androidboot.use_memfd=false` missing, wrong `gpu_mode` for the Android version, host `/dev/mali0` or `/dev/dma_heap` not accessible, or (Android 15–17) host `/dev/ashmem` missing |
| Host powers off or reboots when the Android container starts | `--cap-drop=SYS_BOOT` missing (especially on Android 15–17) |
| Android 15/16/17 never reaches `sys.boot_completed=1` | Host `/dev/ashmem` missing — load the `ashmem_linux` kernel module on the host |
| Software rendering or black screen | Container cannot access `/dev/mali0` (needs `--privileged` or device mapping), or wrong `androidboot.redroid_gpu_mode` |
| `adb` shows `offline` / `unauthorized` | Port not mapped to `5555`, wrong host port, or `ro.adb.secure=0` omitted |
| Instance boots to a broken state after changing config or upgrading | Remove and recreate the instance's `/data` directory (destructive — back up data first) |

### Notes and limitations

- **RK3588 / Mali-G610 only.** The ANGLE Vulkan backend in these images will not work on other
  GPUs or SoCs.
- **GPU mode differs by Android version:** Android 10–13 use `androidboot.redroid_gpu_mode=mali`;
  Android 14–17 use `androidboot.redroid_gpu_mode=guest`. The fnOS console sets this automatically.
- **No Google Play / GApps** in any image.
- **No fake WiFi/Bluetooth/GNSS stack.** Those were only in the previous `*-a-mali-wifi-bt`
  images and are intentionally not part of this ANGLE set; normal Android networking works
  through Docker container networking.
- **Multi-instance:** use a unique container name, host port, and `/data` directory per instance.
  The instances share the host GPU and memory; there is no built-in memory budget/limit.
- **Tags are versioned, not rolling.** Pin a tag or digest for reproducible deployments.
  Android 17 (`17.0.0-angle`) is the recommended and fully verified release.
- **Build provenance:** self-built from AOSP + redroid patches + Mali-G610 userspace/ANGLE on the
  RK3588 build machine; not an official redroid or Google image.
- **Licenses:** AOSP and bundled third-party components retain their original licenses.

---

## 简体中文

### 概述

面向 [redroid](https://github.com/remote-android/redroid-doc) 的自编译 **arm64** Android 容器镜像，
覆盖 **Android 10 到 Android 17**，在瑞芯微 **RK3588 / RK3588S** 上通过
**ANGLE + Vulkan（Mali-G610）** 实现硬件渲染。

每个镜像由 AOSP + redroid 补丁构建，并注入 Mali-G610 图形用户态与 ANGLE；
配套 fnOS 上的 redroid 控制台项目（redroid-fnos）使用，已在 Orange Pi 5 Plus（fnOS）上实测。

- **渲染后端：** ANGLE over Vulkan（Mali-G610）；`ro.hardware.egl=angle`、`ro.hardware.vulkan=rk3588`
- **架构：** 仅 `linux/arm64`，没有 `amd64`、`armv7` 或纯 32 位镜像
- **已验证环境：** fnOS 1.2.1011、内核 `6.18.18.c1276-trim`、RK3588 / Orange Pi 5 Plus、
  Mali CSF 内核驱动 `/dev/mali0`
- **包含：** AOSP system + vendor、redroid 容器补丁、Mali-G610 用户态、ANGLE
- **不包含：** Google Play / GApps；旧的假 WiFi/蓝牙/GNSS 用户态栈
  （普通 Android 网络仍可通过容器网络正常工作）

### 镜像列表

| 标签 | Android 版本 | 渲染后端 | GPU 模式 | 状态 |
|---|---|---|---|---|
| `17.0.0-angle` | Android 17 | ANGLE (Vulkan / Mali-G610) | `guest` | **推荐** — 全新 `/data` 启动已实测 |
| `16.0.0-angle` | Android 16 | ANGLE (Vulkan / Mali-G610) | `guest` | 已验证启动（`sys.boot_completed=1`）；需要 `/dev/ashmem` |
| `15.0.0-angle` | Android 15 | ANGLE (Vulkan / Mali-G610) | `guest` | 已发布；同一 ANGLE 构建矩阵 |
| `14.0.0-angle` | Android 14 | ANGLE (Vulkan / Mali-G610) | `guest` | 已发布；同一 ANGLE 构建矩阵 |
| `13.0.0-angle` | Android 13 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `12.0.0-angle` | Android 12 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `11.0.0-angle` | Android 11 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `10.0.0-angle` | Android 10 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |

> Android 17 已用全新 `/data` 分区完整实测：`sys.boot_completed=1`、`ro.hardware.egl=angle`、
> `GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)`、
> `logcat -b crash` 0 行、tombstones 0 个、QuickstepLauncher 获焦。
> Android 16 已验证可到达 `sys.boot_completed=1`（宿主需有 `/dev/ashmem`）。
> 其余版本使用同一 ANGLE 构建矩阵并已发布，但未逐一做长时间老化测试。

### 固定摘要（`linux/arm64` manifest digest）

| 标签 | Digest |
|---|---|
| `17.0.0-angle` | `sha256:869193a37f7b7eaefe057d1b2f7666a9f439a1d55ab7c43c86b56d2ff2b5d784` |
| `16.0.0-angle` | `sha256:43f22018b8053fe5d9eb8d46a96f65bc0b22056f2b0714f7daed76ef6e09c131` |
| `15.0.0-angle` | `sha256:4a5b7e7cbcbfb8728c753d89215555af3459fa153acad3fcc2f9ba659f08340b` |
| `14.0.0-angle` | `sha256:67be2116c29f0411a3c9cd7160434e0e2736f4240eaafb2aad231bffe0c58f85` |
| `13.0.0-angle` | `sha256:677088994a275dab834b1588f40417091f32be2c5d44c3f2c4b662a53f85f1db` |
| `12.0.0-angle` | `sha256:342b02e4a56a018d5430800992f10aaf22eebaba12abc7afb922e0356fbd538a` |
| `11.0.0-angle` | `sha256:4f86ff6ca879dfc3451742b8689ffbe4281aa23f8f8493c882a0317ed1406ef5` |
| `10.0.0-angle` | `sha256:b32210ffb4cc8ef92f52760458d2f381c17678ec842a4deeff6998cc625f3591` |

### 环境要求

| 项目 | 要求 |
|---|---|
| SoC / GPU | 瑞芯微 RK3588 或 RK3588S，Mali-G610 |
| 内核 | 暴露 `/dev/mali0`（Mali CSF 驱动）与 `/dev/dma_heap`；已在 fnOS 1.2.1011 + 内核 `6.18.18.c1276-trim` 验证 |
| 用户态 | 镜像内已包含支持 Vulkan 的 Mali-G610 用户态 |
| 宿主 `/dev/ashmem` | Android 15 / 16 / 17 必需（宿主加载 `ashmem_linux` 内核模块） |
| Docker | 需要 `--privileged`，或等价地映射 `/dev/mali0`、`/dev/dma_heap` 及 binder/ashmem 设备与权限 |
| 磁盘 | 每个镜像约 2 GB，另加每个实例的 `/data` 目录空间 |
| 其它硬件 | 不支持 — ANGLE Vulkan 后端面向 RK3588 上的 Mali-G610，其它 GPU/SoC 无法正常渲染 |

### 快速开始 — Android 17（推荐，`guest` GPU 模式）

```bash
docker pull sytyn/redroid:17.0.0-angle

docker run -d --name redroid17 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5597:5555 \
  -v /data/android17angle:/data \
  sytyn/redroid:17.0.0-angle \
  androidboot.redroid_gpu_mode=guest \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### 快速开始 — Android 10–13（`mali` GPU 模式）

使用相同命令，换成对应版本标签，并把 `androidboot.redroid_gpu_mode` 设为 `mali`：

```bash
docker pull sytyn/redroid:13.0.0-angle

docker run -d --name redroid13 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5586:5555 \
  -v /data/android13angle:/data \
  sytyn/redroid:13.0.0-angle \
  androidboot.redroid_gpu_mode=mali \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### 启动参数说明

| 参数 | 推荐值 | 说明 |
|---|---|---|
| `androidboot.redroid_gpu_mode` | Android 14–17 用 `guest`；Android 10–13 用 `mali` | 选择该 Android 版本下 ANGLE 可正常工作的 GPU 路径 |
| `androidboot.use_memfd` | `false` | Mali/ANGLE 图形栈**必需** |
| `androidboot.redroid_width` | `720` | 显示宽度（像素） |
| `androidboot.redroid_height` | `1280` | 显示高度（像素） |
| `androidboot.redroid_dpi` | `320` | 显示密度 |
| `androidboot.redroid_fps` | `60` | 目标帧率 |
| `ro.adb.secure` | `0` | 关闭 ADB 认证便于 `adb connect`；仅在可信网络使用 |
| `--cap-drop=SYS_BOOT` | 始终建议 | 防止 Android 容器触发宿主关机/重启（Android 15–17 尤其重要） |
| `--security-opt label=disable` | 始终建议 | 避免挂载宿主路径/设备时出现 SELinux 标签冲突 |

默认分辨率为 **720×1280 @ 320 dpi、60 fps**，可通过上面的 `androidboot.redroid_*` 参数覆盖。
在这块板子上 720p 是已验证的稳定串流分辨率，更高分辨率可以尝试，但编码器可能不出帧。

### 验证启动与 ANGLE 渲染

```bash
adb connect 127.0.0.1:5597
adb -s 127.0.0.1:5597 shell getprop sys.boot_completed
# 1

adb -s 127.0.0.1:5597 shell getprop ro.hardware.egl
# angle

adb -s 127.0.0.1:5597 shell dumpsys SurfaceFlinger | grep -i GLES
# GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)

adb -s 127.0.0.1:5597 shell 'logcat -b crash -d | wc -l'
# 0
```

### 常见问题排查

| 现象 | 可能原因 / 解决方法 |
|---|---|
| 容器退出、启动循环，或 system/launcher 报 `EGL_BAD_ACCESS` 崩溃 | 缺少 `androidboot.use_memfd=false`；Android 版本对应的 `gpu_mode` 选错；宿主 `/dev/mali0` 或 `/dev/dma_heap` 不可访问；或 Android 15–17 缺少宿主 `/dev/ashmem` |
| Android 容器一启动宿主就关机/重启 | 缺少 `--cap-drop=SYS_BOOT`（Android 15–17 尤其明显） |
| Android 15/16/17 一直无法到达 `sys.boot_completed=1` | 宿主缺少 `/dev/ashmem` — 在宿主加载 `ashmem_linux` 内核模块 |
| 软件渲染或画面黑屏 | 容器无法访问 `/dev/mali0`（需 `--privileged` 或设备映射），或 `androidboot.redroid_gpu_mode` 设置错误 |
| `adb` 显示 `offline` / `unauthorized` | 端口未映射到容器 `5555`、宿主端口写错，或漏加 `ro.adb.secure=0` |
| 改配置或升级后实例无法正常启动 | 删除并重建该实例的 `/data` 目录（破坏性操作，请先备份数据） |

### 注意事项与限制

- **仅支持 RK3588 / Mali-G610。** 这些镜像中的 ANGLE Vulkan 后端无法用于其它 GPU 或 SoC。
- **不同 Android 版本 GPU 模式不同：** Android 10–13 使用 `androidboot.redroid_gpu_mode=mali`；
  Android 14–17 使用 `androidboot.redroid_gpu_mode=guest`。fnOS 控制台会自动设置。
- **所有镜像均不含 Google Play / GApps。**
- **不含假 WiFi/蓝牙/GNSS 栈。** 那套功能只存在于之前的 `*-a-mali-wifi-bt` 镜像，本套 ANGLE 镜像
  有意不包含；普通 Android 网络通过 Docker 容器网络正常工作。
- **多实例：** 每个实例使用唯一的容器名、宿主端口和 `/data` 目录。多实例共享宿主 GPU 与内存，
  没有内置内存预算/限额。
- **标签按版本固定，不是滚动 tag。** 需要可复现部署时请固定 tag 或 digest。
  Android 17（`17.0.0-angle`）是推荐且经过完整实测的版本。
- **构建来源：** 在 RK3588 构建机上由 AOSP + redroid 补丁 + Mali-G610 用户态/ANGLE 自编译，
  不是 redroid 官方或 Google 官方镜像。
- **许可证：** AOSP 及打包的第三方组件保留各自原始许可证。
<!-- DOCKERHUB-README:END -->
