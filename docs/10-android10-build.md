# 自编译 Android 10（Mali + 假 WiFi/蓝牙）

> 分支：`android10-mali-fakewifi-bt`
> AOSP tag：`android-10.0.0_r47`，源码 `/path/to/aosp10`
> 目标镜像：`redroid/redroid:10.0.0-a-mali-wifi-bt`

## 当前状态（2026-12-11）

| 项 | 状态 |
|---|---|
| 源码同步 | ✅ 738/738，65 GB |
| redroid 补丁 | ✅ `android-10.0.0_r47` |
| 编译 | ✅ system/vendor tar 可出（`/path/to/aosp-images10`） |
| 假 WiFi / 假蓝牙 | ⏳ 未验证（Mali 卡住 SurfaceFlinger） |
| Mali | ❌ 卡在 A11 用户态的 ELF/链接器兼容 |

## 已实现的架构：A10 系统 + 并行 A11 vendor 运行时

Android 10 的 `libui` 只有 Gralloc3，而 g13p0 Mali 需要 Gralloc4。
当前方案不把 Gralloc4 塞进系统 `libui`，而是在 vendor 放一套 A11 运行时：

- `libGLES_mali.so`、`mapper@4.0-impl-bifrost`
- A11 的 `libc++/libhidlbase/libutils/libbase/libcutils/liblog/binder...`
  全部重命名为 `*_a11.so`，避免和 A10 vendor 服务的同名库冲突
- `ld.config` 的 sphal namespace 增加 `/system/${LIB}`，让 GPU 栈使用 A10 的
  `libnativewindow`/`libui`（含 `AHardwareBuffer_getId` backport）
- `libmali_unwind_shim` 补齐 A10 bionic 没有的
  `_Unwind_*@LIBC_R`、`strtod_l@LIBC_O`

## 当前阻塞：A11 ELF 的 RELR 重定位

A11 的 `libGLES_mali.so` / `libc++_a11.so` 用 **RELR** 压缩重定位：

```text
0x24 (RELR) 0x18a50
0x23 (RELRSZ) 22936
0x25 (RELRENT) 8
```

A10 的 linker 对这些库报：

```text
unused DT entry: unknown (type 0x24/0x23/0x25)
```

随后在 `call_constructors()` 跳到未重定位的 `.init_array` 地址
（`pc = 0x811e1c`，SIGSEGV），SurfaceFlinger/zygote 崩溃。

这不是补一两个库能解决的：要么

1. 写一个 ELF RELR → RELA 转换器，把所有 A11 预编译库改写成 A10 linker
   能应用的重定位（需要追加/重写 PT_LOAD，风险高）；或
2. 给 A10 的 linker 正确 backport/打开 RELR 处理（A10 源码里已有
   `relocate_relr()`，但运行中的 linker 显然没有应用）；或
3. 拿到 RK3588 的 Android 10 原生 Mali 用户态；或
4. 先走 SwiftShader/guest 出 A10，Mali 以后再做。

## 已保留的脚本

- `apply-mali10.sh`：overlay、`AHardwareBuffer_getId`、ld.config、A11 运行时
  重命名（`*_a11`）、4.0 系统代码清理。
- `build-aosp10.sh`：构建、清理 vendor 里残留的未改名 A11 运行时、重打
  vendor 镜像。
- `mali10.mk` / `mali10.rc` / `mali10-runtime/`（unwind shim）。
- `wifi10/`、`apply-wifi10.sh`、`apply-bt10.sh`（已应用到源码树）。

## 验证记录

- `ro.hardware.egl=mali`、`sys.gmali.version` 为空；
- SurfaceFlinger 起不来，`call_constructors` 在 GLES 加载时 SIGSEGV；
- 未进入 boot_completed，因此 WiFi/蓝牙尚未验证。
