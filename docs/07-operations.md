# 运维与排障

## 日常操作

```bash
# 应用
sudo appcenter-cli status redroid
sudo appcenter-cli start redroid
sudo appcenter-cli stop redroid

# 实例（通过 API，root）
S=/path/to/redroid-app/target/app.sock
H='-H X-Trim-Userid:1000 -H X-Trim-Isadmin:true'
curl -s --unix-socket $S $H http://localhost/api/state
curl -s --unix-socket $S $H -X POST http://localhost/api/instances/android13/start

# 容器
sudo docker ps
sudo docker logs -f redroid-console
sudo docker exec redroid-console adb devices
```

## 端口与安全

| 端口 | 默认 | 建议 |
|---|---|---|
| 5556/5563/5570/5571/5572 | 对 0.0.0.0 开放 | 只在内网；不要做公网端口映射 |
| 18000 | 127.0.0.1 only | 保持 |
| 8000 | 关闭 | 需要调试时在控制台右上角打开 |

控制台容器挂 `docker.sock`，等价 root。不要把它暴露到公网。

## 更新

### 改控制台代码

```bash
scp console/index.js NAS:/path/to/build/console/
scp -r console/public NAS:/path/to/build/console/
ssh NAS 'cd /path/to/build/console && docker build -t redroid-console:1 . \
  && TRIM_APPDEST=/path/to/redroid-app/target bash /path/to/redroid-app/cmd/main start'
```

注意：`cmd/main start` 是 `docker rm -f` + `docker run`，会**直接杀掉**控制台进程，正在运行的安卓实例不受影响（它们不在这个容器里）。

### 改 ws-scrcpy

重新跑 `scripts/build-wss.sh`，再重建控制台镜像。

### 改应用（fpk）

```bash
cd app && fnpack build --nosign
sudo appcenter-cli install-fpk redroid.fpk -v 1   # 已安装时可能不生效
```

`install-fpk` 对已安装应用不会升级，保险做法是应用中心手动安装，或直接覆盖 `/path/to/redroid-app` 下对应文件后重启应用。

## 常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| 应用图标打开是旧页面 | fnOS 前端缓存 / 入口还是旧的 | Ctrl+Shift+R；确认 `app_service` 表里是网关入口 |
| 画面一直黑 | 冷启动未完成 / 设备息屏 / 多标签抢占 | 等 40s；用右侧电源键唤醒；关掉其它标签 |
| 画面 90 秒超时 | ws-scrcpy 未就绪 | `docker logs redroid-console` 看 `[wss]` 输出 |
| 点「画面」仍显示设备列表 | autoplay 参数没生效 | 检查 iframe URL 是否为 `#!autoplay=1...`（不要 `#!/`） |
| Android 15/16 起不来 | 没有 `/dev/ashmem` | 重编 ashmem 模块，见 [ashmem](06-ashmem.md) |
| 启动任务 300s 超时 | Android 16 首次启动慢 | 等它自己起完，或重启实例再点一次 |
| 8000 打不开 | `exposeWss` 关闭 | 控制台右上角开关 |
| 拖到黑边松手还在按 | 旧版坐标过滤丢 UP | 确认 ws-scrcpy 补丁包含坐标钳制 |

## 卸载/重装应用

卸载会保留 `/path/to/redroid-data`（实例数据），但会：

- 删除 `/path/to/redroid-app`、`/path/to/redroid-app`
- 可能把 `redroid-console:1` 变成 dangling 镜像

重装后如果控制台起不来，先 `docker images` 看 `redroid-console:1` 是否还在，不在就重新 tag/构建。

## 备份实例数据

```bash
sudo tar --numeric-owner -czf /path/to/redroid-data-$(date +%F).tar.gz \
  -C /path/to/redroid-data .
```

必须 `--numeric-owner`，否则 Android 的 uid 会乱。

## 内核升级检查清单

1. `uname -r` 是否变化
2. `ls /dev/ashmem` 是否还在
3. 不在就重跑 `scripts/build-ashmem.sh`
4. 检查 `/dev/mali0` 是否还在（mali-driver 应用）
5. 重启后验证 Android 13 和 16 各能启动
