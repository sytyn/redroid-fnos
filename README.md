# redroid-fnos — Fnos NAS 上的 redroid（RK3588/Mali + 假外设栈）

在 Fnos NAS（RK3588）上以 Docker 容器运行 Android 12/13/14…，
自带 Mali GPU 图形栈 + 假外设（GNSS/WiFi/BLE/蜂窝），让依赖 WiFi/GPS 的应用
（如 mock-location 类）正常工作。三个成品镜像：仅 64 位、32 位兼容、32 位兼容 + Google Play。

> **占位符说明**：仓库中的内网 IP、SSH 用户名、本机/构建机/NAS 路径均已移除并替换为占位符：
> `FNOS_HOST`、`BUILD_HOST`、`VENDOR_BUILD_HOST`、`REPO_DIR`、`BACKUP_DIR` 和 `/path/to/...`。
> 运行脚本前请替换为你自己的环境；部分脚本支持通过 `FNOS_HOST` / `FNOS_SSH_HOST` 环境变量配置连接目标。

## 组件与地址
| 角色 | 地址 | 说明 |
|---|---|---|
| AOSP 构建机 | `user@BUILD_HOST`（ssh 内网 BUILD_HOST 同机） | AOSP 13（android-13.0.0_r8x）+ redroid 补丁 + Mali vendor 树；`/path/to/aosp`；构建脚本 `/path/to/build-aosp13.sh`（含镜像重打包 PACKED 标记）；产物 tar 在 `/path/to/aosp-images/{system,vendor}-cur.tgz` |
| RK3588 安卓厂商构建 | `user@VENDOR_BUILD_HOST` → `/path/to/redroid-rk3588/13.0/g12` | Mali HAL/GPU overlay 的 vendor 侧源码 |
| 测试机（跑容器） | `user@FNOS_HOST`（`sudo -n docker` 免密） | 镜像与工作区：`/path/to/redroid-work/`；`/tmp/{system,vendor,gapps-*}.tgz` 为构建产物缓存 |
| 中转 | 本机 `REPO_DIR\patches\aosp-mali\` | 所有 AOSP 改动的镜像目录；构建机 ↔ 测试机不能直连 scp，走本机中转 |

## 控制台界面（fnOS / `/app/redroid/`）

- 顶部系统概览条：控制台在线状态、内存/磁盘进度条与百分比、GPU（Mali-G610）、串流服务就绪状态。
- 实例侧栏显示运行状态、分辨率 / ANGLE 标识 / 端口；详情页含画面区、解码器切换、ADB 复制、安卓按键与横竖屏控制、元数据网格、自动刷新日志。
- 「镜像仓库」仅保留 8 个自编译 ANGLE 镜像（`redroid/redroid:{10..17}.0.0-angle`），全部标记「自编译 / ANGLE」；删除实例需在详情页点「删除」，删除容器与配置但保留数据目录。
- 新建实例默认选中 `redroid/redroid:17.0.0-angle`（AOSP 17 + ANGLE Vulkan / Mali-G610），自动带 `--cap-drop=SYS_BOOT`、`--security-opt label=disable`、`use_memfd=false`。
- 首次启动自动生成 Android 10–17 ANGLE 八个实例；启动 / 停止用右下角任务卡片展示步骤与日志；串流黑屏或超时会在画面区提示。
- 已实测 Android 17 全新 `/data` 启动：`sys.boot_completed=1`、`ro.hardware.egl=angle`、`GLES: ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0)`、`logcat -b crash` 0 行、tombstones 0 个、QuickstepLauncher 获焦。

## 推送到 Docker Hub（Windows 已登录 `sytyn`）

已全部推送（arm64，2026-12-17/18）：`docker.io/sytyn/redroid` 的 `10.0.0-angle` … `17.0.0-angle` 8 个标签。后续重推或改名可用下方脚本。

镜像保存在 fnOS NAS 上，Windows Docker Desktop 的登录态可以直接用来推送（注意 Windows 默认是 amd64，不能直接运行 arm64 镜像，但可以 load / tag / push）：

```powershell
$env:FNOS_SSH_HOST = 'user@your-fnos-host'   # 也可用 -Nas 参数指定

