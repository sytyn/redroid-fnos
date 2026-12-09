# 自编译 Android 12（Mali + 假 WiFi/蓝牙）

> 分支：`android12-mali-fakewifi-bt`
> 构建机源码：`/path/to/aosp12`
> AOSP tag：`android-12.0.0_r34`
> Redroid：`device/redroid` = `redroid-12.0.0`，`vendor/redroid` = `master`
> 成品镜像：`redroid/redroid:12.0.0-a-mali-wifi-bt`

## 当前状态（2026-12-09，已验证）

| 项 | 状态 |
|---|---|
| AOSP 12 编译 | ✅ 成功，产物 `/path/to/aosp-images12/{system,vendor}-cur.tgz` |
| Mali | ✅ `ro.build.version.release=12`、`GLES: ARM, Mali-G610, OpenGL ES 3.2`、`sys.gmali.version=g13p0-01eac0-x-3@0` |
| 蓝牙 | ✅ `State: ON`、`Name: redroid12_arm64`、`Address: 3C:5A:B4:01:02:03`、crash buffer 0 |
| 假 WiFi | ✅ `Wi-Fi is enabled`、`numSupplicantCrashes=0`、开机自动启用 |
| UI/显示 | ✅ SystemUI/Launcher 不再崩溃（dma_heap 0666 + 关闭 hwui partial update） |
| crash buffer | ✅ 空 |

## 源码同步

```bash
mkdir -p /path/to/aosp12 && cd /path/to/aosp12
export REPO_URL=file:///path/to/redroid-mirror/git-repo
repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest \
  -b android-12.0.0_r34 --depth=1 --repo-rev=stable
cp <repo>/patches/aosp-mali/local_manifests12.xml .repo/local_manifests/redroid.xml
repo sync -c -j2 --retry-fetches=10 --no-tags --no-clone-bundle
```

注意：

- USTC 用 `-j8` 很容易 429 限流，建议 `-j2 --retry-fetches=10`。
- 不要启用 `url.insteadOf` 到 googlesource：构建机到 googlesource 的 git TLS 握手不稳定。
- `vendor/redroid` 必须用 **master**，`redroid-12.0.0` 分支没有 `vendor.mk`。
- 本 manifest 没有 remove-project；会比 13 多同步一些项目，但更不容易因项目名差异失败。

## redroid 补丁 + chroot

```bash
/path/to/redroid-patches/apply-patch.sh /path/to/aosp12 android-12.0.0_r34
# chroot 的 /etc/mtab 缺失会导致 vendor.img 的 tune2fs 失败：
ln -sf /proc/mounts /path/to/focal/etc/mtab
bash /path/to/build-aosp12.sh
```

`build-aosp12.sh` 会把 chroot 的 `/src` 从 13 源码重新挂到 `/path/to/aosp12`，
然后 `lunch redroid_arm64-userdebug && m -j32`，产物打到 `/path/to/aosp-images12`。

## Mali（Android 12 专用）

Android 12 用 HIDL mapper/allocator 2.0/4.0，不是 13 的 AIDL allocator V1。

Mali 用户态来自：

```text
iceblacktea/redroid-arm64:12.0.0-250116
  -> /path/to/mali-overlay12/mali
```

版本 `g13p0`，包含：

- `libGLES_mali.so`
- `mapper@4.0-impl-bifrost`
- `allocator@4.0-impl-bifrost`
- `libgralloc_priv*` / `libgpudataproducer`
- `vulkan.rk3588`
- Android 12 无源码 allocator 4.0 service，使用该镜像预编译的 service + rc

应用：

```bash
bash /path/to/mali-overlay12/apply-mali12.sh /path/to/aosp12 /path/to/mali-overlay12/mali
```

注意：

- 不要重复拷贝 `allocator@2.0-impl`、`mapper@2.0-impl-2.1`、`libdrm.so`、
  `hwcomposer.redroid.so`：redroid 12 源码已经构建它们，会报 `overriding commands`。
- 预编译 Mali mapper 需要未版本化的 `libdrm.so`，AOSP 只装 `libdrm.so.2`；
  `mali12.rc` 在 early-init 建 symlink。
- `TARGET_BOARD_PLATFORM := rk3588` 必须放 BoardConfig。

## 蓝牙

redroid 12 设备树自带 `android.hardware.bluetooth@1.1-service.sim`（RootCanal 模拟控制器），
不需要 13 的自定义 `libbt-vendor`。但容器里 `SCHED_FIFO` 不可用，需要：

```bash
bash /path/to/apply-bt12.sh /path/to/aosp12
```

补丁：

- `system/bt/osi/src/alarm.cc`：RT timer 失败后回退默认调度
- `system/bt/stack/btu/btu_task.cc` / `system/bt/btif/src/btif_a2dp_source.cc`：
  `SCHED_FIFO` 失败从 fatal 降为 error
- `system/bt/hci/src/hci_layer.cc`：HCI 线程 RT 失败不再 `goto error` 停模块

实测蓝牙已能 `State: ON`，crash buffer 0。

## 假 WiFi（已打通）

Android 12 框架走 HIDL `android.hardware.wifi.supplicant@1.x`，不是 13 的 AIDL。
方案：

- vendor WiFi HAL 桩：`libwifi_hal_1_0.so`（`stub.xml` 注册）
- wificond / supplicant 共用的 nl80211 shim：`libwificond_nl80211shim.so`
- **真实** `wpa_supplicant`（HIDL 1.4）+ `LD_PRELOAD` shim
- `60-redroid-wifi.rc` 开机自动 `cmd wifi set-wifi-enabled enabled`

