# 串流与 ws-scrcpy

## 方案

使用 NetrisTV/ws-scrcpy（scrcpy 1.19 + WebSocket fork），因为它的 MSE/Broadway 播放器在 **纯 HTTP** 下也能出画面；ws-scrcpy-web 依赖 WebCodecs，需要 HTTPS，官方镜像只有 amd64，本机不适用。

- ws-scrcpy 监听 `127.0.0.1:18000`
- 控制台把网关的 `/s/*` 反代到它（HTTP + WebSocket upgrade）
- 页面里用 iframe 嵌入，自动直达流，不再显示设备列表

## 构建

`patches/ws-scrcpy-fnos.patch` 是对 `NetrisTV/ws-scrcpy` master 的完整改动。

```bash
WORK=/path/to/build/wss
cd $WORK
curl -fL -o ws.tgz "https://gh-proxy.com/https://github.com/NetrisTV/ws-scrcpy/archive/refs/heads/master.tar.gz"
tar xzf ws.tgz
cd ws-scrcpy-master
patch -p1 < /path/to/patches/ws-scrcpy-fnos.patch

# 必须 Node 16（node-pty@0.10 的 ABI）
docker run --rm -v $WORK:/w -w /w/ws-scrcpy-master node:16-bullseye bash -lc \
  "npm install --ignore-scripts --no-audit --no-fund && npm rebuild node-pty && npm run dist:prod"
cd dist
docker run --rm -v $WORK:/w -w /w/ws-scrcpy-master/dist node:16-bullseye bash -lc \
  "npm install --omit=dev --ignore-scripts --no-audit --no-fund && npm rebuild node-pty"
```

把 `dist/` 放进控制台构建上下文 `console/wss/`，并写 `config.yml`：

```yaml
runGoogTracker: true
runApplTracker: false
server:
  - secure: false
    port: 18000
```

## 补丁内容

| 改动 | 说明 |
|---|---|
| 自动进流 | `DeviceTracker.maybeAutoplay`：`#!autoplay=1&udid=...&player=...` 时拿到动态 ws 地址后跳转到 `action=stream`，并强制 reload（hash 变更不会重载文档） |
| 只监听本地 | `HttpServer.listen(port, '127.0.0.1', ...)` |
| 中文 | `i18n-zh.ts`：字典 + MutationObserver + 面板 CSS，覆盖控件栏、More 面板、画面设置、熄屏/亮屏 |
| 旋转按钮 | 加到右侧 `control-buttons-list`（原来只在 More 面板） |
| 码率/帧率滑块 | 码率 1–50 Mbps、帧率 20–60 fps，带数值显示 |
| 默认值 | 8 Mbps / 60 fps / 720×720 bounds / `MseDecoder2` 存储前缀 |
| 触摸释放 | 黑边区域坐标钳制（不再判 invalid 丢 UP）+ 全局 mouseup/blur + pointer capture |
| 触摸兜底 | document `mouseup`、window `blur`、同源父页面 `mouseup` |

## 播放器

| 显示名 | code | 场景 |
|---|---|---|
| H264 Converter | `mse` | 默认，MSE，低延迟 |
| Broadway | `broadway` | WASM 软件解码，兼容性最好 |
| WebCodecs | `webcodecs` | 只在 https 下可用（安全上下文要求） |

控制台页面按协议自动选择：http 默认 mse，https 可选 webcodecs。

## 分辨率上限（重要）

scrcpy-server 1.19 在这块板子上只有 **720p 档稳定出帧**。把 bounds 调到 1080/1920 时，设备端编码器有输出但客户端收不到画面。

默认 `720×720`，用户可以在「更多 → 画面设置」里把最大宽度/高度调高再点「画面设置」应用；失败时点「重载」恢复。

要真正上 1080p+，需要换 ws-scrcpy-web（scrcpy 3.x + WebCodecs + HTTPS），属于后续工作。

## 冷启动

首次连接需要 30–45 秒（推 scrcpy-server、起编码器、握手）。控制台在画面区显示「正在连接画面…」，出帧后消失，90 秒超时提示。

## 已知问题

- 同一设备同时只能有一个流正常工作，多标签会抢编码器导致黑屏。
- 设备息屏/锁屏时画面是黑的，控制台启动实例后不会自动常亮；可用右侧「电源」键唤醒。
