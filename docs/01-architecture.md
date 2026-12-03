# 架构与数据流

## 组件

| 组件 | 位置 | 职责 |
|---|---|---|
| fnOS 应用 | `/path/to/redroid-app` | 应用元数据、生命周期脚本、网关入口 |
| 控制台容器 | `redroid-console:1` | UI/API、启停实例、拉取镜像、反代 ws-scrcpy |
| ws-scrcpy | 控制台容器内 `127.0.0.1:18000` | 把 scrcpy 的 H264 流转成网页可播 |
| redroid 容器 | `redroid-<instance>` | 安卓实例，privileged，端口映射到宿主机 |
| ashmem 模块 | `/lib/modules/<kernel>/updates/ashmem_linux.ko` | Android 15/16 的共享内存设备 |

## 请求路径

```
浏览器 / fnOS 桌面
  │  https://NAS:5667/app/redroid/            （或 http:5666）
  ▼
nginx  location /app/  →  unix:/var/run/trim_http_cgi.socket
  │  校验登录态，附加 X-Trim-Userid / X-Trim-Isadmin
  ▼
/path/to/redroid-app/target/app.sock
  │  控制台 Node 服务（HTTP + WebSocket）
  ├─ /app/redroid/           静态 UI
  ├─ /app/redroid/api/*      REST API
  └─ /app/redroid/s/*        → 127.0.0.1:18000（ws-scrcpy）
```

要点：

- 网关**不剥前缀**，Node 服务同时兼容带/不带 `/app/redroid` 的路径。
- 网关对 `/app/` 设置了 `Upgrade`/`Connection: upgrade`，WebSocket 可用。
- 请求体会被 nginx 缓冲，所以进度接口用轮询而不是 SSE。

## 实例数据

```
/path/to/redroid-data/                  ← fnOS 共享目录「redroid」
├─ console/instances.json                 ← 实例配置（持久化）
├─ console/settings.json                  ← singleInstance / exposeWss
├─ android/                               ← Android 13 主力实例 /data
├─ android10/  android12m/  android15/  android16/
└─ imports/                               ← 预留：离线镜像包
```

## 端口

| 端口 | 监听 | 说明 |
|---|---|---|
| 5556 | 0.0.0.0 | 主力实例 ADB（可改） |
| 5563 / 5570 / 5571 / 5572 | 0.0.0.0 | 其它实例 ADB |
| 18000 | 127.0.0.1 | ws-scrcpy，只允许容器内访问 |
| 8000 | 0.0.0.0（可选） | 控制台的「直连 8000」开关，默认关 |

## 权限模型

- 控制台容器挂 `docker.sock`，等价 root，只在 NAS 内网使用。
- 控制台内所有写操作要求 `X-Trim-Isadmin: true`（来自网关）。
- 直接访问 8000 时没有登录态，因此默认关闭。
