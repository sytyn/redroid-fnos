# Android 15 ANGLE 适配（2026-12-14）

分支：`angle-matrix`

## 结论

**A15 + ANGLE over Mali-G610 Vulkan 已跑通。**

- 镜像：`redroid/redroid:15.0.0-angle`（sha `80a2a3e0`）
- 基础：官方 `redroid/redroid:15.0.0-latest`
- SF：`Google Inc. (ARM), ANGLE (ARM, Vulkan 1.3.231 (Mali-G610),
  Mali-G610-18.0.0), OpenGL ES 3.2.0 (ANGLE 2.1 git hash: c174aa70...)`
- `ro.hardware.egl=angle`、`ro.hardware.vulkan=rk3588`、`ro.board.platform=rk3588`
- `screencap` 非黑（~688KB，Launcher 正常）
- `crash=2`（基本无 crash）

## 做法

官方 A15 自带 ANGLE 在 `/system/lib64`（ANGLE 2.1 `c174aa70`），但同样没有
Mali 用户态。沿用 A14 的注入方式：

1. 从 A14 镜像拷 Mali 用户态（A13 g18p0）：
   - `libGLES_mali.so` / `vulkan.rk3588.so`
   - `allocator-V1-bifrost` / `allocator-V1-arm` / `mapper@4.0-impl-bifrost`
   - `libgralloc_priv` / `libgpudataproducer` / `libgralloctypes` / `libdrm_stack`
   - `allocator-V1-ndk` / `common-V3-ndk` / A13 `libbacktrace` / `libunwindstack`
   - `allocator-V1-service` + rc
2. VINTF：AIDL allocator V1 fragment + mapper `@4.0::IMapper/default`
3. `ro.board.platform=rk3588`
4. `mali.rc` dma_heap 0666
5. `gpu_config.sh` guest `vulkan=rk3588`
6. **A15 额外**：把 A15 的 `/system/lib64/liblzma.so` 拷到 `/vendor/lib64/`
   - A13 `libunwindstack` 依赖 `liblzma`，A15 的 sphal 命名空间没有包含
     `/system/lib64`，不加会报 `library "liblzma.so" not found`，
     `vulkan.rk3588.so` 加载失败 → ANGLE Vulkan 初始化失败
7. 蓝牙：沿用 `bt-disable` 服务（`settings bluetooth_on=0` +
   `pm disable-user com.android.bluetooth`）

## 结果

- `sys.boot_completed=1`
- SF：ANGLE / Mali-G610 / Vulkan 1.3 / ES 3.2.0
- Launcher `screencap` ~688KB
- `crash=2`（基本无 crash）

## 镜像

- `redroid/redroid:15.0.0-latest`：官方 A15，ANGLE/SwiftShader 可用
- `redroid/redroid:15.0.0-angle`：A15 ANGLE over Mali（已验证）

## 后续

1. 把 A14/A15 的注入步骤固化成脚本（A13 Mali overlay + liblzma + VINTF +
   board/platform + BT disable），基于官方镜像可重复生成。
2. 可选：彻底去掉 BT（删 `com.android.btservices.apex` 或 patch `btu_task.cc`
   的 RT 调度）。
