# 自编译 Android 11（Mali + 假 WiFi/蓝牙）

> 分支：`android11-mali-fakewifi-bt`
> 构建机源码：`/path/to/aosp11`
> AOSP tag：`android-11.0.0_r48`
> Redroid：`device/redroid` = `redroid-11.0.0`，`vendor/redroid` = `master`
> 目标镜像：`redroid/redroid:11.0.0-a-mali-wifi-bt`（暂定）

## 当前状态（2026-12-10，已验证）

| 项 | 状态 |
|---|---|
| 分支/脚本 | ✅ `android11-mali-fakewifi-bt` |
| AOSP 11 编译 | ✅ 成功，产物 `/path/to/aosp-images11/{system,vendor}-cur.tgz`（516M / 137M） |
| 成品镜像 | ✅ `redroid/redroid:11.0.0-a-mali-wifi-bt`（1.61GB） |
| Mali | ✅ `boot_completed=1`、`GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0...`、`sys.gmali.version=g13p0-01eac0-x-3@0` |
| 假 WiFi | ✅ `Wifi is enabled`、`numSupplicantCrashes=0`、wificond 加载 shim、开机自动启用 |
| 假蓝牙 | ✅ `state: ON`、`enabled: true`、`Address: 3C:5A:B4:01:02:03` |
| crash buffer | ✅ 0 |

## 为什么 Android 11 可以直接用 Android 12 的 Mali 栈

Android 11（R）已经引入 gralloc4：

- `frameworks/native/libs/ui/GraphicBufferMapper.cpp` 优先实例化
  `Gralloc4Mapper`，然后才是 3/2；
- `GraphicBufferAllocator` 同样优先 `Gralloc4Allocator`；
- `hardware/interfaces/graphics/mapper/4.0` 和 `allocator/4.0` 的 HAL 接口在
  AOSP 11 源码里已经存在；
- `frameworks/native/libs/gralloc/types` 的 `libgralloctypes` 与 Android 12
  是同一代（AIDL `common` 类型、Cta861_3/SMPTE 等函数齐全）。

所以 Android 12（iceblacktea `g13p0`）的 `mapper@4.0-impl-bifrost`、
`allocator@4.0-impl-bifrost`、`libGLES_mali.so` 在 Android 11 上 ABI 兼容。

Android 11 与 12 的差异只有一个：**AOSP 11 只带 allocator 4.0 的接口，
不带 `android.hardware.graphics.allocator@4.0-service`**。因此
`mali11.mk` 从 Android 12 vendor 镜像里拷：

- `bin/hw/android.hardware.graphics.allocator@4.0-service`
- `etc/init/android.hardware.graphics.allocator@4.0-service.rc`

同时 VINTF 用 `manifest_graphics11.xml` 声明 mapper 4.0（passthrough）和
allocator 4.0（hwbinder）。redroid 自带的 allocator 2.0 / mapper 2.1 保留，
libui 会优先选 4.0。

Mali 用户态复用 `/path/to/mali-overlay11/mali`（由 Android 12 的
`/path/to/mali-overlay12/mali` 复制），必须保持：

- `TARGET_BOARD_PLATFORM := rk3588` 放 **BoardConfig**；
- 预编译 ELF 拷贝开关 `BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true`
  也放 BoardConfig；
- `mali11.rc` 把 `libdrm.so.2` symlink 成 `libdrm.so`，并把
  `/dev/dma_heap/*` 改成 0666（预编译 allocator 以读写方式打开）；
- 启动参数 `androidboot.use_memfd=false`。

## 源码同步

```bash
mkdir -p /path/to/aosp11 && cd /path/to/aosp11
export REPO_URL=file:///path/to/redroid-mirror/git-repo
repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest \
  -b android-11.0.0_r48 --depth=1 --repo-rev=stable
cp <repo>/patches/aosp-mali/local_manifests11.xml .repo/local_manifests/redroid.xml
repo sync -c -j4 --retry-fetches=10 --no-tags --no-clone-bundle
```

- USTC 用 `-j8` 容易 429，`-j4` + `--retry-fetches=10`。
- `/path/to/redroid-patches/android-11.0.0_r48` 已存在。
- chroot 仍是 `/path/to/focal`；`/etc/mtab -> /proc/mounts` 已修好。