# 默认推送 17.0.0-angle 为 sytyn/redroid:17.0.0-angle（自动从 NAS docker save 流式 gzip 传到本机）
.\tools\push-dockerhub.ps1

# 推送全部 10–17 ANGLE 镜像（每个约 1-2GB）
.\tools\push-dockerhub.ps1 -AllAngle

# 自定义 Docker Hub 仓库名 / 只推指定 tag
.\tools\push-dockerhub.ps1 -Repo sytyn/redroid-fnos -Tags 17.0.0-angle,16.0.0-angle
```

等价手工命令（单个镜像）：

```powershell
# 在 Windows 导出 NAS 上的镜像（保留二进制流）
cmd /c 'ssh user@FNOS_HOST "sudo docker save redroid/redroid:17.0.0-angle | gzip -1" > redroid17.tar.gz'
docker load -i redroid17.tar.gz
docker tag redroid/redroid:17.0.0-angle sytyn/redroid:17.0.0-angle
docker login            # Windows 已登录可跳过
docker push sytyn/redroid:17.0.0-angle
```

## 成品镜像（测试机 docker images）
| 镜像 | 大小 | 说明 |
|---|---|---|
| `dyt/redroid:13.0.0-arm64-only-fake-wifi` | ~1.38GB | 仅 64 位；删 32 位 lib、未用应用、多余字体；**32 位 APK 不可用** |
| `dyt/redroid:13.0.0-arm64-fake-wifi` | ~1.61GB | 32 位兼容版（含 arm 运行时） |
| `dyt/redroid:13.0.0-arm64-fake-wifi-gapps` | ~4.4GB | 32 位兼容 + MindTheGapps（GmsCore/Play Store 已验证） |
| `redroid/redroid:13.0.0-a-mali-fakewifi` | ~1.68GB | A 路线自编译；32/64 位、非 GApps、Mali + 假 WiFi |
| `redroid/redroid:13.0.0-a-mali-fakewifi-bt` | ~1.68GB | A 路线；32/64 位、非 GApps、Mali + 假 WiFi（开机自动启用）+ 假蓝牙（HCI socketpair） |

启动（三版通用，`<img>` 换 tag）：
```bash
docker run -d --name redroid-test --privileged -v /path/to/redroid-13m/dataXX:/data \
  dyt/redroid:<img> \
  androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false \
  androidboot.redroid_fake_gps=1 androidboot.redroid_fake_wifi=1 androidboot.redroid_fake_bt=1 androidboot.redroid_fake_net=1 \
  ro.adb.secure=0 ro.setupwizard.mode=DISABLED
