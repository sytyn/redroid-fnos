# redroid-fnos

把 **redroid（Android in Docker）** 做成一个完整的 **fnOS（飞牛 NAS）应用**，运行在 Orange Pi 5 Plus（RK3588）上。

包含：fnOS 应用包、控制台后端/前端、ws-scrcpy 网页串流、内核 ashmem 模块适配、迁移与运维文档。

---

## 能做什么

- 在 fnOS 桌面点图标打开控制台，按需启动/停止不同 Android 版本（10 / 12 / 13 / 15 / 16）
- 自定义分辨率、DPI、FPS、GPU 模式，单实例模式自动停旧实例
- 网页直接投屏（H264 Converter / Broadway / WebCodecs），带旋转、音量、电源、返回、主页、任务键
- 中文界面、码率/帧率滑块
- 8000 端口默认关闭，需要时一键开放（无密码，仅内网调试）
- 数据落在 fnOS 共享目录，文件管理里可见

## 硬件/系统基线

| 项 | 值 |
|---|---|
| 设备 | Orange Pi 5 Plus（RK3588，8 核，15GB） |
| 系统 | fnOS ARM 1.2.1011（Debian 12，内核 `6.18.18.c1276-trim`） |
| Docker | 29.x，数据目录 `/path/to/fnos-volume/docker` |
| GPU | Mali G610（`/dev/mali0`，fnOS 自带 `mali-driver`） |

## 架构

```
fnOS 桌面（http://NAS:5666 或 https://NAS:5667）
   └─ iframe  /app/redroid/          ← 统一网关（登录态校验）
        └─ unix socket  /path/to/redroid-app/target/app.sock
             └─ redroid-console 容器（network_mode: host）
                  ├─ 控制台 UI + REST API（实例、镜像、日志）
                  ├─ /s/*  → 127.0.0.1:18000  ws-scrcpy
                  ├─ docker CLI → /var/run/docker.sock
                  └─ adb → 127.0.0.1:5556 / 5571 / 5572 ...
                       └─ redroid-android13 / redroid-android16 ...
                            └─ 数据: /path/to/redroid-data/<instance>
```

## 仓库结构

```
app/                fnOS 应用源码（manifest / config / cmd / ui）
console/            控制台容器源码（Node，零依赖）
  ├─ index.js       服务端：unix socket、API、ws-scrcpy 子进程与反代
  ├─ public/        前端（原生 JS + CSS）
  ├─ Dockerfile     node:20 + adb + ws-scrcpy 运行时
  └─ wss-config.yml ws-scrcpy 配置（监听 127.0.0.1:18000）
patches/
  ├─ ws-scrcpy-fnos.patch   ws-scrcpy 全套改动（自动进流/中文/滑块/旋转/触摸修复）
  └─ ashmem-6.18.patch      redroid-modules 的 6.18 内核适配
scripts/            构建脚本（wss / ashmem / console）
tools/              迁移工具（备份、恢复脚本）
dist/redroid.fpk    安装包（手工安装用）
docs/               详细文档
```

## 快速开始（全新 fnOS）

> 假设仓库已放到 NAS 上，例如 `/path/to/build/redroid-fnos`。

### 1. 编译并加载 ashmem 模块（Android 15/16 必需）

```bash
sudo bash scripts/build-ashmem.sh
ls -l /dev/ashmem          # 应存在
```

### 2. 构建 ws-scrcpy 并放入 console 构建上下文

```bash
sudo -i
bash scripts/build-wss.sh
# 产出：/path/to/build/console/wss (含 config.yml)
```

### 3. 构建控制台镜像

```bash
cd /path/to/build/console
docker build -t redroid-console:1 .
```

### 4. 安装 fnOS 应用

```bash
sudo appcenter-cli install-fpk /path/to/dist/redroid.fpk -v 1
sudo appcenter-cli start redroid
```

然后从 fnOS 桌面打开 **Redroid 安卓**。

## 关键事实（踩过的坑）

1. **fnOS 不会自动启动应用**，也不适合用 compose 安装本地镜像（安装阶段会尝试拉镜像失败）。因此应用是「原生应用 + `cmd/main` 里 `docker run`」。
2. **网关不剥前缀**，服务端要自己处理 `/app/redroid`；socket 必须是 `target/app.sock`。
3. **binderfs 的文件系统名是 `binder`**，不是 `binderfs`；redroid 容器 privileged 会自己挂，不需要宿主机手动挂。
4. **Android 13+ 需要 `androidboot.use_memfd=true`**（内核无 ashmem 时）。
5. **Android 15/16 必须有 `/dev/ashmem`**，否则 SurfaceFlinger 崩（redroid-doc #571 / #934）。
6. **scrcpy-server 1.19 的 720p 上限**：更高分辨率在这块板子上不出帧，默认 720p。
7. **冷启动 30–45 秒**，控制台有「连接中」遮罩。
8. **ws-scrcpy 只能靠 Node 16 构建**（`node-pty@0.10` 的 ABI）。

## 文档

- [交接说明（先看这个）](docs/00-handoff.md)
- [架构与数据流](docs/01-architecture.md)
- [从旧系统迁移](docs/02-migration.md)
- [fnOS 应用与网关](docs/03-app.md)
- [控制台与 API](docs/04-console.md)
- [串流与 ws-scrcpy](docs/05-streaming.md)
- [ashmem 内核模块](docs/06-ashmem.md)
- [运维与排障](docs/07-operations.md)

## 已知限制

- fnOS ARM 为公测版，系统升级可能影响应用与内核模块。
- Android 16 首次启动较慢（可达 2–3 分钟）。
- 同时只建议跑一个实例（15GB 内存），默认开启单实例模式。
- 8000 直连无鉴权，默认关闭，仅内网调试使用。