应用：

```bash
bash /path/to/mali-overlay12/wifi12/apply-wifi12.sh \
  /path/to/aosp12 /path/to/mali-overlay12/wifi12
```

### 踩坑链（按出现顺序）

1. **BoardConfig 没开 wpa_supplicant**：`device/redroid/redroid_arm64/BoardConfig.mk`
   缺 `WPA_SUPPLICANT_VERSION`，`external/wpa_supplicant_8/Android.mk` 整个不解析，
   镜像里没有 `/vendor/bin/hw/wpa_supplicant`，框架报
   `Failed to startup supplicant`。`apply-wifi12.sh` 现在会补：
   `WPA_SUPPLICANT_VERSION := VER_0_8_X`、
   `BOARD_WPA_SUPPLICANT_DRIVER := NL80211`、
   `WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true`。
2. **配置目录不存在**：HIDL supplicant 不会创建 `/data/vendor/wifi/wpa`，
   复制 `wpa_supplicant.conf` 失败。`60-redroid-wifi.rc` 在 `on post-fs-data`
   里 `mkdir` 该目录及 `sockets`（owner `wifi:wifi`）。
3. **wificond 用 `send()`，supplicant 的 libnl 用 `sendmsg()`**：
   shim 同时包装 `send/sendto/sendmsg`。
4. **等待路径不同**：wificond 用 `poll/read`，libnl 用 `select` +
   `recvmsg(MSG_PEEK|MSG_TRUNC)` 先探长度再真正读。shim 必须同时拦截
   `select/poll/read/recv/recvfrom/recvmsg`，并在 `MSG_PEEK` 时不消费队列。
5. **genl family 回复格式**：
   - `CTRL_ATTR_VERSION` 必须是 u32（写成 u16 会让 libnl 策略校验失败）；
   - mcast groups 要放在**一个** `CTRL_ATTR_MCAST_GROUPS` 容器里，包含
     `config/scan/regulatory/mlme/vendor`；
   - wificond 无 `NLM_F_ACK`，返回 `NEWFAMILY(MULTI)+DONE`；
     libnl 有 `NLM_F_ACK`，返回单条 `NEWFAMILY`，再单独排一个 `ACK`
     （libnl 先 stop 在 NEWFAMILY，再 `nl_wait_for_ack()`）。
6. **GET_PROTOCOL_FEATURES 也要 ACK**：这是非 dump 数据回复，libnl 会继续
   等 ACK；否则 `addInterface` 卡住。
7. **GET_WIPHY 需要 `NL80211_ATTR_SUPPORTED_COMMANDS`**：带上
   `AUTHENTICATE/CONNECT/TRIGGER_SCAN/START_SCHED_SCAN`，否则 supplicant
   认为驱动不支持连接，`Failed to initialize driver interface`。
8. **未识别的 nl80211 命令不能透传内核**：容器 netns 没有 cfg80211，
   透传只会阻塞到超时；shim 对未知命令直接回 ACK（dump 请求回 DONE）。

### 验证

```bash
docker exec redroid-a12 sh -c 'cmd wifi status | head -2'
# Wifi is enabled
docker exec redroid-a12 sh -c 'dumpsys wifi | grep -m1 "Wi-Fi is"'
# Wi-Fi is enabled
docker exec redroid-a12 sh -c 'dumpsys wifi | grep numSupplicantCrashes'
# mWifiLogProto.numSupplicantCrashes=0
```

## UI / Mali 修复

- g13p0 的 `eglSetDamageRegionKHR()` 返回 `EGL_BAD_ACCESS`，hwui 把它当致命错误，
  Launcher/SystemUI 会崩在 `EglManager::damageFrame`。`mali12.mk` 设置：
  `debug.hwui.use_partial_updates=0`、`debug.hwui.use_buffer_age=0`。
- 预编译 Mali allocator 4.0 以**读写**方式打开 `/dev/dma_heap/*`，而 AOSP
  ueventd 默认是 0444 → 所有硬件位图/图形缓冲分配 EACCES(13)，Launcher 崩在
  `DotRenderer`（`Bitmap.getHeight()` on null）。`mali12.rc` 在 `early-init`
  把 `/dev/dma_heap/{system,system-uncached,system-dma32,system-uncached-dma32,cma,cma-uncached}`
  改为 0666。

## 打包/导入

`build-aosp12.sh` 会生成：

```text
/path/to/aosp-images12/system-cur.tgz
/path/to/aosp-images12/vendor-cur.tgz
```

fnOS 上导入时 **不要**用带 `wifisupp-stub` 检查的 13 脚本，改用：

```bash
sed '/wifisupp-stub/d' /tmp/import-a13.sh > /tmp/import-a12.sh
bash /tmp/import-a12.sh redroid/redroid:12.0.0-a-mali-wifi-bt \
  /tmp/system-cur.tgz /tmp/vendor-cur.tgz
```

启动参数与 13 相同：`--device /dev/mali0`、`androidboot.redroid_gpu_mode=mali`、
`androidboot.use_memfd=false`、`androidboot.redroid_fake_wifi=1`、`androidboot.redroid_fake_gps=1`；
宿主机仍需把 dummy `wlan0` 移入容器 netns 并 `up`。

## 已知边界

- 假 WiFi 只到「开关 + 扫描发起」；扫描结果为空列表，不伪造真实 AP/连接。
- 蓝牙是 RootCanal 模拟控制器，可配对/开关，但没有真实射频。
- 最新一次完整验证：boot=1、Mali OK、WiFi enabled、supplicant crashes 0、
  BT `State: ON`、crash buffer 空。