# WiFi 必需：宿主机建 dummy wlan0 并移入容器 netns，且必须置 UP
PID=$(docker inspect -f '{{.State.Pid}}' redroid-test)
ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
nsenter -t $PID -n ip link set wlan0 up
```
> 容器内 `wifi-iface-setup.sh` 是兜底（容器无 CAP_SYS_ADMIN 时建不出 dummy，
> 所以 **宿主机移入是必经路径**，console 的 fake-wifi-setup.sh 负责干这事）。

## 假 WiFi 架构（本版核心）
1. **vendor 桩 WiFi HAL**：`libwifi_hal_1_0.so` + `stub.xml`，让 WifiVendorHal 初始化通过（`libwifi_hal_stub` + `wifi-service.cpp`）。
2. **wificond nl80211 shim**（`libwificond_nl80211shim.so`，LD_PRELOAD）：伪造 `fake-phy` 让 `NL80211_CMD_GET_WIPHY` 成功；由 `wifi-shim` 服务（**必须 user root**，shell 杀不掉 wifi uid 进程）在 boot 后 `stop wificond → kill 全部 wificond → LD_PRELOAD=… exec wificond`。
3. **AIDL supplicant 桩**（`wifisupp-stub`）：Android 13 框架走 `ISupplicant/default`（AIDL，非 HIDL）；`addStaInterface` 返回桩 iface，`listInterfaces` 返回 wlan0。由 `mali.mk` 打包 + VINTF 声明。
   - 关键：VINTF 里 `<version>1</version>`（声明 2 会被 FCM≤7 判 INCOMPATIBLE 卡构建）。
4. **wlan0**：dummy 设备由宿主机创建并 `ip link set wlan0 netns $PID`；**wificond 检测到 wlan0 不存在会自杀**，所以 shim 服务会等接口出现再启动。
5. 开关：内核 cmdline `androidboot.redroid_fake_wifi=1`；GNSS/BLE/蜂窝各一个属性。

## 假蓝牙架构（2026-12-05）
1. **HIDL HAL**：`android.hardware.bluetooth@1.1-service` + VINTF 声明；HAL 通过 `dlopen("libbt-vendor.so")` 加载假 vendor 库。
2. **用户态 HCI 控制器**（`vendor/redroid/mali/fakebt/fake_bt_vendor.cpp`）：`socketpair` 连接 HAL，不依赖 `/dev/vhci`、内核 Bluetooth 或真实 UART。
3. **HCI 命令响应**：Reset/Read Version/Supported Commands/Features/Buffer Size/BD_ADDR/Local Name/LE 能力等；LE 扫描返回假 `FakeBT` 广播，BR/EDR Inquiry 返回假设备。
4. **容器兼容补丁**：
   - `alarm.cc`：`timer_create` 的 RT 属性失败时回退默认调度；
   - `btu_task.cc` / `btif_a2dp_source.cc`：`SCHED_FIFO` 失败从 fatal 降为 error；
   - 打开 `bluetooth.disabled` 限制，补 `ro.bt.bdaddr_path`。
5. 结果：`State: ON`、`Address: 01:00:00:00:00:02`、`Name: redroid13_arm64`，crash buffer 0。

## WiFi 自动启用
`60-redroid-wifi.rc` 在 `sys.boot_completed=1 && ro.boot.redroid_fake_wifi=1` 时启动
`wifi-autoenable.sh`，等待 wifi service 后自动执行
`cmd wifi set-wifi-enabled enabled`，新数据首次启动无需手动开 WiFi。

## 构建改动清单（源码在 `patches/aosp-mali/`，构建机同名路径已应用）
### vendor 树 `vendor/redroid/mali/`
- `mali.mk`：`PRODUCT_PACKAGES += wifisupp-stub wifisupp-stub-rc libwificond_nl80211shim` + `PRODUCT_COPY_FILES`（60-redroid-wifi.rc、wificond-preload.sh、wifi-iface-setup.sh → `$(TARGET_COPY_OUT_VENDOR)/…`）
- `supplicant/`：`service_gen.cpp`（由 `gen_supplicant.py` 从 AIDL 生成头自动展开全部方法）+ `Android.bp`（libbinder_ndk/libbinder/liblog）+ `wifisupp-stub.rc`（class hal，`on property:ro.boot.redroid_fake_wifi=1 → start`）
- `wificond/`：`60-redroid-wifi.rc`、`wificond-preload.sh`、`wifi-iface-setup.sh`、`wificond_shim.cpp`、`Android.bp`
- `wifi_hal_stub/`：桩 HAL + `stub.xml`
- `fakebt/`：`fake_bt_vendor.cpp`（HCI socketpair 假控制器）+ `Android.bp` + `bdaddr.txt`
- `wificond/wifi-autoenable.sh`：开机自动启用 WiFi
### device 树 `device/redroid/`
- `manifest_supplicant.xml`（VINTF AIDL 声明 version 1）
- `android.hardware.bluetooth@1.1.xml`（VINTF HIDL 声明 1.1）
- `redroid.mk`：`DEVICE_MANIFEST_FILE += manifest_supplicant.xml / android.hardware.bluetooth@1.1.xml`
- `redroid.prop`：`ro.bt.bdaddr_path=/vendor/etc/bluetooth/bdaddr.txt`
- 蓝牙补丁（`alarm.cc`、`btu_task.cc`、`btif_a2dp_source.cc`）由 `apply-fakebt.sh` 幂等应用
### gapps（仅 gapps 版）
- `.repo/local_manifests/mindthegapps.xml` → `vendor_gapps` sigma 分支
- `redroid_arm64/device.mk`：`$(call inherit-product, vendor/gapps/arm64/arm64-vendor.mk)`
- `vendor/gapps/arm64/`：注释 PRODUCT_COPY_FILES；新增 `MarkupGoogle/Android.bp`；`Android.bp` 追加 `libjni_latinimegoogle*`

## 构建产物 → 镜像导入（本仓库趟过的坑全在这）
基础镜像 `052fa02c7df6`（旧 redroid 13）的根层 `/bin /etc /lib /lib64 /sbin /product /system_ext` 是**指向 /system 的符号链接**，`/init` 也是符号链接。
`docker import` 必须用 **tar 归档** 且：
1. 根层链接/目录结构必须原样（tar 解 base-rootfs.tar 保持）；
2. 构建产物 `system-cur.tgz` 是**完整根文件系统**（./system/* + ./etc ./product…），直接叠解会在符号链接上炸；
3. gapps 的 tar **不存硬链接内容**（overlay APK 变 0 字节）→ 必须用 `docker import tgz` + `docker cp` 取内容（脚本 `gapps-assemble2.sh`）；
4. `import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]'`。
参考脚本：`patches/aosp-mali/{rebuild-root,build-gapps-image,gapps-assemble2,slim-v2,boot-check,cold-test3}.sh`。

