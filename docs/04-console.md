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
| GET | `/api/state` | 实例、镜像（只含 redroid）、系统信息、设置、wss 就绪 |
| GET | `/api/system` | 内存/磁盘/Mali |
| PATCH | `/api/settings` | `singleInstance`、`exposeWss` |
| POST | `/api/instances` | 新建实例 |
| PATCH | `/api/instances/:id` | 改名称/分辨率/DPI/FPS/GPU/端口 |
| DELETE | `/api/instances/:id` | 删除容器与配置 |
| POST | `/api/instances/:id/start` | 返回 taskId |
| POST | `/api/instances/:id/stop` | 返回 taskId |
| POST | `/api/instances/:id/restart` | 停 + 起 |
| GET | `/api/tasks/:id` | 轮询启动阶段 |
| GET | `/api/instances/:id/logs?tail=N` | 运行中返回 logcat，否则 docker logs/状态 |

写操作要求 `X-Trim-Isadmin: true`。

## 启动流水线

```
image      检查镜像是否存在
stop-others（单实例模式）停止其它实例
create     不存在则 docker create（--privileged、端口、/data、mali、ashmem、use_memfd）
start      docker start + 1.5s 后校验存活
adb        每 2s 执行一次 getprop sys.boot_completed，最多 150 次（300s）
ready      成功后自动 adb connect 127.0.0.1:<port>
```

每个实例有串行锁，stop/start 不会互相踩。

## 配置持久化

`/path/to/redroid-data/console/`

- `instances.json`：实例数组（id、name、image、分辨率、gpu、port、dataDir、container）
- `settings.json`：`{ "singleInstance": true, "exposeWss": false }`

首次启动会自动生成 5 个实例（Android 13/16/15/12m/10）。

## 8000 直连开关

- 默认 `exposeWss=false`：只有 `127.0.0.1:18000` 在监听
- 打开：控制台在 `0.0.0.0:8000` 起一个 TCP 转发 → `127.0.0.1:18000`
- 关闭：端口直接消失

设计原因：ws-scrcpy 不支持绑定指定地址，而它本身没有鉴权；把 8000 变成一个可控的、默认关闭的调试入口。

## 日志

redroid 容器不写 stdout，所以 `/logs` 优先读设备 `adb logcat -d -t N`；容器未运行则回退 `docker logs` 或返回状态提示。
