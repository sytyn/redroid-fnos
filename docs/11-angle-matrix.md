# Android 10–13 ANGLE 渲染适配（2026-12-13）

分支：`angle-matrix`

目标：在 RK3588 / fnOS 上给 A10 / A11 / A12 / A13 启用 ANGLE（Vulkan backend →
Mali-G610 ICD），只做渲染适配。A10 额外移除了 WiFi / BT；A11/A12/A13 保留镜像原有组件。

## 结论矩阵

| 版本 | 镜像 | 状态 | 说明 |
|---|---|---|---|
| A10 | `redroid/redroid:10.0.0-angle` | ✅ | 已移除 WiFi/BT；`ro.hardware.egl=angle`，SF ANGLE/Mali Vulkan，`crash=0`，截图正常 |
| A11 | `redroid/redroid:11.0.0-angle` | ✅ | `ro.hardware.egl=angle`，SF ANGLE/Mali Vulkan，截图正常，`crash=0` |
| A12 | `redroid/redroid:12.0.0-angle` | ✅ | `ro.hardware.egl=angle`，SF ANGLE/Mali Vulkan，截图正常，`crash=0` |
| A13 | `redroid/redroid:13.0.0-angle` | ⚠️ | SF 已走 ANGLE，但 app HWUI 崩在 `drawRenderNode called on a context with no surface!`，暂不可用 |

## A12（已验证，最简单）

A12 镜像 `/vendor/lib64/egl/` 已带 ANGLE 2.1.1，且 A12 `libEGL` 已经设置
`EGL_PLATFORM_ANGLE_TYPE_VULKAN_ANGLE`。只需要把 `/vendor/build.prop` 的
`ro.hardware.egl=mali` 改成 `angle`：

```bash
docker exec redroid-a12 sh -c \
  "sed -i 's/^ro.hardware.egl=mali$/ro.hardware.egl=angle/' /vendor/build.prop"
docker commit redroid-a12 redroid/redroid:12.0.0-angle
```

`ro.hardware.vulkan` 保持 `rk3588`。`/vendor/bin/gpu_config.sh` 里的
`setprop ro.hardware.egl ...` 会失败（`ro.` 属性只读），不影响 `build.prop` 的值。
镜像里同时把 `gpu_setup_guest` 的 `ro.hardware.vulkan` 从 `pastel` 改成 `rk3588`，
但这只是兜底；真正生效的是 `build.prop`。

验证结果：

- `getprop ro.hardware.egl` = `angle`
- `dumpsys SurfaceFlinger | grep GLES` =
  `Google Inc. (ARM), ANGLE (ARM, Vulkan 1.1.218 (Mali-G610), Mali-G610-13.0.0), OpenGL ES 3.1.0`
- `logcat -b crash` 为空；`screencap` 非黑（~283KB，Launcher 正常）

## A10（已验证，已移除 WiFi/BT）

- ANGLE：见 `docs/10-handoff.md` 6.1：`apply-angle10.sh` + `apply-mali10.sh`（`EGL_DRIVER=angle`）。
- 移除 WiFi/BT（镜像级）：
  - 删 `/vendor/bin/hw/{android.hardware.wifi@1.0-service,wpa_supplicant,android.hardware.bluetooth@1.0-service.sim}`
  - 删 `/vendor/etc/init/{60-redroid-wifi.rc,wpa_supplicant.rc,android.hardware.wifi@1.0-service.rc,android.hardware.bluetooth@1.0-service.sim.rc}`
  - 删 `/vendor/bin/{wifi-autoenable.sh,wifi-iface-setup.sh,wificond-preload.sh}`
  - 删 `/vendor/lib64/{libwificond_nl80211shim.so,libwifi_hal_1_0.so,libwifi-hal.so,libkeystore-*wifi-hidl.so}`
  - 删 `/system/app/Bluetooth` 和 `BluetoothMidiService`（否则框架会反复拉起 BT 服务并 abort）
- 结果：`crash=0`，Launcher 正常；`ro.boot.redroid_fake_wifi/bt` 为空，BT `enabled: false`。
- 已知：全新 `/data` 首次启动正常；复用同一 `/data` 的第二次启动会黑屏。

## A11（已验证）

现有 A11 镜像没有 ANGLE libs；把 overlay11 的 ANGLE 2.1.1 放进
`/vendor/lib64/egl` 后，`libEGL` 报：

```text
dlsym lookup of ANGLEGetDisplayPlatform in libEGL_angle failed!
initializeAnglePlatform failed!
```

原因：A11 镜像没有 `ld.config`，`android::GraphicsEnv::getAngleNamespace()` 返回空，
`android_dlopen_ext("libGLESv2_angle.so", ...)` 加载失败。

源码级修复（A11 树）：

