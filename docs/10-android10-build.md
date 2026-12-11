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

## 脚本

- `apply-mali10.sh`：overlay、A11 runtime、unwind shim、`ld.config`、
  `AHardwareBuffer_getId`、A10 linker RELR 兼容、gatekeeper。
- `build-aosp10.sh`：构建、清理 staging 残留、重打 vendor 镜像。
- `mali10.mk` / `mali10.rc` / `mali10-runtime/`。
- `wifi10/`、`apply-wifi10.sh`、`apply-bt10.sh`。
- `gatekeeper10/`：A10 software gatekeeper HIDL service。
