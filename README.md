# redroid-fnos

在 **fnOS（RK3588 / Mali-G610）** 上运行 redroid 安卓容器的完整方案：一块 **fnOS 网页控制台** + 一套 **Android 10–17 自编译 ANGLE 镜像**，并保留早期 **Mali + 假外设（WiFi / 蓝牙 / GNSS / 蜂窝）** 的构建分支与补丁。

- GitHub：<https://github.com/sytyn/redroid-fnos>
- Docker Hub：<https://hub.docker.com/r/sytyn/redroid>
- 推荐镜像：`sytyn/redroid:17.0.0-angle`（Android 17，ANGLE over Vulkan / Mali-G610）

> **脱敏占位符说明**
> 仓库中的内网 IP、SSH 用户名、个人邮箱、本机/构建机/NAS 绝对路径均已移除，统一替换为占位符：
> `FNOS_HOST`、`BUILD_HOST`、`VENDOR_BUILD_HOST`、`REPO_DIR`、`BACKUP_DIR`、`/path/to/...`、`/home/<user>`。
> 脚本不会内置任何真实主机地址或凭据；运行前请通过环境变量或参数替换为你自己的环境。

## 目录

- [项目概览](#项目概览)
- [核心特性](#核心特性)
- [仓库结构](#仓库结构)
- [镜像快速开始](#镜像快速开始)
- [fnOS 控制台](#fnos-控制台)
- [自编译镜像与构建](#自编译镜像与构建)
- [历史分支：Mali + 假外设栈](#历史分支mali--假外设栈)
- [分支说明](#分支说明)
- [工具与脚本](#工具与脚本)
- [文档索引](#文档索引)
- [常见问题与排障](#常见问题与排障)
- [已知限制](#已知限制)
- [安全说明](#安全说明)
- [许可与致谢](#许可与致谢)

## 项目概览

本仓库解决两件事：

1. **在 RK3588 的 fnOS NAS 上管理多个 Android 容器**
   - 原生 fnOS 应用 + Node 控制台（无框架依赖），通过 fnOS 统一网关 `/app/redroid` 提供网页 UI。
   - 支持新建/启停/重启/删除实例、修改分辨率/DPI/FPS/端口、查看系统状态与设备日志、镜像仓库管理。
   - 集成 ws-scrcpy 网页串流（H.264 → MSE/Broadway），支持 ADB 复制、安卓按键、横竖屏切换。

2. **为 RK3588 / Mali-G610 自编译可用的 Android 镜像**
   - **Android 10–17 共 8 个 ANGLE 镜像**（`linux/arm64`）：AOSP + redroid 补丁 + Mali-G610 用户态 + **ANGLE over Vulkan**。
   - 已在 Orange Pi 5 Plus（fnOS 1.2.1011，内核 `6.18.18.c1276-trim`）实测：
     - Android 17 全新 `/data` 启动：`sys.boot_completed=1`、`ro.hardware.egl=angle`、
       `GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)`、`logcat -b crash` 0 行、tombstones 0 个、QuickstepLauncher 获焦。
     - Android 16 已验证到达 `sys.boot_completed=1`（宿主需加载 `/dev/ashmem`）。
   - 8 个镜像均已推送到 Docker Hub，标签与 digest 固定。

## 核心特性

### 镜像矩阵（ANGLE）

| 标签 | Android | 渲染后端 | GPU 模式 | 状态 |
|---|---|---|---|---|
| `17.0.0-angle` | Android 17 | ANGLE (Vulkan / Mali-G610) | `guest` | **推荐** — 全新 `/data` 启动完整实测 |
| `16.0.0-angle` | Android 16 | ANGLE (Vulkan / Mali-G610) | `guest` | 已验证启动（`sys.boot_completed=1`）；需 `/dev/ashmem` |
| `15.0.0-angle` | Android 15 | ANGLE (Vulkan / Mali-G610) | `guest` | 已发布；同一 ANGLE 构建矩阵 |
| `14.0.0-angle` | Android 14 | ANGLE (Vulkan / Mali-G610) | `guest` | 已发布；同一 ANGLE 构建矩阵 |
| `13.0.0-angle` | Android 13 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `12.0.0-angle` | Android 12 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `11.0.0-angle` | Android 11 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |
| `10.0.0-angle` | Android 10 | ANGLE (Vulkan / Mali-G610) | `mali` | 已发布；同一 ANGLE 构建矩阵 |

**固定摘要（`linux/arm64` manifest digest）**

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

镜像的完整英文/中文说明与固定摘要也保存在 [`docs/dockerhub-overview.md`](docs/dockerhub-overview.md)，并同步到 Docker Hub。

> 注：`10.0.0-angle` 已在 NAS 本地重打，叠加 shader 缓存禁用与强制软件位图解码两处修复（镜像 ID `d0dda0c5123c`，详见 `docs/05-streaming.md`）。受当前网络限制尚未重新推送到 Docker Hub，上表 digest 仍是仅含 gralloc 修复的旧版本；推送成功后需同步更新 digest。

### 控制台

- 顶部系统概览条：控制台在线状态、内存/磁盘进度条与百分比（75% / 90% 变色）、GPU（Mali-G610）、串流服务就绪状态。
- 实例侧栏：运行状态、分辨率 / ANGLE 标识 / 端口；名称简化为 `Android 17 ANGLE` 等。
- 详情页：画面区（解码器切换、加载/超时提示）、ADB 复制、安卓按键与横竖屏控制、元数据网格、自动刷新日志、删除实例（删容器与配置但保留数据目录）。
- 「镜像仓库」仅保留 8 个自编译 ANGLE 镜像（`redroid/redroid:{10..17}.0.0-angle`），全部标记「自编译 / ANGLE」。
- 新建实例默认选中 `redroid/redroid:17.0.0-angle`，自动带 `--cap-drop=SYS_BOOT`、`--security-opt label=disable`、`use_memfd=false`。
- 首次启动自动生成 Android 10–17 ANGLE 八个实例（端口 5597 / 5592 / 5591 / 5590 / 5586 / 5584 / 5585 / 5587，默认 720×1280 @ 320 dpi / 60 fps）。
- 启动 / 停止任务卡片展示当前步骤与最近日志；失败保留红色错误信息。
- 串流反代：ws-scrcpy 监听 `127.0.0.1:18000`，控制台 `/s/*` 反代（HTTP + WebSocket upgrade）；8000 直连默认关闭。

## 仓库结构

```text
.
├─ app/                     fnOS 原生应用包
│  ├─ manifest              应用元数据（名称、版本、平台、入口端口）
│  ├─ config/               权限（run-as root）与共享目录（redroid）
│  ├─ cmd/main              start / stop / status：docker run 控制台容器
│  ├─ app/ui/               网关入口配置与图标
│  └─ docker/docker-compose.yaml   参考用 compose（实际安装走原生应用）
├─ console/                 控制台服务
│  ├─ index.js              零依赖 Node HTTP/API/任务调度/Docker 管理
│  ├─ public/               前端 UI（index.html / app.js / style.css）
│  ├─ Dockerfile            Node 20 + adb + iproute2/util-linux + ws-scrcpy(Node16)
│  ├─ fake-wifi-setup.sh    宿主机 dummy/veth → 容器 wlan0 设置（历史假 WiFi 实例用）
│  ├─ wss-config.yml        ws-scrcpy 配置模板
│  └─ wss-i18n/             ws-scrcpy 中文化资源
├─ docs/                    设计与交接文档（见「文档索引」）
├─ patches/
│  ├─ aosp-mali/            AOSP/Mali/ANGLE/假外设补丁、apply/build/assemble 脚本与 vendor 覆盖文件
│  ├─ ashmem-6.18.patch     redroid-modules ashmem 适配 fnOS 6.18 内核
│  └─ ws-scrcpy-fnos.patch  ws-scrcpy 定制补丁
├─ scripts/
│  ├─ build-ashmem.sh       在 fnOS 上编译并加载 ashmem 模块
│  ├─ build-wss.sh          构建打过补丁的 ws-scrcpy（Node 16）
│  ├─ build-console.sh      构建 redroid-console:1 并重启应用
│  ├─ deploy.sh             安装/重装 fnOS 应用 redroid.fpk
│  └─ repack-redroid13.sh   重打包 AOSP 13 Mali rootfs 并创建控制台实例
├─ tools/
│  ├─ push-dockerhub.ps1    从 NAS 流式导出镜像并推送到 Docker Hub（Windows）
│  ├─ update-dockerhub-readme.ps1  同步 Docker Hub 仓库说明（DPAPI/环境变量 PAT）
│  ├─ market.py             行情查询脚本（可选经 fnOS SSH 桥接）
│  ├─ backup-redroid.sh     旧环境容器/镜像/数据备份
│  └─ restore-redroid-fnos.sh  fnOS 恢复脚本
└─ dist/
   └─ redroid.fpk           fnOS 应用安装包
```

## 镜像快速开始

### 环境要求

| 项目 | 要求 |
|---|---|
| SoC / GPU | 瑞芯微 RK3588 或 RK3588S，Mali-G610 |
| 内核 | 暴露 `/dev/mali0`（Mali CSF 驱动）与 `/dev/dma_heap`；已在 fnOS 1.2.1011 + 内核 `6.18.18.c1276-trim` 验证 |
| 用户态 | 镜像内已包含支持 Vulkan 的 Mali-G610 用户态 |
| 宿主 `/dev/ashmem` | Android 15 / 16 / 17 必需（宿主加载 `ashmem_linux` 内核模块，见 [`docs/06-ashmem.md`](docs/06-ashmem.md)） |
| Docker | 需要 `--privileged`，或等价地映射 `/dev/mali0`、`/dev/dma_heap` 及 binder/ashmem 设备与权限 |
| 磁盘 | 每个镜像约 1–2 GB，另加每个实例的 `/data` 目录空间 |
| 其它硬件 | 不支持 — ANGLE Vulkan 后端面向 RK3588 上的 Mali-G610，其它 GPU/SoC 无法正常渲染 |

### 运行 Android 17（推荐，`guest` GPU 模式）

```bash
docker pull sytyn/redroid:17.0.0-angle

docker run -d --name redroid17 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5597:5555 \
  -v /path/to/redroid-data/android17angle:/data \
  sytyn/redroid:17.0.0-angle \
  androidboot.redroid_gpu_mode=guest \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### 运行 Android 10–13（`mali` GPU 模式）

使用相同命令，换成对应版本标签，并把 `androidboot.redroid_gpu_mode` 设为 `mali`（Android 14–17 用 `guest`）：

```bash
docker pull sytyn/redroid:13.0.0-angle

docker run -d --name redroid13 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5586:5555 \
  -v /path/to/redroid-data/android13angle:/data \
  sytyn/redroid:13.0.0-angle \
  androidboot.redroid_gpu_mode=mali \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

### 启动参数

| 参数 | 推荐值 | 说明 |
|---|---|---|
| `androidboot.redroid_gpu_mode` | Android 14–17 用 `guest`；Android 10–13 用 `mali` | 选择该版本下 ANGLE 可正常工作的 GPU 路径 |
| `androidboot.use_memfd` | `false` | Mali/ANGLE 图形栈**必需** |
| `androidboot.redroid_width` | `720` | 显示宽度（像素） |
| `androidboot.redroid_height` | `1280` | 显示高度（像素） |
| `androidboot.redroid_dpi` | `320` | 显示密度 |
| `androidboot.redroid_fps` | `60` | 目标帧率 |
| `ro.adb.secure` | `0` | 关闭 ADB 认证便于 `adb connect`；仅在可信网络使用 |
| `--cap-drop=SYS_BOOT` | 始终建议 | 防止 Android 容器触发宿主关机/重启（Android 15–17 尤其重要） |
| `--security-opt label=disable` | 始终建议 | 避免挂载宿主路径/设备时出现 SELinux 标签冲突 |

默认分辨率为 **720×1280 @ 320 dpi、60 fps**，可通过 `androidboot.redroid_*` 覆盖。在这块板子上 720p 是已验证的稳定串流分辨率；更高分辨率可尝试，但编码器可能不出帧。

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

## fnOS 控制台

### 架构与数据流

```text
浏览器 / fnOS 桌面
  │  https://NAS:5667/app/redroid/            （或 http:5666）
  ▼
nginx location /app/  →  unix:/var/run/trim_http_cgi.socket
  │  校验登录态，附加 X-Trim-Userid / X-Trim-Isadmin / X-Trim-Username
  ▼
/path/to/redroid-app/target/app.sock
  │  控制台 Node 服务（HTTP + WebSocket）
  ├─ /app/redroid/           静态 UI
  ├─ /app/redroid/api/*      REST API
  └─ /app/redroid/s/*        → 127.0.0.1:18000（ws-scrcpy）
```

控制台容器（`redroid-console:1`）运行方式：

- `network_mode: host`，挂 `docker.sock` 与宿主机 `/usr/bin/docker`，`--privileged --pid=host` 并附加 `SYS_ADMIN` / `NET_ADMIN`。
- 挂 `/dev/mali0`（若存在）、`/path/to/redroid-app/target`（写 `app.sock`）、`/path/to/redroid-data`（作为容器内 `/data`）。
- 控制台本体使用 Node 20；ws-scrcpy 使用 Node 16（`node-pty@0.10` ABI），由 `tini` 启动：

```text
tini → node index.js
        ├─ HTTP on /target/app.sock
        └─ spawn /opt/node16/node /wss/index.js   (ws-scrcpy, 127.0.0.1:18000)
```

### 构建与部署（fnOS 主机）

所有脚本路径均可用环境变量覆盖：

```bash
# 1) 编译 ashmem 内核模块（Android 15/16/17 必需；需内核头文件）
sudo WORK=/path/to/build/rmods bash scripts/build-ashmem.sh

# 2) 构建 ws-scrcpy（放在控制台构建上下文里的 wss/）
WORK=/path/to/build/wss \
DEST=/path/to/build/console/wss \
bash scripts/build-wss.sh

# 3) 构建控制台镜像并重启应用
WORK=/path/to/build/console \
APP_DIR=/path/to/redroid-app \
bash scripts/build-console.sh

# 4) 安装/重装 fnOS 应用包
sudo bash scripts/deploy.sh dist/redroid.fpk
```

应用 `cmd/main` 支持 `TRIM_APPDEST`（目标目录，写 `app.sock`）与 `REDROID_DATA_DIR`（数据目录，默认 `/path/to/redroid-data`）。注意它是**原生应用**而不是 docker-project：fnOS 安装阶段不会去拉本地镜像 `redroid-console:1`。

### API 摘要

控制台所有接口挂在 `/api/*` 下；写操作要求网关附加的 `X-Trim-Isadmin: true`。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/state` | 实例（含 `imageReady`）、镜像（仅 redroid）、镜像目录、系统信息、设置、wss 就绪 |
| GET | `/api/system` | 内存 / 磁盘 / Mali |
| PATCH | `/api/settings` | `singleInstance`、`exposeWss` |
| POST | `/api/images/pull` | 拉取目录内官方镜像（返回 taskId；自编译镜像拒绝在线拉取） |
| DELETE | `/api/images` | 删除本地未使用镜像（body `{image}`） |
| POST | `/api/instances` | 新建实例（`fake` 缺省按镜像自动推断） |
| PATCH | `/api/instances/:id` | 改名称 / 分辨率 / DPI / FPS / GPU / 端口 / `fake` |
| DELETE | `/api/instances/:id` | 删除容器与配置（保留数据目录） |
| POST | `/api/instances/:id/start` | 启动（返回 taskId） |
| POST | `/api/instances/:id/stop` | 停止（返回 taskId） |
| POST | `/api/instances/:id/restart` | 停止 + 启动 |
| POST | `/api/instances/:id/key` | 按键（`back` / `home` / `recents` / `power` / `wake` / `volup` / `voldown`…） |
| POST | `/api/instances/:id/rotate` | 旋转（`landscape` / `portrait` / `toggle`） |
| GET | `/api/tasks/:id` | 轮询任务阶段（`kind` / `image` / `logs` / `error`） |
| GET | `/api/instances/:id/logs?tail=N` | 运行中返回 `adb logcat`，否则 docker logs / 状态 |

启动流水线：`image` 检查镜像 → `stop-others`（单实例模式）→ `create`（不存在则 `docker create`）→ `start`（校验存活）→ `wifi`（仅 fake 实例准备 `wlan0`）→ `adb`（每 2 秒查 `sys.boot_completed`，最多 300 秒）→ `ready`（自动 `adb connect 127.0.0.1:<port>`）。每个实例有串行锁，避免 stop/start 互相踩踏。

### 配置持久化与 8000 直连

数据目录（容器内 `/data`，宿主机由 `REDROID_DATA_DIR` 指定）：

```text
<redroid-data>/
├─ console/
│  ├─ instances.json    实例数组（id、name、image、分辨率、gpu、angle、port、dataDir、container、fake）
│  └─ settings.json     { "singleInstance": true, "exposeWss": false }
└─ android17angle/ …    各实例的 Android /data 数据目录
```

- `singleInstance=true`：启动新实例时自动停止其它实例。
- `exposeWss=true`：控制台在 `0.0.0.0:8000` 起一个 TCP 转发到 `127.0.0.1:18000`；默认关闭（ws-scrcpy 本身无鉴权，8000 直连仅供调试）。
- 首次启动自动生成 8 个 ANGLE 实例；镜像未下载时 UI 会提示。

## 自编译镜像与构建

`patches/aosp-mali/` 保存了完整的 AOSP 13/10–17 构建脚本、vendor overlay 与调试脚本；对应构建流程与踩坑记录见文档：

| 文档 | 内容 |
|---|---|
| [`docs/08-aosp-build.md`](docs/08-aosp-build.md) | AOSP 13 + Mali-G610 交叉编译、rootfs 打包、docker import 要点与 6 个启动补丁 |
| [`docs/09-mali-a13-build-plan.md`](docs/09-mali-a13-build-plan.md) | Android 13 Mali 两条路线（A 路线 bifrost / B 路线厂商 g12）取舍与验收标准 |
| [`docs/06-ashmem.md`](docs/06-ashmem.md) | 6.18 内核对 ashmem 模块的 4 处适配与编译方法 |
| [`docs/05-streaming.md`](docs/05-streaming.md) | ws-scrcpy 构建、补丁、串流配置与触摸坐标修复 |
| [`docs/07-operations.md`](docs/07-operations.md) | 日常运维、端口安全、更新与排障 |
| [`docs/00-handoff.md`](docs/00-handoff.md) | 当前环境状态、固定目录、常用命令与实现细节 |
| [`docs/01-architecture.md`](docs/01-architecture.md) / [`docs/02-migration.md`](docs/02-migration.md) / [`docs/03-app.md`](docs/03-app.md) / [`docs/04-console.md`](docs/04-console.md) | 架构、迁移、应用打包、控制台 API |

### 构建概要

- **工具链**：x86_64 构建服务器，Ubuntu 20.04 chroot（JDK 11 / AOSP 13）或 Ubuntu 24.04（AOSP 17），通过 `BUILD_HOST` / `VENDOR_BUILD_HOST` 访问；真实主机名、IP 与路径已替换为占位符。
- **AOSP 源码**：`repo init` + redroid local_manifests + redroid 补丁；Mali 用户态来自现成 Android 13 镜像的 bifrost 库（版本 `g18p0-01eac0`），由 `extract-from-image.sh` 提取、`apply-mali.sh` 注入。
- **ANGLE 矩阵**：Android 10–17 使用同一套构建/注入流程；`angle-matrix` 分支保存 Android 17 ANGLE 构建记录、noble chroot 配置和 `device/vendor/hardware` 调整。
- **打包关键点**：
  1. rootfs tar 必须保留权限位与 xattrs（`tar --xattrs`），否则 `init` 无法拉起 `logd` / `surfaceflinger`。
  2. 旧 redroid 13 基础镜像根层的 `/bin` `/etc` `/lib` `/lib64` `/sbin` `/product` `/system_ext` 是指向 `/system` 的符号链接，`docker import` 需使用 tar 归档并保持根层链接结构。
  3. `system-cur.tgz` 是完整根文件系统，不能直接叠解在符号链接上；gapps tar 不存硬链接内容，需 `docker import` 后再 `docker cp`。
  4. 导入命令形如：
     ```bash
     docker import --platform linux/arm64 \
       --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' \
       rootfs.tar redroid/redroid:<tag>
     ```
  5. 构建产物 tar 部署前务必 `gzip -t` 校验（历史上出现过打包截断）。

### 自编译镜像导入 / 重打包脚本

- `scripts/repack-redroid13.sh`：在 fnOS 上把 `system.tgz` / `vendor.tgz` 重打包为 AOSP 13 Mali rootfs 并创建控制台实例；需要设置 `FNOS_HOST`（例如 `user@your-fnos-host`）。
- `patches/aosp-mali/` 内还保留各版本 `build-aosp1x.sh`、`apply-*.sh`、`rebuild-root.sh`、`boot-check.sh` 等脚本；其中构建机路径已统一替换为 `/path/to/...`，按实际环境修改或通过变量覆盖即可。

## 历史分支：Mali + 假外设栈

> **注意**：当前 `main` 的 ANGLE 镜像矩阵**不包含** GApps 与假外设栈；普通 Android 网络通过容器网络正常工作。以下能力只存在于 `android10/11/12/13-mali-fakewifi-bt` 分支及历史镜像中。

早期 Android 10–13 路线在 AOSP + Mali 基础上增加了假 WiFi / 假蓝牙 / 假 GNSS / 假蜂窝：

- **假 WiFi**：
  1. vendor 桩 WiFi HAL（`libwifi_hal_1_0.so` + `stub.xml`）让 `WifiVendorHal` 初始化通过；
  2. `wificond` nl80211 shim（`libwificond_nl80211shim.so`，LD_PRELOAD）伪造 `fake-phy`，由 root 的 `wifi-shim` 服务在 boot 后重启 `wificond`；
  3. AIDL/HIDL supplicant 桩（`wifisupp-stub`，Android 13 走 AIDL，Android 12 走 HIDL `ISupplicant@1.2`）；
  4. 宿主机创建 dummy（或 veth 回退）`wlan0` 并移入容器 netns 置 UP；
  5. 开关：内核 cmdline `androidboot.redroid_fake_wifi=1`，开机由 `60-redroid-wifi.rc` 自动启用 WiFi。
- **假蓝牙**：
  1. HIDL HAL `android.hardware.bluetooth@1.1-service` + VINTF 声明；
  2. 用户态 HCI 控制器（`fake_bt_vendor.cpp`）用 `socketpair` 连接 HAL，不依赖 `/dev/vhci`、内核 Bluetooth 或真实 UART；
  3. 响应 Reset / Read Version / Supported Commands / Features / Buffer Size / BD_ADDR / Local Name / LE 能力等，并返回假扫描结果；
  4. 补丁将容器内 RT 调度失败从 fatal 降级，设置 `ro.bt.bdaddr_path`；
  5. 结果：`State: ON`、`Address: 01:00:00:00:00:02`、`Name: redroid13_arm64`、crash buffer 0。
- **假 GNSS / 蜂窝**：通过 cmdline `androidboot.redroid_fake_gps=1` / `androidboot.redroid_fake_net=1` 等属性控制。
- 控制台 `console/fake-wifi-setup.sh` 在启动 fake 实例时自动准备 `wlan0`（dummy 不可用时回退 veth）；`console/index.js` 只为 `fake` 实例调用它。

历史成果镜像（仅作记录，当前 Docker Hub 主推 ANGLE 矩阵）：仅 64 位 / 32 位兼容 / 32 位兼容 + MindTheGapps 的 `dyt/redroid:13.0.0-*`，以及自编译 `redroid/redroid:13.0.0-a-mali-fakewifi(-bt)`。

## 分支说明

| 分支 | 内容 |
|---|---|
| `main` | 当前主线：fnOS 控制台、ANGLE 10–17 镜像文档与 Docker Hub 同步脚本、脱敏后的最新 README |
| `angle-matrix` | AOSP 10–17 ANGLE 构建矩阵、Android 17 ANGLE 构建记录与脚本；含 `docs/10-handoff.md`、`docs/10-android10-build.md`、`docs/11-angle-matrix.md`、`docs/15-angle-a17.md` |
| `android13-mali-fakewifi-bt` | Android 13 AOSP + 真 Mali（bifrost）+ 假 WiFi / 假蓝牙（HIDL HCI） |
| `android12-mali-fakewifi-bt` | Android 12 AOSP + Mali + 假 WiFi（HIDL supplicant）/ 假蓝牙（RootCanal 模拟） |
| `android11-mali-fakewifi-bt` | Android 11 AOSP + Mali + 假 WiFi / 假蓝牙 |
| `android10-mali-fakewifi-bt` | Android 10 AOSP + Mali + 假 WiFi / 假蓝牙 / Gatekeeper 适配 |

所有分支的当前文件与完整提交历史均已清理内网地址、用户名与构建机路径；提交作者统一为 `sytyn <sytyn@users.noreply.github.com>`。

```bash
# 查看/切换分支
git branch -a
git switch angle-matrix
git switch android13-mali-fakewifi-bt
```

> 其他分支可能保留较旧版本的 README 与文档；**以 `main` 的 README 为准**。各分支专属构建文档以该分支内 `docs/` 为准。

## 工具与脚本

| 脚本 | 用途 | 环境变量 / 参数 |
|---|---|---|
| `scripts/build-ashmem.sh` | 在 fnOS 上编译并加载 `ashmem_linux.ko` | `WORK`（默认 `/path/to/build/rmods`）、`PATCH` |
| `scripts/build-wss.sh` | 拉取并构建 ws-scrcpy（Node 16），生成带补丁的 `dist/` | `WORK`、`DEST`、`PATCH` |
| `scripts/build-console.sh` | 组装构建上下文、构建 `redroid-console:1` 并重启应用 | `WORK`、`APP_DIR` |
| `scripts/deploy.sh` | 用 `appcenter-cli` 安装/启动 `dist/redroid.fpk` | 参数：fpk 路径 |
| `scripts/repack-redroid13.sh` | 重打包 AOSP 13 Mali rootfs 并创建实例 | `FNOS_HOST`（必填，如 `user@your-fnos-host`）；参数：`system.tgz vendor.tgz [tag]` |
| `tools/push-dockerhub.ps1` | 从 NAS `docker save` 流式 gzip 到本机、load/tag 后推送到 Docker Hub | `FNOS_SSH_HOST` 或 `-Nas`；`-Tags`、`-AllAngle`、`-Repo`、`-ReuseLocal`、`-KeepTar`、`-ContinueOnError`、`-PushRetries`、`-RetryDelaySec` |
| `tools/update-dockerhub-readme.ps1` | 从 `docs/dockerhub-overview.md` 标记区间提取中英文说明并 PATCH 到 Docker Hub | `DOCKER_HUB_PAT` 或 DPAPI 文件 `%USERPROFILE%\.docker\hub-pat.dpapi`；`-Repository` |
| `tools/market.py` | 行情脚本；本机网络被重置时可经 fnOS SSH 桥接 | `FNOS_SSH_HOST`（未设置时使用占位符 `user@your-fnos-host`） |
| `tools/backup-redroid.sh` | 在旧环境以 root 备份镜像 / 配置 / 数据 | `DEST`、`SKIP_DATA`、`ALL_VOLUMES`、`COMPRESS` |
| `tools/restore-redroid-fnos.sh` | 在 fnOS 上恢复备份 | 参数：`<备份目录> [数据目录]` |
| `app/cmd/main` | fnOS 应用生命周期脚本（start / stop / status） | `TRIM_APPDEST`、`REDROID_DATA_DIR` |

### 推送到 Docker Hub（Windows）

镜像保存在 fnOS NAS 上，Windows Docker Desktop 的登录态可直接用于 load / tag / push（Windows 默认 amd64，不能直接运行 arm64，但可以管理镜像）：

```powershell
$env:FNOS_SSH_HOST = 'user@your-fnos-host'   # 也可用 -Nas 参数指定

# 默认推送 17.0.0-angle 为 sytyn/redroid:17.0.0-angle
.\tools\push-dockerhub.ps1

# 推送全部 10–17 ANGLE 镜像（每个约 1–2GB）
.\tools\push-dockerhub.ps1 -AllAngle

# 自定义 Docker Hub 仓库名 / 只推指定 tag
.\tools\push-dockerhub.ps1 -Repo sytyn/redroid-fnos -Tags 17.0.0-angle,16.0.0-angle
```

等价手工命令（单个镜像）：

```powershell
cmd /c 'ssh user@FNOS_HOST "sudo docker save redroid/redroid:17.0.0-angle | gzip -1" > redroid17.tar.gz'
docker load -i redroid17.tar.gz
docker tag redroid/redroid:17.0.0-angle sytyn/redroid:17.0.0-angle
docker login            # 已登录可跳过
docker push sytyn/redroid:17.0.0-angle
```

### 同步 Docker Hub 仓库说明

```powershell
# 读取 $env:DOCKER_HUB_PAT 或本地 DPAPI 文件，换取短期 token 后 PATCH 描述与 README
.\tools\update-dockerhub-readme.ps1
```

PAT 只保存在本机环境变量或 Windows DPAPI 文件中（仅当前 Windows 用户可解密），不会写入仓库或打印。更新文案的 `<!-- DOCKERHUB-README:START -->` / `<!-- DOCKERHUB-README:END -->` 标记区间位于 `docs/dockerhub-overview.md`。

## 文档索引

| 文档 | 说明 |
|---|---|
| [`docs/00-handoff.md`](docs/00-handoff.md) | 最新交接状态、已验证结果、固定目录约定与常用命令 |
| [`docs/01-architecture.md`](docs/01-architecture.md) | 组件、请求路径、实例数据目录与组件职责 |
| [`docs/02-migration.md`](docs/02-migration.md) | 从旧环境迁移到 fnOS 的步骤与备份/恢复 |
| [`docs/03-app.md`](docs/03-app.md) | fnOS 应用身份、目录结构、原生应用原因、网关配置 |
| [`docs/04-console.md`](docs/04-console.md) | 控制台进程模型、API、启动流水线、配置持久化、前端与 8000 开关 |
| [`docs/05-streaming.md`](docs/05-streaming.md) | ws-scrcpy 方案、构建、配置与触摸坐标修复 |
| [`docs/06-ashmem.md`](docs/06-ashmem.md) | Android 15/16/17 的 ashmem 模块适配与编译 |
| [`docs/07-operations.md`](docs/07-operations.md) | 日常操作、端口安全、更新控制台代码、排障 |
| [`docs/08-aosp-build.md`](docs/08-aosp-build.md) | AOSP 13 + Mali 交叉编译、打包为 Docker 镜像与启动补丁 |
| [`docs/09-mali-a13-build-plan.md`](docs/09-mali-a13-build-plan.md) | Android 13 Mali 构建方案（A/B 路线）、验收标准与风险 |
| [`docs/dockerhub-overview.md`](docs/dockerhub-overview.md) | Docker Hub 中英文 README 原文、固定 digest 与同步说明 |

其他分支另有构建记录：`angle-matrix` 的 `docs/15-angle-a17.md`、`docs/10-handoff.md`、`docs/11-angle-matrix.md`；`android10/11/12-mali-fakewifi-bt` 的 `docs/10-*` / `docs/11-*` 按版本说明构建流程。

## 常见问题与排障

| 现象 | 可能原因 / 解决方法 |
|---|---|
| 容器退出、启动循环，或 system/launcher 报 `EGL_BAD_ACCESS` 崩溃 | 缺少 `androidboot.use_memfd=false`；Android 版本对应的 `gpu_mode` 选错；宿主 `/dev/mali0` 或 `/dev/dma_heap` 不可访问；或 Android 15–17 缺少宿主 `/dev/ashmem` |
| Android 容器一启动宿主就关机/重启 | 缺少 `--cap-drop=SYS_BOOT`（Android 15–17 尤其明显） |
| Android 15/16/17 一直无法到达 `sys.boot_completed=1` | 宿主缺少 `/dev/ashmem` — 在宿主加载 `ashmem_linux` 内核模块（见 `scripts/build-ashmem.sh`） |
| 软件渲染或画面黑屏 | 容器无法访问 `/dev/mali0`（需 `--privileged` 或设备映射），或 `androidboot.redroid_gpu_mode` 设置错误；串流黑屏/超时查看控制台画面区提示 |
| `adb` 显示 `offline` / `unauthorized` | 端口未映射到容器 `5555`、宿主端口写错，或漏加 `ro.adb.secure=0` |
| 改配置或升级后实例无法正常启动 | 删除并重建该实例的 `/data` 目录（破坏性操作，请先备份数据） |
| 串流触摸无效 / 点击错位 | 已修复 canvas 黑边坐标钳制（见 `docs/05-streaming.md`）；确认使用带补丁的 ws-scrcpy |
| 控制台无法启动 / 应用安装失败 | 不要改回 docker-project；控制台为本地镜像 `redroid-console:1`，需先构建；检查 `target/app.sock` 与网关前缀 `/app/redroid` |
| 假 WiFi 实例无 WiFi | 该功能只在 `fake` 实例启用；宿主需支持 dummy 或 veth，`console/fake-wifi-setup.sh` 负责把接口移入容器 netns 并 UP；检查内核 cmdline `androidboot.redroid_fake_wifi=1` |

## 已知限制

- **仅支持 RK3588 / RK3588S + Mali-G610**；ANGLE Vulkan 后端无法用于其它 GPU/SoC。
- **GPU 模式因 Android 版本而异**：Android 10–13 用 `mali`，Android 14–17 用 `guest`；fnOS 控制台会自动设置。
- **所有 ANGLE 镜像不含 Google Play / GApps，也不含假 WiFi/蓝牙/GNSS 栈。**
- **720p 是当前稳定上限**：1080p+ 串流需要迁移到 ws-scrcpy-web（scrcpy 3.x + WebCodecs + HTTPS）。
- **多实例共享宿主 GPU 与内存**，没有内置内存预算/限额；控制台只提供「单实例」开关。
- **标签按版本固定，不滚动**：需要可复现部署时固定 tag 或 digest；`17.0.0-angle` 是推荐且完整实测的版本。
- **控制台镜像导入**：自编译镜像仍需在 fnOS 主机本地 `docker import` / `docker load`；UI 已支持官方镜像拉取与本地未使用镜像删除。
- **fnOS 应用升级**：`appcenter-cli install-fpk` 不支持升级，升级需应用中心手动安装或覆盖文件。
- **8000 直连无鉴权**：默认关闭；仅调试时打开，且仅限内网。

## 安全说明

- 仓库已清理真实内网 IP、SSH 用户名、构建机/NAS 路径、个人邮箱与提交作者身份；**不包含真实密码、token、私钥或 `.env` 文件**。
- 脚本所需的连接目标通过参数或环境变量提供：`FNOS_SSH_HOST` / `FNOS_HOST`、`-Nas`、`FNOS_HOST` 等；未设置时会报错或使用占位符提示。
- `tools/update-dockerhub-readme.ps1` 只从 `DOCKER_HUB_PAT` 环境变量或本机 DPAPI 文件读取 PAT，不写入仓库、不打印 token。
- `sytyn` 仅作为公开的 GitHub / Docker Hub 命名空间出现，并非机密用户名。
- 控制台容器挂载 `docker.sock`，等价于宿主 root 权限；不要暴露到公网，端口 5556/5563/5570/5571/5572 仅建议内网使用。
- `ro.adb.secure=0` 会关闭 ADB 认证，仅限可信网络使用。

## 许可与致谢

- 基础项目：[redroid](https://github.com/remote-android/redroid-doc)，AOSP 及各第三方组件保留原始许可证。
- 网页串流：[NetrisTV/ws-scrcpy](https://github.com/NetrisTV/ws-scrcpy)（本仓库以 `patches/ws-scrcpy-fnos.patch` 定制）。
- Mali 用户态来自现成 Android 13 / LineageOS 20 镜像（bifrost `g18p0` 系列），历史分支中的 GApps 使用 MindTheGapps。
- 本仓库镜像是自编译产物，不是 redroid 官方或 Google 官方镜像。

---

如果这个项目对你有帮助，欢迎在 GitHub 提 Issue / PR，或在 Docker Hub 上拉取 `sytyn/redroid:{10..17}.0.0-angle` 试用。
