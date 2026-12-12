# 自编译 Android 10（Mali + 假 WiFi/蓝牙）

> 分支：`android10-mali-fakewifi-bt`
> AOSP tag：`android-10.0.0_r47`，源码 `/path/to/aosp10`
> 镜像：`redroid/redroid:10.0.0-a-mali-wifi-bt`

## 当前状态（2026-12-11）

| 项 | 状态 |
|---|---|
| 源码同步 | ✅ 738/738，65 GB |
| redroid 补丁 + 编译 | ✅ 可出 system/vendor tar |
| 启动 | ⚠️ `sys.boot_completed=1`，但 system_server/SurfaceFlinger 会因图形分配失败周期重启 |
| Mali | ✅ 64/32 位 `libGLES_mali` 均加载；`GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0...`，`sys.gmali.version=g13p0-01eac0-x-3@0` |
| 假蓝牙 | ✅ `enabled: true`，`state: ON` |
| Gatekeeper | ✅ A10 software HIDL service，`android.hardware.gatekeeper@1.0::IGatekeeper/default` 已注册，不再循环崩溃 |
| 假 WiFi | ⚠️ `Wi-Fi is enabling`，`numSupplicantCrashes=0`；wificond-preload/supplicant 已运行，但 system_server 重启导致设置服务不可用 |
| crash buffer | ❌ 非 0（app RenderThread GL errors + allocator@2.0-service 崩溃） |

> 2026-12-12：已用仓库默认 `ro.hardware.egl=mali` 重建并导入，测试机恢复到可启动
> A10 基线（boot=1、SF Mali、BT ON、WiFi enabling）。同日的 A10 原生 ANGLE 实验见
> 文末“A10 原生 ANGLE 实验”。

## 关键实现

### A10 系统 + 并行 A11 vendor 运行时

A10 的 `libui` 只有 Gralloc3，而 g13p0 Mali 需要 Gralloc4。没有改系统 `libui`，
而是在 `/vendor` 放 A11 运行时：

- GLES、mapper@4.0-impl-bifrost、allocator@4.0-impl-bifrost
- A11 `libc++/libbase/libhidlbase/libutils/libcutils/libvndksupport/...`
  以 `*_a11` 重命名，避免和 A10 vendor 服务同名冲突
- `ld.config` 的 sphal namespace 增加 `/system/${LIB}`，GPU 栈可复用 A10
  的 `libnativewindow`（含 `AHardwareBuffer_getId` backport）
- `libmali_unwind_shim` 补齐 A10 bionic 没有的
  `_Unwind_*@LIBC_R`、`strtod_l@LIBC_O`、ARM `_Unwind_VRS_*`、
  `__gnu_unwind_frame`

### A10 linker 的 RELR 兼容（关键）

A11 预编译库使用标准 `DT_RELR = 36/35/37`，而 A10 的 `bionic/libc/include/elf.h`
定义的是旧私有值 `0x6fffe000/1/3`。已：

- `elf.h` 改用标准 36/35/37，并保留 `DT_ANDROID_RELR` 旧值；
- `bionic/linker/linker.cpp` 同时处理两套标签。

否则 GLES 的 `.init_array` 不重定位，构造器跳到 `0x811e1c` 崩溃。

### Gatekeeper（已修复）

A10 redroid 设备树声明了 `gatekeeper.redroid` + `@1.0-impl`，但源码里没有
legacy `gatekeeper.default` HAL，`android.hardware.gatekeeper@1.0-service`
在 `HIDL_FETCH_IGatekeeper` 里 `LOG_ALWAYS_FATAL` 循环崩溃。

新实现（`patches/aosp-mali/gatekeeper10/`）：

- 复用 A10 `system/core/gatekeeperd/SoftGateKeeper{Device}.cpp`
- 用 `HidlGatekeeper` 包装成 HIDL 1.0 callback 接口
- `service.cpp` 直接 `registerAsService()`，不经过 legacy passthrough
- `redroid.mk` 用 `android.hardware.gatekeeper@1.0-service.software` 替换旧服务
- 构建脚本清理 staging 里残留的旧 service/rc

验证：`lshal` 有 `android.hardware.gatekeeper@1.0::IGatekeeper/default`，
`gatekeeperd` 正常启动。

### 假 WiFi

- wificond nl80211 shim（LD_PRELOAD）、HIDL wpa_supplicant 1.2
- `wificond-preload.sh` 重启 wificond 并保持 shim 实例
- `wifi-autoenable.sh` 用 A10 的 `svc wifi enable`
- 验证：`numSupplicantCrashes=0`，WiFi 进入 `enabling`；但 system_server
  不稳定，未能稳定到 `enabled`。

## 剩余阻塞：gralloc4 桥接

A10 框架通过 allocator@2.0/mapper@2.0 分配 Gralloc3 buffer，而 g13p0 Mali 的
`eglCreateImageKHR` 需要 gralloc4 metadata。尝试了 `gralloc.bifrost` 桥：

- 保留 A10 gralloc0 HAL，`alloc` 转调 `IMapper@4.0::createDescriptor` +
  `IAllocator@4.0::allocate`，`lock/unlock/register` 转调 bifrost
  `mali_gralloc_*`
- 分别在 A10、A11 两套运行时下构建桥

结果：

