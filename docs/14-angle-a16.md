# Android 16 ANGLE 适配（2026-12-14）

分支：`angle-matrix`

## 结论

**A16 + ANGLE over Mali-G610 Vulkan 已跑通。**

- 镜像：`redroid/redroid:16.0.0-angle`（sha `4262889e`）
- 基础：官方 `redroid/redroid:16.0.0-latest`
- SF：`Google Inc. (ARM), ANGLE (ARM, Vulkan 1.3.231 (Mali-G610),
  Mali-G610-18.0.0), OpenGL ES 3.2.0 (ANGLE 2.1 git hash: 1166eec4...)`
- `ro.hardware.egl=angle`、`ro.hardware.vulkan=rk3588`、`ro.board.platform=rk3588`
- `screencap` 非黑（~686KB，Launcher 正常）

## 做法

与 A15 相同：官方 A16 + A15/A13 Mali 用户态注入。

1. 从 A15 镜像拷 Mali 用户态（含 `liblzma`）：
   - `libGLES_mali.so` / `vulkan.rk3588.so`
   - `allocator-V1-bifrost` / `allocator-V1-arm` / `mapper@4.0-impl-bifrost`
   - `libgralloc_priv` / `libgpudataproducer` / `libgralloctypes` / `libdrm_stack`
   - `allocator-V1-ndk` / `common-V3-ndk` / A13 `libbacktrace` / `libunwindstack` /
     `liblzma`
   - `allocator-V1-service` + rc
2. VINTF：AIDL allocator V1 + mapper `@4.0::IMapper/default`
3. `ro.board.platform=rk3588`
4. `mali.rc` dma_heap 0666
5. `gpu_config.sh` guest `vulkan=rk3588`
6. `bt-disable`

## 结果

- `sys.boot_completed=1`，`surfaceflinger` running
- SF：ANGLE / Mali-G610 / Vulkan 1.3 / ES 3.2.0
- Launcher `screencap` ~686KB
- `crash=63`：主要是 BT（`unable to enable real time scheduling`，发生在
  `bt-disable` 之前）以及 A16 的 `com.android.inputmethod.latin` /
  `com.android.devicelockcontroller` 在容器里崩，**与渲染无关**；Launcher 正常
- 首次启动较慢：早期 `cmd: Can't find service: activity`，等 system_server
  起来后正常

## 镜像

- `redroid/redroid:16.0.0-latest`：官方 A16，ANGLE/SwiftShader 可用
- `redroid/redroid:16.0.0-angle`：A16 ANGLE over Mali（已验证）

## 后续

1. 把 A14/A15/A16 的注入步骤固化成脚本（A13 Mali overlay + liblzma +
   VINTF + board/platform + BT disable），基于官方镜像可重复生成。
2. 可选：处理 A16 的 inputmethod / devicelock 容器崩溃（非渲染）。