## redroid 补丁 + 应用

```bash
/path/to/redroid-patches/apply-patch.sh /path/to/aosp11 android-11.0.0_r48
bash /path/to/apply-mali11.sh  /path/to/aosp11 /path/to/mali-overlay11/mali
bash /path/to/apply-wifi11.sh  /path/to/aosp11 /path/to/mali-overlay11/wifi11
bash /path/to/apply-bt11.sh    /path/to/aosp11
bash /path/to/build-aosp11.sh
```

产物：

```text
/path/to/aosp-images11/system-cur.tgz
/path/to/aosp-images11/vendor-cur.tgz
```

## 假 WiFi（Android 11 与 12 的差异）

Android 11 框架走 HIDL supplicant **1.3**（Android 12 是 1.4），其余方案相同：

- `libwifi_hal_1_0.so` 桩 + `stub.xml`；
- `wificond` 用 `LD_PRELOAD` 加载 `libwificond_nl80211shim.so`；
- 真 `wpa_supplicant`（HIDL 1.3）+ nl80211 shim；
- `60-redroid-wifi.rc` 开机自动启用。

`apply-wifi11.sh` 会自动：

- 给 `hidl/1.3/android.hardware.wifi.supplicant-service.rc` 加 `LD_PRELOAD`；
- 把 `system/connectivity/wificond/net/netlink_manager.cpp` 的 `send()`
  改成带 kernel sockaddr 的 `sendto()`（shim 拦截的是 sendto）；
- 给 `BoardConfig.mk` 补 `WPA_SUPPLICANT_VERSION` 等变量（否则
  `external/wpa_supplicant_8` 不参与编译，镜像里没有 supplicant）。

已知踩坑（来自 Android 12 分支，11 若复现按同样处理）：HIDL supplicant
需要 `/data/vendor/wifi/wpa/sockets`，`60-redroid-wifi.rc` 已在
`post-fs-data` 建目录；wificond 与 libnl 的收发路径不同，shim 同时包装了
`send/sendto/sendmsg` 和 `select/poll/read/recv/recvfrom/recvmsg`。

### Android 11 的 wifi 厂商 HAL 差异

Android 12 的 `wifi@1.5` HAL 支持 `/vendor/etc/wifi/vendor_hals/*.xml`
描述符，A13 那套 `libwifi_hal_1_0.so` 桩就是靠它加载的。**Android 11 没有
这个 loader**：`frameworks/opt/net/wifi/libwifi_hal/wifi_hal_fallback.cpp`
直接返回 `WIFI_ERROR_NOT_SUPPORTED`。`apply-wifi11.sh` 会把该 fallback 改成
`dlopen("/vendor/lib64/libwifi_hal_1_0.so")` 并调用
`init_wifi_vendor_hal_func_table`，这样 11 的 `wifi@1.0-service` 也能拿到桩。
`stub.xml` 继续保留但不依赖它。

## 假蓝牙（Android 11）

redroid 11 设备树自带 `android.hardware.bluetooth@1.1-service.sim`
（VINTF `android.hardware.bluetooth@1.1.xml`），与 Android 12 一样用
RootCanal 模拟控制器，不需要 13 的自定义 `libbt-vendor`。

容器里缺少 `SCHED_FIFO` 权限会导致蓝牙栈 fatal/重启，`apply-bt11.sh` 打三处：

- `system/bt/osi/src/alarm.cc`：RT timer 创建失败后用默认调度重试；
- `system/bt/stack/btu/btu_task.cc`、`system/bt/btif/src/btif_a2dp_source.cc`：
  `LOG(FATAL)` 降为 `LOG(ERROR)`；
- `system/bt/hci/src/hci_layer.cc`：HCI 线程 RT 失败不再 `goto error`。

## 编译时踩的坑（本次已修）

