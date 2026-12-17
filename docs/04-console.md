# 控制台与 API

控制台是一个零依赖 Node 服务（`console/index.js`），跑在 `redroid-console` 容器里：

- `network_mode: host`
- 挂 `docker.sock`（启停实例）、`/usr/bin/docker`（宿主机 CLI）、`/dev/mali0`、`/dev/ashmem`
- 挂 `${TRIM_APPDEST}` 写 `app.sock`
- 挂 `/path/to/redroid-data` 作为 `/data`

## 进程

```
tini → node index.js
        ├─ HTTP on /target/app.sock
        └─ spawn /opt/node16/node /wss/index.js   (ws-scrcpy, 127.0.0.1:18000)
```

ws-scrcpy 用 Node 16 运行（`node-pty@0.10` 的 ABI），控制台本体用 Node 20。

## API

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/state` | 实例（含 `imageReady`）、镜像（只含 redroid）、镜像目录、系统信息、设置、wss 就绪 |
| GET | `/api/system` | 内存/磁盘/Mali |
| PATCH | `/api/settings` | `singleInstance`、`exposeWss` |
| POST | `/api/images/pull` | 拉取目录内官方镜像（返回 taskId；自编译镜像拒绝在线拉取） |
| DELETE | `/api/images` | 删除本地未使用镜像（body `{image}`） |
| POST | `/api/instances` | 新建实例（`fake` 缺省按镜像自动推断） |
| PATCH | `/api/instances/:id` | 改名称/分辨率/DPI/FPS/GPU/端口/`fake` |
| DELETE | `/api/instances/:id` | 删除容器与配置 |
| POST | `/api/instances/:id/start` | 返回 taskId |
| POST | `/api/instances/:id/stop` | 返回 taskId |
| POST | `/api/instances/:id/restart` | 停 + 起 |
| POST | `/api/instances/:id/key` | 按键（back/home/recents/power/wake/volup/voldown…） |
| POST | `/api/instances/:id/rotate` | 旋转（`landscape`/`portrait`/`toggle`） |
| GET | `/api/tasks/:id` | 轮询任务阶段（含 kind/image/logs/error） |
| GET | `/api/instances/:id/logs?tail=N` | 运行中返回 logcat，否则 docker logs/状态 |

写操作要求 `X-Trim-Isadmin: true`。

## 启动流水线

```
image      检查镜像是否存在
stop-others（单实例模式）停止其它实例
create     不存在则 docker create（--privileged、端口、/data、mali、ashmem、use_memfd、假外设 cmdline）
start      docker start + 1.5s 后校验存活
wifi       fake 实例执行 fake-wifi-setup.sh：宿主机建 dummy/veth 并移入容器 netns 改名 wlan0、置 UP
adb        每 2s 执行一次 getprop sys.boot_completed，最多 150 次（300s）
ready      成功后自动 adb connect 127.0.0.1:<port>
```

每个实例有串行锁，stop/start 不会互相踩。

## 配置持久化

`/path/to/redroid-data/console/`

- `instances.json`：实例数组（id、name、image、分辨率、gpu、port、dataDir、container、fake）
- `settings.json`：`{ "singleInstance": true, "exposeWss": false }`

首次启动会自动生成 5 个实例（Android 13/12/11 自编译 + Android 16/10 官方），自编译镜像默认带 `fake: true` 与 `gpu: "mali"`。

## 前端界面

- 实例列表：运行状态、分辨率/渲染/端口；镜像未下载时有提示。
- 详情页：画面区（解码器切换、加载/超时提示）、ADB 复制、设备按键/横竖屏控制栏、元数据网格、每 5 秒刷新的设备日志。
- 镜像仓库弹窗：自编译 11/12/13 置顶（标记自编译/推荐/假外设），官方镜像可拉取，本地镜像可删除（被实例引用时禁止删除）。
- 任务卡片：启动/停止/重启/拉取镜像的当前步骤与最近日志，失败时保留红色错误信息。
- 新建实例默认选本地自编译 Android 13，并自动设置 Mali、假外设与名称。

## 8000 直连开关

- 默认 `exposeWss=false`：只有 `127.0.0.1:18000` 在监听
- 打开：控制台在 `0.0.0.0:8000` 起一个 TCP 转发 → `127.0.0.1:18000`
- 关闭：端口直接消失

设计原因：ws-scrcpy 不支持绑定指定地址，而它本身没有鉴权；把 8000 变成一个可控的、默认关闭的调试入口。

## 日志

redroid 容器不写 stdout，所以 `/logs` 优先读设备 `adb logcat -d -t N`；容器未运行则回退 `docker logs` 或返回状态提示。
