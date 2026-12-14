# Android 14 ANGLE 适配（进行中，2026-12-14）

分支：`angle-matrix`

## 现状

- 官方 A14 基础镜像已拉取：`redroid/redroid:14.0.0-latest`
- `androidboot.redroid_gpu_mode=guest` 可启动：
  - `ro.hardware.egl=angle`，`ro.hardware.vulkan=pastel`
  - SF：`ANGLE (Google, Vulkan 1.3.0 (SwiftShader)), OpenGL ES 3.1.0
    (ANGLE 2.1.1 git hash: 35552d8fca88)`
  - 即 **A14 + ANGLE 已经可用，但底层是 SwiftShader 软件渲染**
- 官方 A14 镜像 `/vendor/lib64/egl/` 已带 A14 ANGLE（`35552d8`），但 **没有 Mali**：
  - 无 `libGLES_mali.so` / `vulkan.rk3588.so`
  - `/vendor/lib64/hw/` 只有 `vulkan.pastel` / `lvp` / `panfrost` 等通用驱动

## 目标

A14 + ANGLE over Mali-G610 Vulkan，和 A10–A13 一样。

## 已尝试：把 A13 Mali overlay 注入 A14

从 A13 镜像拷贝了：

- `libGLES_mali.so`（g18p0）
- `vulkan.rk3588.so`
- `allocator-V1-bifrost` / `mapper@4.0-impl-bifrost`
- `libgralloc_priv` / `libgpudataproducer` / `libgralloctypes` / `libdrm_stack`
- AIDL allocator VINTF fragment + mapper 4.0
- `mali.rc`（dma_heap 0666）
- `gpu_config.sh` guest 模式 `vulkan=rk3588`

遇到的问题：

1. A13 `libGLES_mali` 依赖 `android.hardware.graphics.allocator-V1-ndk.so`，
   A14 只有 **V2**（`allocator-V2-ndk.so`）；已补 A13 V1 NDK 库。
2. A13 `libbacktrace` 依赖 A13 `libunwindstack` 的 `Regs::RemoteGet`，A14
   `libunwindstack` 符号不同；已补 A13 `libunwindstack`。
3. A13 `allocator-V1-service` 依赖 `allocator-V1-arm.so`；已补到 `/vendor/lib64`。
4. 仍有 allocator V1 vs V2、A13/A14 ABI 的兼容问题，SF 未起来。

结论：**A13 的 Mali 用户态不能直接搬到 A14**（allocator V1→V2、
libbacktrace/libunwindstack ABI 变化），需要 **A14 版本的 Mali 用户态**。

## 下一步

1. 拉取 `iceblacktea/redroid-arm64:14.0.0`（A12/A13 Mali 栈的来源），用它的
   A14 Mali overlay 作为基础；然后：
   - `ro.hardware.egl=angle`，`ro.hardware.vulkan=rk3588`
   - `mali.rc` 的 dma_heap 0666
2. 如果拉不到，需要 A14 源码（`/path/to/aosp14`）+ A14 工具链，按 A13 的
   `mali.mk` / `folding-patch.py` 重新编 Mali overlay。
3. 官方 A14 + SwiftShader（ANGLE guest）可作为软件渲染的临时镜像。

## 镜像

- `redroid/redroid:14.0.0-latest`：官方 A14，ANGLE/SwiftShader 可用
- `redroid/redroid:14.0.0-angle`：当前实验（A13 Mali 注入），未通过，
  待替换为 A14 Mali 用户态
