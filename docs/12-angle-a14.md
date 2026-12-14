# Android 14 ANGLE 适配（2026-12-14）

分支：`angle-matrix`

## 结论

**A14 + ANGLE over Mali-G610 Vulkan 已跑通。**

- 镜像：`redroid/redroid:14.0.0-angle`（sha `faf7f105`）
- 基础：官方 `redroid/redroid:14.0.0-latest`
- SF：`Google Inc. (ARM), ANGLE (ARM, Vulkan 1.3.231 (Mali-G610),
  Mali-G610-18.0.0), OpenGL ES 3.2.0 (ANGLE 2.1.1 git hash: 35552d8fca88)`
- `ro.hardware.egl=angle`、`ro.hardware.vulkan=rk3588`、`ro.board.platform=rk3588`
- `screencap` 非黑（~688KB，Launcher 正常）

## 关键差异

官方 A14 镜像只有通用 Vulkan（SwiftShader/Mesa），没有 Mali：

- 无 `libGLES_mali.so` / `vulkan.rk3588.so`
- `/vendor/lib64/hw/` 只有 `vulkan.pastel` / `lvp` / `panfrost` 等
- 直接 `gpu_mode=mali` 会在 `libEGL` 里崩

A14 自带 ANGLE（`35552d8`）是好的；缺的是 **A14 可用的 Mali 用户态**。

## 做法：A13 Mali（g18p0）注入 A14

从 A13 镜像取 Mali 用户态，注入 A14：

1. 拷贝文件（64 位为主）：
   - `libGLES_mali.so`（g18p0）
   - `vulkan.rk3588.so`
   - `allocator-V1-bifrost` / `allocator-V1-arm`
   - `mapper@4.0-impl-bifrost`
   - `libgralloc_priv` / `libgpudataproducer` / `libgralloctypes` / `libdrm_stack`
   - `android.hardware.graphics.mapper@4.0.so` / `common@1.2.so` / `arm.graphics-V3-ndk.so`
   - `android.hardware.graphics.allocator-V1-ndk.so`（A14 只有 V2）
   - `android.hardware.graphics.common-V3-ndk.so`
   - `libbacktrace.so` / `libunwindstack.so`（A13，A14 的符号不兼容）
   - `allocator-V1-service` + rc
2. VINTF：
   - `manifest_allocator.xml`（AIDL `allocator` V1）
   - `manifest.xml` 的 mapper 增加 `@4.0::IMapper/default`
3. `ro.board.platform=rk3588`
   - 不加会崩在 `mapper@4.0-impl-bifrost` 的 `get_rk_board_platform()`：
     `unexpected 'value' : 0`
4. `mali.rc`：`/dev/dma_heap/*` 全部 `0666`（和 A13 一样）
5. `gpu_config.sh` 的 `gpu_setup_guest`：
   - `setprop ro.hardware.vulkan rk3588`（原来是 `pastel`）
6. 蓝牙：A14 的 BT 栈在容器里会因 `SCHED_FIFO` 失败反复 abort
   （`main_thread_start_up: unable to enable real time scheduling`）。
   镜像里加 `bt-disable.sh` + `bt-disable.rc`，在 `sys.boot_completed=1` 时
   `settings put global bluetooth_on 0` + `svc bluetooth disable` +
   `pm disable-user com.android.bluetooth`。

## 结果

- `sys.boot_completed=1`
- SF：ANGLE / Mali-G610 / Vulkan 1.3 / ES 3.2.0
- Launcher `screencap` ~688KB
- `crash` buffer 里仍有少量 BT abort（发生在 `boot_completed` 之前，随后被
  `bt-disable` 停掉），不影响渲染

## 镜像

- `redroid/redroid:14.0.0-latest`：官方 A14，ANGLE/SwiftShader 可用
- `redroid/redroid:14.0.0-angle`：A14 ANGLE over Mali（已验证）

## 后续

1. 可选：彻底去掉 BT（删 `/system/apex/com.android.btservices.apex` 或 patch
   `btu_task.cc` 的 RT 调度），消除启动阶段的 BT abort。
2. 把上述注入步骤固化成脚本（`apply-angle14.sh`），基于 A13 Mali overlay +
   官方 A14 镜像可重复生成。
