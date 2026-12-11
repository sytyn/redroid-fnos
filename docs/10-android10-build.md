# 自编译 Android 10（Mali + 假 WiFi/蓝牙）

> 分支：`android10-mali-fakewifi-bt`
> AOSP tag：`android-10.0.0_r47`，源码 `/path/to/aosp10`
> 镜像：`redroid/redroid:10.0.0-a-mali-wifi-bt`

## 当前状态（2026-12-11）

| 项 | 状态 |
|---|---|
| 源码同步 | ✅ 738/738，65 GB |
| redroid 补丁 + 编译 | ✅ 可出 system/vendor tar |
| 启动 | ✅ `sys.boot_completed=1`，`ro.build.version.release=10` |
| Mali | ✅ 64/32 位 GLES 均加载；`GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0...`，`sys.gmali.version=g13p0-01eac0-x-3@0` |
| 假蓝牙 | ✅ `enabled: true`，`state: ON` |
| 假 WiFi | ❌ `Wi-Fi is disabled`（wificond shim 与 A10 init 原生 wificond 抢占 binder；`svc wifi enable` 未生效） |
| crash buffer | ❌ 非 0（gatekeeper A10 基线崩溃循环 + wificond 重启） |

## 关键实现

### A10 系统 + 并行 A11 vendor 运行时

A10 的 `libui` 只有 Gralloc3，而 g13p0 Mali 需要 Gralloc4。没有改系统 `libui`，
而是在 `/vendor` 放 A11 运行时，并把 A11 库重命名为 `*_a11.so`，避免和 A10
vendor 服务同名冲突：

- GLES、mapper@4.0-impl-bifrost、A11 `libc++/libhidlbase/libutils/libbase/
  libcutils/liblog/binder...`（全部 `_a11`）
- `ld.config` 的 sphal namespace 增加 `/system/${LIB}`，GPU 栈可复用 A10
  的 `libnativewindow`/`libui`（含 `AHardwareBuffer_getId` backport）
- `libmali_unwind_shim` 补齐 A10 bionic 没有的
  `_Unwind_*@LIBC_R`、`strtod_l@LIBC_O`、ARM `_Unwind_VRS_*`、
  `__gnu_unwind_frame`

### A10 linker 的 RELR 兼容（关键）

A11 预编译库使用标准 `DT_RELR = 36/35/37`，而 A10 的 `bionic/libc/include/elf.h`
定义的是旧私有值 `0x6fffe000/1/3`。已：

- `elf.h` 改用标准 36/35/37，并保留 `DT_ANDROID_RELR` 旧值；
- `bionic/linker/linker.cpp` 同时处理两套标签。

否则 GLES 的 `.init_array` 不重定位，构造器跳到 `0x811e1c` 崩溃。

## 剩余问题

1. **假 WiFi**：A10 的 `wificond` init 服务会反复重启并覆盖 shim 的 binder
   （`add_service('wificond') ALREADY REGISTERED, OVERRIDE`）。`wifi-autoenable.sh`
   已改用 `svc wifi enable`（A10 没有 `cmd wifi set-wifi-enabled`），但 Wi-Fi
   仍未启用。下一步需要给 A10 的 `wificond.rc` 加 `disabled`，只让
   `wificond-preload.sh` 启动 shim 实例，或改成 HIDL/AIDL wificond 代理。
2. **gatekeeper**：A10 设备树用 `gatekeeper.redroid` + `@1.0-impl`，但 A10
   源码里没有对应的 legacy HAL，服务按 `Unable to open GateKeeper HAL` 循环
   崩溃。A11 用的是 `android.hardware.gatekeeper@1.0-service.software`；A10
   可改成同样的 prebuilt（需确认 `device_redroid-prebuilts` master 里有），
   或移除该服务。
3. 32 位 GLES 已能加载（补了 VRS/gnu_unwind_frame），但 WiFi 问题与 ABI 无关。

## 脚本

- `apply-mali10.sh`：overlay、A11 运行时重命名、unwind shim、`ld.config`、
  `AHardwareBuffer_getId`、A10 linker RELR 兼容。
- `build-aosp10.sh`：构建、清理 vendor 里残留的未改名 A11 运行时和旧
  allocator@4.0 service、重打 vendor 镜像。
- `mali10.mk` / `mali10.rc` / `mali10-runtime/`。
- `wifi10/`、`apply-wifi10.sh`、`apply-bt10.sh`。
