# 交接说明（给下一个 agent / 未来的自己）

> 最后更新：2026-12-03
> 仓库位置：`REPO_DIR`

## 当前状态（已验证）

| 项 | 状态 |
|---|---|
| fnOS | 1.2.1011，内核 `6.18.18.c1276-trim`，主机名 `fnos-host`，IP `FNOS_HOST` |
| SSH | `user@FNOS_HOST`，已配置免密，`sudo` 免密 |
| 应用 | `redroid` 已安装、运行中，入口 `/app/redroid`（网关） |
| 控制台镜像 | `redroid-console:1`（Node20 + adb + ws-scrcpy Node16） |
| 实例 | `android13`（5556）、`android16`（5572）等，数据在 `/path/to/redroid-data` |
| ashmem | `ashmem_linux.ko` 已编译加载，`/dev/ashmem` 存在，开机自动加载 |
| 串流 | ws-scrcpy `127.0.0.1:18000`，控制台 `/s/` 反代；8000 直连默认关 |
| Android 16 | 已验证 `sys.boot_completed=1`，需要 `/dev/ashmem` |
| 备份 | Windows `BACKUP_DIR`（6.26GB，SHA256 校验过） |

## 服务器上的固定路径

```
/path/to/redroid-app                    应用安装目录（target -> /path/to/redroid-app）
/path/to/redroid-app/target/app.sock    控制台 socket
/path/to/redroid-data/             实例数据（fnOS 共享目录 redroid）
/path/to/redroid-data/console/     instances.json / settings.json
/path/to/build/console             控制台构建上下文（含 wss/）
/path/to/build/wss                 ws-scrcpy 源码与 dist
/path/to/build/rmods               redroid-modules 源码
/path/to/redroid-backup            迁移备份副本
/path/to/redroid-guard             卸载前的数据保险副本
```

## 常用命令

```bash
# 应用
sudo appcenter-cli status redroid
sudo appcenter-cli start redroid
sudo appcenter-cli stop redroid

# 控制台（socket 直连，绕过网关）
S=/path/to/redroid-app/target/app.sock
H='-H X-Trim-Userid:1000 -H X-Trim-Isadmin:true'
curl -s --unix-socket $S $H http://localhost/api/state

# 容器
sudo docker ps
sudo docker logs -f redroid-console
sudo docker exec redroid-console adb devices

# 重建
sudo bash scripts/build-ashmem.sh
sudo bash scripts/build-wss.sh
sudo bash scripts/build-console.sh
```

## 重要实现细节（改代码前必读）

1. 应用是**原生应用**，`cmd/main` 里 `docker run` 控制台；不要改回 docker-project（安装阶段会拉本地镜像失败）。
2. 网关**不剥** `/app/redroid` 前缀；socket 必须是 `target/app.sock`。
3. ws-scrcpy 必须用 **Node 16** 构建与运行（node-pty 0.10 ABI）。
4. 触摸问题：canvas 覆盖黑边，坐标曾被判 invalid 导致 ACTION_UP 被丢；修复是坐标钳制（见 `docs/05-streaming.md`）。
5. 默认 720p 是这块板子的稳定上限，更高分辨率编码器不出帧。
6. 8000 开关是控制台里的 TCP 转发，不是 iptables。

## 未完成 / 可选改进

- 自编译 AOSP 13 镜像已交付（2026-12-04）：fnOS 上 `redroid/redroid:13.0.0-sytyn`，
  实测 `boot_completed=1` + `GLES: ARM, Mali-G610, OpenGL ES 3.2`（真 Mali 加速）。
  构建/打包细节见 `docs/08-aosp-build.md`；裸镜像的 5 个启动阻塞点由
  `patches/aosp-mali/folding-patch.py` 折回源码。
  注意：手工验证容器 `redroid-13aosp` 占着 5557，与控制台默认实例
  `android13aosp` 容器名不同但端口相同——二选一。
  镜像无 WebView / GApps；builder 上 `redroid.xml` 已恢复 kernel/configs、cts、
  cuttlefish、virtual-device 等依赖项目。fnOS 残留 `/path/to/redroid-13m/data*`、
  `/path/to/cnf-data`、`/path/to/redroid-import/*.tgz` 可删。
- 2026-12-05：A 路线新增假 WiFi 自动启用 + 假蓝牙，镜像
  `redroid/redroid:13.0.0-a-mali-fakewifi-bt`（1.68GB，32/64 位，非 GApps）。
  实测 WiFi 冷启动自动 `Wifi is enabled`，蓝牙 `State: ON` /
  `Address 01:00:00:00:00:02` / `Name redroid13_arm64`，`logcat -b crash` 0 行。
  源码在 `patches/aosp-mali/fakebt/`、`wifi-autoenable.sh`、
  `apply-fakebt.sh`；蓝牙 RT 调度补丁也由 `apply-fakebt.sh` 幂等应用。
  构建机 `device.mk` 已恢复 GApps 继承，构建产物为临时注释后的非 GApps 版。
- 1080p+ 串流：需要迁移到 ws-scrcpy-web（scrcpy 3.x + WebCodecs + HTTPS），工作量大。
- 8000 直连无鉴权：如需加强，可加临时 token 或反向代理鉴权。
- `appcenter-cli install-fpk` 不支持升级；升级只能应用中心手动安装或直接覆盖文件。
- 镜像导入（上传 tar → docker load）接口尚未实现，页面只有拉取。
- 多实例并发只做了单实例开关，没有内存预算检查。

## 交接检查清单

- [ ] `git -C REPO_DIR status` 干净
- [ ] `ssh user@FNOS_HOST 'ls /dev/ashmem'` 存在
- [ ] `curl` socket `/api/state` 返回 `ok:true`
- [ ] 桌面打开应用能看到控制台
- [ ] 点「画面」能出图（冷启动等 40s）