## 后续版本（Android 12/14/15/16）的制作思路
1. `repo init -b android-12.0.0_r34`（14/15/16 同理）+ redroid-patches `apply-patch.sh`；
2. `vendor/redroid/mali/` 整目录照搬（Mali HAL 源码需按分支适配 g12/13/14…）；
3. supplicant 桩：
   - **Android 12 框架优先查 HIDL** `android.hardware.wifi.supplicant@1.x`（与 13 不同！12 用 `SupplicantHidlAdapter`）——12 版需把 `wifisupp-stub` 改成 HIDL `ISupplicant@1.2` 实现（接口方法已在 `hardware/interfaces/wifi/supplicant/1.0-1.2/*.hal` 里列好）；
   - 14+ 仍是 AIDL，VINTF version 跟随分支里 `aidl_interface` 的版本；
4. wificond shim 与 60-redroid-wifi.rc 通用（12–16 的 wificond 二进制同名）；
5. gapps：12 用 `sigma`，13 用 `tau`，14 用 `upsidedowncake`……（MindTheGapps 分支名 = Android 代号首字母）；
6. 每版验证链：boot=1 → `cmd wifi set-wifi-enabled enabled` → `Wi-Fi is enabled` + `Obtained ISupplicant binder` → `dumpsys location` gps enabled。

## 已知边界 / 注意
- 假 WiFi 只到「开关+扫描发起」层级；真实扫描结果需要 shim 伪造扫描回调（未做）。
- `wlan0` 每次容器重启都要宿主机重新移入并 UP（console 侧 `fake-wifi-setup.sh` 已自动化，勿在 index.js 里加自动逻辑）。
- `dumpsys wifi | grep "Wi-Fi is"` 有 broken pipe 噪声属正常。
- 本机构建产物 `gapps-vendor.tgz` 曾出现截断（打包与拷贝竞态），部署前必 `gzip -t`。