| 现象 | 原因 | 处理 |
|---|---|---|
| `wifi_hal_fallback.cpp: android-base/logging.h not found` | fallback 静态库只带 `libhardware_legacy_headers` | 改用 `log/log.h`，给模块加 `liblog_headers` |
| `no member named wifi_get_supported_iface_name` | A11 的 `wifi_hal_fn` 没有这个成员（A12 才有） | 从桩代码删除该函数和赋值 |
| `cannot locate symbol AHardwareBuffer_getId` | g13p0 的 `libGLES_mali.so` 需要 API 31 的 C 接口，A11 只暴露了 C++ `GraphicBuffer::getId()` | 在 `libnativewindow` backport 该包装并加入导出表 |
| `libnativewindow ABI has EXTENDING CHANGES` | LLNDK ABI 检查把新增符号也判失败 | `SKIP_ABI_CHECKS=true m`（新增符号向后兼容） |
| BT `gatt_free` SIGSEGV | `BTU_StartUp` 拿不到 `SCHED_FIFO` 后走 `BTU_ShutDown → btu_free_core`，但 `btu_init_core` 尚未执行 | `btu_init.cc` 的 RT 失败改为记录错误并继续 |
| 重跑 apply 后 `wifi11.mk` 不存在 | `apply-mali11.sh` 的 `rm -rf` 删掉了 wifi11 | 改为增量覆盖，保留 `wifi11/` |
| 构建失败仍打包旧镜像 | 脚本缺 `pipefail` | `build-aosp11.sh` 加 `set -o pipefail` |

## 验证

```bash
docker exec redroid-a11 sh -c 'getprop sys.boot_completed'       # 1
docker exec redroid-a11 sh -c 'getprop ro.build.version.release' # 11
docker exec redroid-a11 sh -c 'getprop ro.hardware.egl'          # mali
docker exec redroid-a11 sh -c 'dumpsys SurfaceFlinger | grep GLES'
# GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0-...
docker exec redroid-a11 sh -c 'dumpsys wifi | grep -m1 "Wi-Fi is"'
# Wi-Fi is enabled
docker exec redroid-a11 sh -c 'dumpsys bluetooth_manager | grep -E "state:|address:"'
# state: ON
# address: 3C:5A:B4:01:02:03
docker exec redroid-a11 sh -c 'logcat -b crash -d | wc -l'      # 0
```

实测结果（2026-12-10）：

```text
sys.boot_completed=1
ro.build.version.release=11
ro.hardware.egl=mali
sys.gmali.version=g13p0-01eac0-x-3@0
GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0-01eac0.bce9c6a1f205f86589d60cabb0509764
Wi-Fi is enabled
mWifiLogProto.numSupplicantCrashes=0
bluetooth_manager: enabled=true, state=ON, address=3C:5A:B4:01:02:03
crash buffer: 0 lines
```

启动参数：

```bash
--device /dev/mali0
androidboot.hardware=redroid
androidboot.redroid_gpu_mode=mali
androidboot.use_memfd=false
androidboot.redroid_fake_wifi=1
androidboot.redroid_fake_gps=1
ro.adb.secure=0
```

宿主机仍需把 dummy `wlan0` 移入容器 netns 并置 UP（控制台
`fake-wifi-setup.sh` 已自动处理）。

## 打包/导入

构建机产物：

```text
/path/to/aosp-images11/system-cur.tgz
/path/to/aosp-images11/vendor-cur.tgz
```

经本机中转拉到 fnOS 后（构建机 ↔ 测试机不能直连）：

```bash
bash scripts/repack-redroid11.sh system-cur.tgz vendor-cur.tgz \
  redroid/redroid:11.0.0-a-mali-wifi-bt
```

脚本会按要求校验 `vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so`、
allocator 4.0 service 和 `libGLES_mali.so` 存在，再用
`docker import --platform linux/arm64` 导入。

## 待办

1. 控制台实例 `android11a`（端口 5565）已跑通；手工验证容器
   `redroid-a11`（端口 5581，数据
   `/path/to/redroid-work/a11-test-data3`）可删除。
2. 控制台已接入：实例会传 `androidboot.redroid_fake_wifi/bt/gps/net=1`，
   并在容器启动后自动执行 `fake-wifi-setup.sh` 把宿主 dummy 移入容器
   netns。控制台容器需要 `--privileged --pid=host` 和镜像内 `iproute2`
   （`console/Dockerfile` 已加），否则 `ip link`/`nsenter` 无法操作宿主
   netns。
3. 假 WiFi 仍只到「开关 + 发起扫描」层级；扫描结果为空，不伪造 AP。
4. 蓝牙为 RootCanal 模拟控制器，可开关/配对，但没有真实射频。
5. 32 位运行时已包含；GApps 未包含。
