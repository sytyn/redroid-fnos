# redroid-fnos — Fnos NAS 上的 redroid（RK3588/Mali + 假外设栈）

在 Fnos NAS（RK3588）上以 Docker 容器运行 Android 12/13/14…，
自带 Mali GPU 图形栈 + 假外设（GNSS/WiFi/BLE/蜂窝），让依赖 WiFi/GPS 的应用
（如 mock-location 类）正常工作。三个成品镜像：仅 64 位、32 位兼容、32 位兼容 + Google Play。

## 组件与地址
| 角色 | 地址 | 说明 |
|---|---|---|
| AOSP 构建机 | `user@BUILD_HOST`（ssh 内网 BUILD_HOST 同机） | AOSP 13（android-13.0.0_r8x）源码 `/path/to/aosp` + 脚本 `/path/to/build-aosp13.sh`；AOSP 12（android-12.0.0_r34）源码 `/path/to/aosp12` + 脚本 `/path/to/build-aosp12.sh`；产物 tar 分别在 `/path/to/aosp-images/`、`/path/to/aosp-images12/` |
| RK3588 安卓厂商构建 | `user@VENDOR_BUILD_HOST` → `/path/to/redroid-rk3588/13.0/g12` | Mali HAL/GPU overlay 的 vendor 侧源码 |
| 测试机（跑容器） | `user@FNOS_HOST`（`sudo -n docker` 免密） | 镜像与工作区：`/path/to/redroid-work/`；`/tmp/{system,vendor,gapps-*}.tgz` 为构建产物缓存 |
| 中转 | 本机 `REPO_DIR\patches\aosp-mali\` | 所有 AOSP 改动的镜像目录；构建机 ↔ 测试机不能直连 scp，走本机中转 |

## 成品镜像（测试机 docker images）
| 镜像 | 大小 | 说明 |
|---|---|---|
| `dyt/redroid:13.0.0-arm64-only-fake-wifi` | ~1.38GB | 仅 64 位；删 32 位 lib、未用应用、多余字体；**32 位 APK 不可用** |
| `dyt/redroid:13.0.0-arm64-fake-wifi` | ~1.61GB | 32 位兼容版（含 arm 运行时） |
| `dyt/redroid:13.0.0-arm64-fake-wifi-gapps` | ~4.4GB | 32 位兼容 + MindTheGapps（GmsCore/Play Store 已验证） |
| `redroid/redroid:13.0.0-a-mali-fakewifi` | ~1.68GB | A 路线自编译；32/64 位、非 GApps、Mali + 假 WiFi |
| `redroid/redroid:13.0.0-a-mali-fakewifi-bt` | ~1.68GB | A 路线；32/64 位、非 GApps、Mali + 假 WiFi（开机自动启用）+ 假蓝牙（HCI socketpair） |
| `redroid/redroid:12.0.0-a-mali-wifi-bt` | ~1.60GB | A 路线自编译 Android 12；32/64 位、非 GApps、Mali-G610 + 假 WiFi（真实 wpa_supplicant + nl80211 shim，开机自动启用）+ 假蓝牙（RootCanal sim HAL） |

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

## Android 12（`redroid/redroid:12.0.0-a-mali-wifi-bt`）
Android 12 与 13 的外设栈差别很大，完整构建记录见
`docs/10-android12-build.md`，要点：

- **Mali**：Android 12 用 HIDL mapper/allocator 2.0/4.0（不是 13 的 AIDL allocator），
  overlay 在 `patches/aosp-mali/mali12.mk`；Mali 用户态取自
  `iceblacktea/redroid-arm64:12.0.0-250116`（g13p0）。
- **假 WiFi**：不再写 `ISupplicant` 桩，改用**真实 `wpa_supplicant`（HIDL 1.4）**
  \+ `libwificond_nl80211shim.so`（同时注入 wificond 与 supplicant）。
  shim 需要同时处理 wificond 的 `send/sendto/read/poll` 和 libnl 的
  `sendmsg/recvmsg(MSG_PEEK)/select`。
- **关键坑**：redroid 的 BoardConfig 没有 `WPA_SUPPLICANT_VERSION`，
  整个 `external/wpa_supplicant_8` 不会被构建；`apply-wifi12.sh` 会补
  `WPA_SUPPLICANT_VERSION/WPA_SUPPLICANT_DRIVER/WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY`。
- **假蓝牙**：直接用 redroid 12 自带的 `android.hardware.bluetooth@1.1-service.sim`，
  仅需给 system/bt 打容器 RT 调度补丁（`apply-bt12.sh`）。
- **UI 修复**：g13p0 Mali 的 `eglSetDamageRegionKHR` 会返回 `EGL_BAD_ACCESS`，
  hwui 将其视为致命；`mali12.mk` 关闭 partial update，`mali12.rc` 把
  `/dev/dma_heap/*` 改为 0666（预编译 allocator 以读写方式打开）。

验证结果：`boot=1`、`GLES: ARM, Mali-G610, OpenGL ES 3.2`、
`Wi-Fi is enabled`、`numSupplicantCrashes=0`、蓝牙 `State: ON` /
`redroid12_arm64` / `3C:5A:B4:01:02:03`，crash buffer 为空。

## 后续版本（Android 14/15/16）的制作思路
1. `repo init -b android-12.0.0_r34`（14/15/16 同理）+ redroid-patches `apply-patch.sh`；
2. `vendor/redroid/mali12/` 整目录照搬（Mali HAL 源码需按分支适配 g12/13/14…）；
3. 假 WiFi：
   - **Android 12** 用真实 `wpa_supplicant`（HIDL 1.x）+ 通用 nl80211 shim，参考
     `patches/aosp-mali/apply-wifi12.sh`；
   - **Android 13** 用 AIDL `wifisupp-stub` + 同一个 shim；
   - 14+ 仍是 AIDL，VINTF version 跟随分支里 `aidl_interface` 的版本；
4. wificond shim 与 60-redroid-wifi.rc 通用（12–16 的 wificond 二进制同名）；
5. gapps：12 用 `sigma`，13 用 `tau`，14 用 `upsidedowncake`……（MindTheGapps 分支名 = Android 代号首字母）；
6. 每版验证链：boot=1 → `cmd wifi set-wifi-enabled enabled` → `Wi-Fi is enabled` + `numSupplicantCrashes=0` → 蓝牙 `State: ON` → crash buffer 为空。

## 已知边界 / 注意
- 假 WiFi 只到「开关 + 扫描发起」层级；扫描结果由 shim 返回空列表，不伪造真实 AP。
- A12 的凭据/配置目录 `/data/vendor/wifi/wpa` 由 `60-redroid-wifi.rc` 在 `post-fs-data` 创建；
  如果宿主机 dma_heap 权限异常，UI 会因硬件位图分配失败崩溃，`mali12.rc` 已统一 chmod 0666。
- `wlan0` 每次容器重启都要宿主机重新移入并 UP（console 侧 `fake-wifi-setup.sh` 已自动化，勿在 index.js 里加自动逻辑）。
- `dumpsys wifi | grep "Wi-Fi is"` 有 broken pipe 噪声属正常。
- 本机构建产物 `gapps-vendor.tgz` 曾出现截断（打包与拷贝竞态），部署前必 `gzip -t`。