- SurfaceFlinger 能初始化 GLES 并报告 Mali-G610；
- app RenderThread 仍报 `GL errors! SkiaOpenGLPipeline.cpp:126`；
- `allocator@2.0-service` 在 `IMapper::getService()` 加载
  `android.hardware.graphics.mapper@4.0-impl-bifrost.so` 时崩溃：
  - A10 linker 在 `link_image` 崩溃；根因是 `patchelf --replace-needed`
    把 `.dynstr` 移到未映射的 `0x80000`（`STRTAB` 超出 PT_LOAD），A10 linker
    读取字符串表时 SIGSEGV；
  - 改用 `/vendor/lib[64]/a11` 原 soname 运行时后，桥在 default namespace
    加载失败（A11 `libhidlbase` 需要 A11 `libcutils` 的
    `atrace_get_enabled_tags`）；加入 default namespace 又会破坏 A10 服务。

下一步建议（未完成）：

1. 不修改 A11 预编译 ELF，改用 **A11 源码为 A10 重新编译
   mapper@4.0-impl-bifrost/allocator@4.0-impl-bifrost**（或只重编 mapper4
   passthrough），让 A10 linker 能正常加载；
2. 或者从 Rockchip/Arm `libgralloc/bifrost` 源码在 A10 直接实现
   `gralloc.bifrost.so`（不经过 HIDL passthrough），避免跨版本 libhidlbase；
3. 验证 `eglCreateImageKHR` 不再崩溃后，app RenderThread/SF 才会稳定，
   WiFi 也才能在稳定的 system_server 下完成 enable。

## A10 原生 ANGLE 实验（2026-12-12）

按 `docs/10-handoff.md` 第 6 节执行，结论：**A10 原生 ANGLE（Vulkan backend → Mali-G610
Vulkan ICD）已跑通**。

- 版本：A11（2020）ANGLE 能编译，但 app 在 `vkCmdBeginRenderPass` 崩在
  `libGLES_mali.so`；改用 **A12（2021-07）** `external/angle`，该版本已修复自定义
  command buffer 问题并支持 native fence。
- `patches/aosp-mali/apply-angle10.sh` 从 `/path/to/aosp12/external/angle` 同步，
  删除 A10 Soong 不支持的 `sdk_version` / `min_sdk_version` / license / package 和
  Java app，去掉 `vendor: true`，用 A10 clang 编译 64/32 位
  `libEGL_angle`、`libGLESv2_angle`、`libGLESv1_CM_angle`，stage 到
  `/path/to/mali-overlay10/mali/lib[64]/egl/`。
- 为消除 `std::bad_cast`：三个库都加 `-Wl,--exclude-libs,libc++_static.a`、
  `libc++abi.a`，并加 `-fvisibility=hidden`，隐藏 ANGLE 目标文件里实例化的 libc++
  符号（EGL/GLES 入口仍是 default visibility）。这样 A10 `libhidlbase` 不会和
  ANGLE 的 libc++ 副本互相解析 `std::locale::id`，也无需强制 NEEDED `libvulkan`。
- `apply-mali10.sh` 的 `EGL_DRIVER=angle` 开关补了四个 A10 平台兼容点：
  1. `libvulkan` 去掉等待 `service.sf.present_timestamp` 的阻塞（否则 ANGLE Vulkan
     RenderEngine 初始化死锁）；
  2. `libEGL` 在 system-driver `angle` 路径设置 `angleBackend=Vulkan`，避免 wrapper
     和 ANGLE WSI 重复 `native_window_api_connect()`；
  3. VINTF 增加 `mapper@4.0` passthrough 声明（Mali 驱动
     `IMapper::getService("default", false)` 需要）；
  4. `SyncFeatures` / `GLExtensions` 在 ANGLE 无 native fence 支持时回退
     `Fence::waitForever`，避免 SF 每帧 fence wait 失败。
- 结果：`sys.boot_completed=1`，SF running 且
  `GLES: Google Inc. (ARM), ANGLE (ARM, Vulkan 1.1.218 (Mali-G610), Mali-G610-13.0.0), OpenGL ES 3.1.0`；`crash` buffer 为空、无新 tombstone、无 `std::bad_cast`；
  Launcher 正常绘制，`screencap` 非黑（~48KB），`gfxinfo` 有帧统计；假蓝牙 ON，
  假 WiFi 与基线一致（`enabling`，`numSupplicantCrashes=0`）。
- 测试注意：全新 `/data` 首次启动正常；复用同一 `/data` 的第二次启动会黑屏
  （Launcher/Settings 的 `screencap` 全黑，但 SF 仍用 ANGLE、`crash=0`）。目前
  确认与持久化数据/合成状态有关，不是 ANGLE 构建问题；测试时请用全新 data 目录，
  或删除 `/data` 后重启。根因仍在排查。
- 测试机当前运行 `ro.hardware.egl=angle` 的 A12 ANGLE 镜像；mali 基线 tar 保留在
  `user@FNOS_HOST:/tmp/system10.tgz`、`/tmp/vendor10.tgz`，可导入回退。

## 脚本

- `apply-mali10.sh`：overlay、A11 runtime、unwind shim、`ld.config`、
  `AHardwareBuffer_getId`、A10 linker RELR 兼容、gatekeeper。
- `build-aosp10.sh`：构建、清理 staging 残留、重打 vendor 镜像。
- `mali10.mk` / `mali10.rc` / `mali10-runtime/`。
- `wifi10/`、`apply-wifi10.sh`、`apply-bt10.sh`。
- `gatekeeper10/`：A10 software gatekeeper HIDL service。
