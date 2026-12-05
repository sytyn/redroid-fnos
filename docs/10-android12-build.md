# 自编译 Android 12（Mali + 假 WiFi/蓝牙）进行中

> 分支：`android12-mali-fakewifi-bt`
> 构建机源码：`/path/to/aosp12`
> AOSP tag：`android-12.0.0_r34`
> Redroid：`device/redroid` = `redroid-12.0.0`，`vendor/redroid` = `master`

## 当前状态（2026-12-06）

| 项 | 状态 |
|---|---|
| AOSP 12 编译 | ✅ 成功，产物 `/path/to/aosp-images12/{system,vendor}-cur.tgz` |
| Mali | ✅ `ro.build.version.release=12`、`GLES: ARM, Mali-G610, OpenGL ES 3.2`、`sys.gmali.version=g13p0-01eac0-x-3@0` |
| 蓝牙 | ✅ `State: ON`、`Name: redroid12_arm64`、`Address: 3C:5A:B4:01:02:03`、crash buffer 0 |
| 假 WiFi | ⏳ 自动启用脚本已跑，但 wificond shim 仍需最后验证 |
| 测试机 | ❌ 导入最新镜像时 fnOS `FNOS_HOST` 失联，等待重启 |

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

## 假 WiFi

Android 12 框架走 HIDL `android.hardware.wifi.supplicant@1.x`，不是 13 的 AIDL。
当前方案：

- vendor WiFi HAL 桩：`libwifi_hal_1_0.so`
- wificond nl80211 shim：`libwificond_nl80211shim.so`
- 真实 `wpa_supplicant` + `LD_PRELOAD` shim
- 开机自动执行 `cmd wifi set-wifi-enabled enabled`

应用：

```bash
bash /path/to/mali-overlay12/wifi12/apply-wifi12.sh /path/to/aosp12 /path/to/mali-overlay12/wifi12
```

关键差异：

- Android 12 `wificond` 用 `send()`，13 用 `sendto()`；shim 已补 `send` 包装，
  同时把 A12 `netlink_manager.cpp` 改成带显式 `sockaddr_nl` 的 `sendto()`，
  让 13 版本的 shim 能复用。
- 最后一次改动已编译进镜像，但测试机在导入时失联，WiFi 尚未最终确认。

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

## 后续

1. 重启 fnOS，停掉 `redroid-a12` / `redroid-a13-bt` 等测试容器释放资源；
2. 重新导入最新 A12 tar；
3. 验证 WiFi：`cmd wifi status`、`dumpsys wifi | grep "Wi-Fi is"`；
4. 如果 wificond shim 仍不生效，再检查 wificond 的 netlink 调用路径；
5. 通过后把 A12 镜像纳入控制台镜像目录。
