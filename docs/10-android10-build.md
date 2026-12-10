# 自编译 Android 10（Mali + 假 WiFi/蓝牙）

> 分支：`android10-mali-fakewifi-bt`
> 构建机源码：`/path/to/aosp10`
> AOSP tag：`android-10.0.0_r47`
> Redroid：`device/redroid` = `redroid-10.0.0`，`vendor/redroid` = `master`
> 目标镜像：`redroid/redroid:10.0.0-a-mali-wifi-bt`（暂定）

## 当前状态（2026-12-10）

| 项 | 状态 |
|---|---|
| 分支/清单 | ✅ `local_manifests10.xml` |
| AOSP 10 同步 | ⏳ `/data/sync10.log` |
| Mali | ⏳ 需要把 gralloc4 backport 到 Android 10（见下） |
| 假 WiFi | ⏳ 按 Android 10 的 supplicant HIDL 版本适配 |
| 假蓝牙 | ⏳ 按 Android 10 的 bluetooth@1.0 sim 适配 |

## 与 Android 11 的关键差异：图形栈

- Android 11 的 `libui` 已带 `Gralloc4Mapper`/`Gralloc4Allocator`，所以
  Android 12 的 g13p0（mapper 4.0）栈可以直接用。
- Android 10 的 `libui` 最高只到 `Gralloc3Mapper`/`Gralloc3Allocator`
  （mapper/allocator 3.0），`GraphicBufferMapper` 先试 3.0 再退回 2.1。
  g13p0 的 `libGLES_mali.so` 明确依赖 `android.hardware.graphics.mapper@4.0.so`，
  因此不能直接复用。

### 方案：最小化 backport Gralloc4

不整体搬 Android 11 的 `libui`，只把 4.0 的“薄层”加进 Android 10：

1. 从 A11 源码拷 `hardware/interfaces/graphics/{mapper,allocator}/4.0`
   到 A10 源码树，用 A10 的 hidl-gen 生成 4.0 接口库；
2. 基于 A11 的 `Gralloc4.cpp` 写 A10 版 `Gralloc4.cpp/.h`，只实现 A10
   `GrallocMapper`/`GrallocAllocator` 基类需要的 10 个方法（createDescriptor、
   import/free、validate、getTransportSize、lock/unlock、isSupported、allocate），
   以及 4.0 的 `BufferDescriptorInfo`（多 name/reservedSize）适配；
3. `GraphicBufferMapper` 先试 Gralloc4，再 3.0/2.1；`GraphicBufferAllocator`
   同理；
4. 4.0 的 `IAllocator` 服务用 A12/A11 的预编译
   `android.hardware.graphics.allocator@4.0-service`，或从 A11 源码编；
5. 预编译 4.0 mapper impl、libGLES_mali、libgralloctypes、libdmabufheap
   从 `/path/to/mali-overlay11` 复用；
6. `AHardwareBuffer_getId` 仍需 backport 到 A10 的 `libnativewindow`
   （A10 的 `GraphicBuffer` 已有 `mId`/`getId()`）；
7. 不改 VINTF：libui 的 `IMapper@4.0::getService` 是 passthrough，
   allocator 4.0 是 hwbinder 服务，运行时不依赖 manifest 声明。

> 备选方案是写 mapper/allocator 3.0 → 4.0 的 HIDL 包装库，保留 A10 原生
> Gralloc3 路径；实现量类似，但要多一个 3.0 allocator service 和 `lockYCbCr`
> 适配。优先走“A10 libui 里加 Gralloc4”。

## 假 WiFi

Android 10 的 supplicant 是 HIDL **1.2**（11 是 1.3，12 是 1.4）。
复用 11 的方案：

- `libwifi_hal_1_0.so` 桩；
- wificond 的 nl80211 shim（send/sendmsg/select/recvmsg）；
- 真 `wpa_supplicant` + `LD_PRELOAD`，rc 路径按 A10 的
  `external/wpa_supplicant_8/wpa_supplicant/hidl/1.2/...`；
- 给 A10 的 `libwifi-hal` fallback 加 `dlopen`（同 11）；
- BoardConfig 补 `WPA_SUPPLICANT_VERSION` 等。

## 假蓝牙

A10 设备树自带 `android.hardware.bluetooth@1.0-service.sim`（HIDL 1.0）。
容器内 RT 调度补丁需要按 A10 的 `system/bt` 代码重新核对
（`alarm.cc`、`btu_init.cc`、`btu_task.cc`、`btif_a2dp_source.cc`、
`hci_layer.cc`）。

## 构建

```bash
mkdir -p /path/to/aosp10 && cd /path/to/aosp10
export REPO_URL=file:///path/to/redroid-mirror/git-repo
repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest \
  -b android-10.0.0_r47 --depth=1 --repo-rev=stable
cp <repo>/patches/aosp-mali/local_manifests10.xml .repo/local_manifests/redroid.xml
repo sync -c -j4 --retry-fetches=10 --no-tags --no-clone-bundle
/path/to/redroid-patches/apply-patch.sh /path/to/aosp10 android-10.0.0_r47
```

chroot `/path/to/focal` 目前只有 OpenJDK 11。AOSP 10 官方要求 JDK 8/9，
如果编译报 javac 兼容错误，在 chroot 里装 `openjdk-8-jdk` 并让
`build-aosp10.sh` 设置 `JAVA_HOME`。

## 待办

1. 同步完成后先确认 A10 的 `Gralloc3`/`Gralloc2`、supplicant HIDL 版本、
   BT 1.0 服务路径。
2. 实现并编译通过 Gralloc4 backport。
3. 复用 `/path/to/mali-overlay11` 生成 `/path/to/mali-overlay10`。
4. 出镜像后验证 boot/Mali/WiFi/BT/crash。