1. `frameworks/native/opengl/libs/EGL/egl_angle_platform.cpp`：
   `android_dlopen_ext` 失败后回退 `dlopen("libGLESv2_angle.so")`；
2. `frameworks/native/vulkan/libvulkan/driver.cpp`：去掉
   `WaitForPropertyCreation("service.sf.present_timestamp")`（与 A10 相同）；
3. `system/libhidl/Android.bp`：给 `libhidltransport` 增加
   `//hardware/interfaces/gatekeeper/1.0/software` 可见性（A11 树里的 gatekeeper
   software 模块需要）。

构建与替换：

```bash
# 构建机
SKIP_ABI_CHECKS=true m libEGL libvulkan -j48
# 把 out/.../system/lib[64]/{libEGL,libvulkan}.so 替换进 A11 镜像的 /system/lib[64]
# 把 overlay11 的 lib*angle*.so 放到 /vendor/lib[64]/egl 和 /system/lib[64]
# /vendor/build.prop: ro.hardware.egl=angle
```

验证结果：

- `getprop ro.hardware.egl` = `angle`
- `dumpsys SurfaceFlinger | grep GLES` =
  `Google Inc. (ARM), ANGLE (ARM, Vulkan 1.1.218 (Mali-G610), Mali-G610-13.0.0), OpenGL ES 3.1.0`
- `logcat -b crash` 为空；`screencap` 非黑（~319KB，Launcher 正常）

## A13（部分打通）

A13 镜像 `/vendor/lib64/egl/` 已带 A13 ANGLE 2.1.1；把 `ro.hardware.egl` 改为
`angle` 后，SF 报：

```text
ANGLE (ARM, Vulkan 1.3.231 (Mali-G610), Mali-G610-18.0.0), OpenGL ES 3.1.0
      (ANGLE 2.1.1 git hash: b93a9f24aa3f)
```

但 app HWUI 在 `SkiaOpenGLPipeline::getFrame()` 触发：

```text
Abort message: 'drawRenderNode called on a context with no surface!'
```

crash 循环、屏幕黑。已尝试（均未解决）：

- 用 A12 ANGLE 2.1.1 libs（`812533…`）替换 A13 的（`b93a9f…`）：SF 仍 ANGLE，app 仍 `no surface`；
- `debug.hwui.renderer=skiagl` / `opengl`：无变化；
- `debug.hwui.use_buffer_age=0` / `use_partial_updates=0`：无变化。

结论：失败点在 `libhwui` 的 `EglManager::createSurface` →
`eglCreateWindowSurface`。给 A13 `libEGL` 加日志后拿到：

```text
eglCreateWindowSurfaceTmpl failed: ... useAngle=1 err=0x300d
```

`0x300d` = `EGL_BAD_SURFACE`，且 `useAngle=1`（wrapper 没有重复
`native_window_api_connect`）。说明不是 config/窗口句柄错误，而是 ANGLE Vulkan WSI
内部创建 surface/swapchain 失败（`vkCreateAndroidSurfaceKHR` /
`vkCreateSwapchainKHR`），大概率与 A13 AIDL gralloc + `AHardwareBuffer` + Mali g18p0
Vulkan 的兼容性有关。

下一步：

- 打开 `debug.angle.validation=1` 或抓 Vulkan 驱动日志，确认
  `vkCreateSwapchainKHR` 的具体失败原因；
- 检查 A13 AIDL gralloc 分配的 `AHardwareBuffer` 的 format/usage 是否被 ANGLE WSI 支持；
- 可尝试用 A12 的 `vulkan.rk3588.so`（g13p0）替换 A13 的（g18p0），但 A13 gralloc
  可能不兼容；
- 必要时 patch ANGLE 的 `WindowSurfaceVkAndroid` 的 swapchain format/usage。

## Docker 镜像

- `redroid/redroid:10.0.0-angle`：A10 ANGLE，无 WiFi/BT（sha `740b4a51`）
- `redroid/redroid:11.0.0-angle`：已验证（sha `4d109854`）
- `redroid/redroid:12.0.0-angle`：已验证（sha `b0385e43`）
- `redroid/redroid:13.0.0-angle`：SF ANGLE，app 崩，暂不可用（sha `fb754352`）

## 后续步骤

1. A13：按上面的结论，先在 `EglManager::createSurface` 打印 `eglGetError()`，再决定修
   ANGLE/WSI 还是 A13 gralloc。
2. 要把 A10 的 WiFi/BT 移除、A11/A12/A13 的 prop/补丁固化为可重复构建：写进对应的
   `apply-mali1x.sh`，而不是只依赖 `docker commit`。
3. 复用 `/data` 二次启动黑屏的问题仍需单独排查（A10/A12 都有）。
4. 可选：给 A12 的 `gpu_config.sh` 增加一个 `angle` 模式（当前是直接改
   `/vendor/build.prop`）。
