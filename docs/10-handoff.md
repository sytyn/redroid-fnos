# Android 10 (redroid / RK3588) 交接方案

> 目的：把当前 A10 + Mali-G610 的工作状态、已尝试路线、失败原因和下一步完整交给新 agent。
> 日期：2026-12-12
> 仓库：`REPO_DIR`
> 分支：`android10-mali-fakewifi-bt`
> 最新提交：`962fdef test(android10): add ANGLE over Mali Vulkan experiment (default reverted to mali)`

---

## 1. 目标

在 RK3588（fnOS）上用 redroid 跑 **Android 10**，要求：

- Mali-G610 **硬件加速**（不是 SwiftShader/CPU）
- 假 WiFi、假蓝牙
- 尽量复用现有 Fnos/RK3588 redroid 项目结构

Android 11 镜像已经完成并验证；Android 10 仍在攻坚。

---

## 2. 环境

### 构建机

- `user@BUILD_HOST`
- A10 源码：`/path/to/aosp10`（AOSP `android-10.0.0_r47` + redroid patches）
- A11 源码：`/path/to/aosp11`（用于提取/编译 A11 运行时、ANGLE 实验）
- A12 源码：`/path/to/aosp12`
- chroot：`/path/to/focal`（Ubuntu 20.04 + JDK 11）
- 构建脚本：
  - `/path/to/apply-mali10.sh`
  - `/path/to/build-aosp10.sh`
- overlay：
  - `/path/to/mali-overlay10/mali`
  - `/path/to/gralloc10`
  - `/path/to/mapper4-shim`
  - `/path/to/mapper4-redroid`（A11 编译的旧 shim，已不用）
  - `/path/to/gatekeeper10`（apply 时复制到 `/path/to/mali-overlay10/gatekeeper10`）
- 产物：`/path/to/aosp-images10/{system,vendor}-cur.tgz`

### 测试机（RK3588）

- `user@FNOS_HOST`
- fnOS，内核 `6.18.18.c1276-trim`
- GPU：Mali-G610，`/dev/mali0`（Rockchip Mali CSF 专有驱动）
- 导入脚本：`/tmp/import-a12.sh`
- 测试容器：`redroid-a10`，端口 `5582`
- 验证脚本：`/tmp/a10-verify.sh`

### 重要 host 事实

- 设备树：
  - `gpu@fb000000` status = `okay`（Mali CSF）
  - `gpu-panthor@fb000000` status = `disabled`
- `/dev/mali0` 存在
- `/sys/class/drm/renderD128` 指向 **RKNPU**，不是 GPU
- 内核没有 `panthor/panfrost` 模块或符号，只有 `mali.ko`
- host 有 Mali Linux 用户态：
  - `/usr/lib/aarch64-linux-gnu/libmali-valhall-g610-g24p0-x11-wayland-gbm.so`
  - `libmali-hook`、`mali.pc`
- host 有 Mesa 25、`libgbm`、`qemu-system-aarch64`、`libvirglrenderer1`

结论：**当前 host 不能直接用 Panfrost/Panthor**；要用必须换/改内核（启用 `gpu-panthor`、带 panthor DRM），并处理与 Mali CSF 的冲突。

---

## 3. 当前 A10 镜像架构

A10 框架保持 Gralloc3/redroid gralloc，vendor 放 A11 GPU 运行时：

- A11 runtime 重命名为 `*_a11.so`（`libc++_a11`、`libbase_a11`、`libhidlbase_a11`、`libutils_a11`、`libcutils_a11`、`libvndksupport_a11` 等）
- `libGLES_mali.so`（A11 g13p0）放在 `/vendor/lib64/egl`
- `libmali_unwind_shim.so` 提供 A10 没有的：
  - `_Unwind_*@LIBC_R`
  - `_Unwind_VRS_Get/Set`
  - `__gnu_unwind_frame`
  - `strtod_l@LIBC_O`
- A10 linker 已打补丁同时识别：
  - A10 旧 `DT_RELR 0x6fffe000/1/3`
  - 标准 `DT_RELR 36/35/37`
- `vendor/redroid/gralloc` 改为：
  - `/dev/dma_heap/system` 分配 dma-buf
  - `private_handle_t` 改成 Arm/Rockchip bifrost 布局
  - 保存 width/height/req_format/usage/stride/plane_info
  - 分配并初始化 2424 字节 bifrost shared metadata（`share_attr_fd`）
- 新增 A10 树内编译的 `mapper4-shim`：
  - `android.hardware.graphics.mapper@4.0-impl(-bifrost).so`
  - 为 Mali 返回 FOURCC、PLANE_LAYOUTS、PLANE_FDS 等 metadata
- Gatekeeper 已改为 A10 software HIDL service（`gatekeeper10/`）
- WiFi 使用 wificond nl80211 shim + HIDL wpa_supplicant 1.2 + `svc wifi enable`
- 蓝牙使用 A10 fake BT patches

当前默认 `ro.hardware.egl` 已回退为 `mali`；ANGLE 实验库仍会打进 vendor，但不启用。

---

## 4. 已验证状态（最近一次可启动配置）

| 项 | 结果 |
|---|---|
| `sys.boot_completed` | ✅ `1` |
| SurfaceFlinger | ✅ running，`GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g13p0...` |
| zygote / system_server | ✅ running |
| Gatekeeper | ✅ `android.hardware.gatekeeper@1.0::IGatekeeper/default` 注册 |
| 假 WiFi | ✅ `Wi-Fi is enabling`，`numSupplicantCrashes=0`，wificond/wpa_supplicant 运行 |
| 假蓝牙 | ✅ `enabled: true`，`state: ON` |
| app 渲染 | ❌ RenderThread 在 `eglCreateImageKHR` 崩溃 |

崩溃固定位置：

```text
libGLES_mali.so  +0x8110bc
libGLES_mali.so  +0x813c9c
libGLES_mali.so  eglCreateImageKHR+700
libEGL.so        eglCreateImageTmpl
```

tombstone 关键寄存器里能看到 `android.hardware...` 字符串，说明驱动在 EGLImage 内部解析 buffer/metadata；补 handle/metadata 字段都没有改变崩溃点。

**结论：A10 libEGL/AHardwareBuffer 与 A11 g13p0 的 EGLImage 对象模型不兼容，不是 gralloc 层能修的。**

---

## 5. 已尝试路线与结果

| 路线 | 结果 |
|---|---|
| A11 runtime backport + `_a11` 重命名 | ✅ GLES 能加载，SF 能初始化 |
| A11 `mapper@4.0-impl-bifrost` + gralloc4 桥 | ❌ `allocator@2.0` 加载 mapper impl 时 A10 linker 崩溃（patchelf 把 `.dynstr` 移出 PT_LOAD） |
| A10 树内 native mapper4 shim | ✅ 能加载，metadata 补齐，但 `eglCreateImageKHR` 仍崩 |
| `gralloc.bifrost` A10 桥 + `/vendor/lib64/a11` | ❌ default namespace 加载 A11 `libbase/libhidlbase` 与 A10 服务冲突 |
| A11 预编译 ANGLE + unversioned unwind shim | ⚠️ ANGLE 能加载，但崩在 `libhidlbase` 全局构造的 `std::locale::use_facet`（A12 ANGLE + A10 libc++/libhidlbase ABI 不兼容） |
| Panfrost/Panthor | ❌ host 内核未启用 panthor，`gpu-panthor` 节点 disabled，renderD128 是 RKNPU |
| VT/GPU 直通 | ❌ Mali 是 platform device，VFIO 不现实；guest 仍需 A10 用户态 |
| Windows 模拟器 | 可行但跑的是 x86_64 AOSP 镜像，不是 redroid A10 ARM64 |

---

## 6. 推荐下一步：A10 原生 ANGLE

这是目前最接近“用 Mali 硬件加速 A10”的路径，也类似 MuMu 的“ANGLE/GPU 渲染层”。

### 目标架构

```text
Android 10 framework / apps
        ↓ GLES
libEGL_angle / libGLESv2_angle（A10 工具链编译，Vulkan backend）
        ↓ Vulkan
libvulkan.so（A10）
        ↓
/vendor/lib64/hw/vulkan.rk3588.so（Mali Vulkan stub）
        ↓
A11 libGLES_mali.so（g13p0，含 Vulkan）
```

关键点：**ANGLE 必须用 A10 工具链编译**。用 A12 ANGLE 会出现 libc++/libhidlbase locale ABI 崩溃。

### 具体步骤

1. 把 A11 的 `external/angle` 复制到 A10：
   ```bash
   cp -a /path/to/aosp11/external/angle /path/to/aosp10/external/angle
   ```
   注意 ANGLE 的依赖（`third_party/vulkan-deps`、`glslang`、`spirv-tools` 等），A11 树里有什么就一起复制。
2. 在 A10 树里编译 ANGLE：
   - 目标模块：`libEGL_angle`、`libGLESv2_angle`（以及 32 位）
   - 打开 Vulkan backend（Android.bp 里通常 `angle_enable_vulkan: true`）
   - 可能需要在 A10 的 `external/angle` Android.bp 中调整 A10 不存在的依赖/宏
3. 产物放到 `/vendor/lib64/egl/`、`/vendor/lib/egl/`。
4. 设置：
   ```properties
   ro.hardware.egl=angle
   ro.hardware.vulkan=rk3588
   ```
5. 确保 `/vendor/lib64/hw/vulkan.rk3588.so` 和 `libGLES_mali.so` 存在（当前已有）。
6. 启动验证：
   ```bash
   dumpsys SurfaceFlinger | grep GLES
   # 期望看到 ANGLE / Vulkan / Mali，而不是 Mali GLES
   logcat -b crash -d | wc -l
   ```
7. 如果 ANGLE 的 Vulkan backend 报找不到 ICD，检查：
   - `libvulkan.so` 是否能加载 `vulkan.rk3588.so`
   - `vulkan.rk3588.so` stub 是否能 dlopen `vulkan.mali.so` / `libGLES_mali.so`
   - 可能需要把 A11 runtime 的 `_a11` 依赖加到 stub/ANGLE 的搜索路径

### 风险

- ANGLE A10 编译可能需要补 A10 缺失的 ANGLE 依赖；
- Mali Vulkan 仍是 A11 g13p0，Vulkan API 稳定，但可能同样依赖 gralloc4/AHardwareBuffer；
- 如果 ANGLE→Mali Vulkan 仍在 `eglCreateImageKHR` 崩，说明问题在 Vulkan WSI/AHardwareBuffer，不在 GLES EGL；此时基本可判定 A10 必须换内核（Panthor）或回 A11。

---

## 6.1 A10 原生 ANGLE 实验记录（2026-12-12）

本节记录按第 6 节实际执行后的结果。结论：**A10 原生 ANGLE（Vulkan backend → Mali-G610
Vulkan ICD）已跑通**。SF 与 app 都能通过 ANGLE 渲染，`ro.hardware.egl=angle` 可启动、
可截图、无 crash。关键是用 **A12（2021-07）的 `external/angle`**，并把 ANGLE 静态
libc++ 的符号彻底隐藏，避免与 A10 `libhidlbase` 的 libc++ 互操作触发 `std::bad_cast`。

### 路线选择

- A11（2020）ANGLE 能编译，但 app 在 `vkCmdBeginRenderPass` 路径崩在
  `/vendor/lib64/egl/libGLES_mali.so`（Mali Vulkan ICD 的 secondary command buffer）。
- A12（2021-07）ANGLE 已修复该问题，并支持 native fence，是当前可用版本。
- 源码：`/path/to/aosp12/external/angle`（`apply-angle10.sh` 默认）。

### 已完成

1. `patches/aosp-mali/apply-angle10.sh`：
   - 从 `/path/to/aosp12/external/angle` 同步 ANGLE 到 A10 `external/angle`；
   - 去掉 A10 Soong 不支持的 `sdk_version` / `min_sdk_version` /
     `default_applicable_licenses` / `license` / `package`；
   - 删除 Java Settings app（依赖 A11 才有的 `java_api_finder`）；
   - 去掉 `vendor: true`（A10 vendor variant 拿不到静态依赖），由 `mali10.mk`
     把产物复制进 `/vendor/lib[64]/egl/`；
   - 给三个库加 `-Wl,--exclude-libs,libc++_static.a` 和 `libc++abi.a`；
   - 给三个库加 `-fvisibility=hidden`，隐藏 ANGLE 自己目标文件里实例化的 libc++
     符号（EGL/GLES 入口带 `visibility("default")`，仍正常导出）；
   - stage 时优先取 `system/lib[64]/egl/`；A10 树的 `out/` 里可能残留 A11 的
     `system/lib[64]/libGLESv2_angle.so`，取错会重新引入 `vkCmdBeginRenderPass` 崩溃；
   - 用 A10 clang 编译 64/32 位，stage 到 `/path/to/mali-overlay10/mali/lib[64]/egl/`。
2. A10 平台补丁（已并入 `apply-mali10.sh`，`EGL_DRIVER=angle` 打开）：
   - `ro.hardware.egl=angle` 时，A10 `libEGL` 的 system-driver 路径不会设置
     `angleBackend`，导致 wrapper 先 `native_window_api_connect()`，ANGLE Vulkan WSI
     再 connect 一次 → `-EINVAL`。现在 suffix 为 `angle` 时直接把
     `cnx->angleBackend` 设为 Vulkan，让 WSI 独占 native_window_* 调用。
   - `libvulkan` 的 `EnumerateDeviceExtensionProperties` 会阻塞等待
     `service.sf.present_timestamp`；SF 只在 `RenderEngine::create()` 之后才创建该
     属性，ANGLE/Vulkan RenderEngine 会死锁。已去掉阻塞等待（默认值为 true）。
   - VINTF 增加 `android.hardware.graphics.mapper@4.0` **passthrough** 声明
     （`patches/aosp-mali/manifest_mapper4.xml`）。A11 Mali 驱动调用
     `IMapper::getService("default", false)`；A10 只有在 VINTF 标注 passthrough 时
     才会回退 passthrough，否则返回 null 并在 `vkCreateSwapchainKHR` 空指针崩溃。
   - `SyncFeatures::useWaitSync()` / `GLExtensions::hasWaitSync()` 只在真正支持
     `EGL_ANDROID_native_fence_sync` 时才走 EGL 等 fence；ANGLE Vulkan 只有
     `EGL_KHR_wait_sync`，否则 SF 每帧 fence wait 直接失败。现在 ANGLE 下回退到
     `Fence::waitForever`。
3. `std::bad_cast` 根因与修复：
   - ANGLE 静态链接 libc++ 并把符号导出；A10 `libhidlbase` 也基于 libc++。两者在
     同一进程里对 `std::locale::id` / `std::use_facet` 解析到不同副本，构造时
     `std::bad_cast`。
   - `--exclude-libs` 只隐藏静态库归档里的符号，ANGLE 自身目标文件里实例化的
     libc++ 模板仍会导出；因此再加 `-fvisibility=hidden`，让两处都隐藏。
   - 这样不需要让 `libGLESv2_angle` 强制 NEEDED `libvulkan`，避免每个 GLES app
     都提前加载 Vulkan loader。

### 结果

- `sys.boot_completed=1`，SF running；
  `GLES: Google Inc. (ARM), ANGLE (ARM, Vulkan 1.1.218 (Mali-G610), Mali-G610-13.0.0), OpenGL ES 3.1.0`。
- `crash` buffer 为空、无新 tombstone、无 `std::bad_cast`。
- Launcher 正常绘制：`screencap` 非黑（~48KB，搜索框/Email/Gallery 等图标可见）；
  `dumpsys gfxinfo com.android.launcher3` 有帧统计。
- 假蓝牙保持可用：BT `state=ON`；假 WiFi 与基线一致（`Wi-Fi is enabling`，
  `numSupplicantCrashes=0`），A10 上仍无法最终 `enabled`。
- 注意：**全新 `/data` 首次启动正常；复用同一 `/data` 的第二次启动会黑屏**
  （Launcher 甚至 Settings 的 `screencap` 全黑，但 SF 仍用 ANGLE、`crash=0`）。
  目前确认与持久化数据/合成状态有关，不是 ANGLE 构建问题；测试时请用全新 data
  目录，或删除 `/data` 后重启。根因仍在排查（redroid HWC/gralloc 或 framework
  持久化状态）。

### 复现 / 产物

```bash
# 构建机
JOBS=48 bash /path/to/apply-angle10.sh /path/to/aosp10
EGL_DRIVER=angle bash /path/to/apply-mali10.sh /path/to/aosp10 /path/to/mali-overlay10/mali
bash /path/to/build-aosp10.sh
# 产物：/path/to/aosp-images10/{system,vendor}-cur.tgz
```

测试机当前运行 A12 ANGLE 镜像（`ro.hardware.egl=angle`）。mali 基线 tar 仍保留在
`user@FNOS_HOST:/tmp/system10.tgz`、`/tmp/vendor10.tgz`，可随时导入回退。

## 7. 其他可选方向

1. **A11/A12 + 原生 Mali（推荐生产）**
   - 已有验证镜像 `redroid/redroid:11.0.0-a-mali-wifi-bt`
   - 假 WiFi/蓝牙已验证
   - 不需要 A10 回移

2. **A10 + SwiftShader（软件）**
   - `ro.hardware.egl=swiftshader`
   - 稳定但慢，适合 WiFi/BT/轻应用

3. **Panthor + Mesa（开源 GPU）**
   - 需要新内核：`CONFIG_DRM_PANTHOR`、启用 `gpu-panthor@fb000000`、禁用 Mali CSF 绑定
   - 保留 `/lib/firmware/arm/mali/arch12.8/mali_csffw.bin`
   - 为 Android 10 构建 Mesa `panthor` + `droid` platform
   - 这是 host 内核 + Mesa 项目，不是容器内改库能完成

4. **VT/GPU 直通/VirGL**
   - 依赖 host 有 panthor/Mesa；当前 host 不具备
   - 不适合作为短期方案

---

## 8. 构建 / 测试命令

### 构建 A10

```bash
ssh user@BUILD_HOST
bash /path/to/apply-mali10.sh /path/to/aosp10 /path/to/mali-overlay10/mali
bash /path/to/build-aosp10.sh
# 产物：
# /path/to/aosp-images10/system-cur.tgz
# /path/to/aosp-images10/vendor-cur.tgz
```

注意：`apply-mali10.sh` 会从 `$HERE`（`/data`）复制：
- `graphics10/mapper4`
- `mapper4-shim`
- `gralloc10`
- `mali10.mk` / `mali10.rc` / `mali10-runtime`
- `mali-overlay10/mali`

修改 repo 里的脚本后，要同步到 `/data`。

### 导入测试机

```bash
# 本地中转
scp user@BUILD_HOST:/path/to/aosp-images10/system-cur.tgz /tmp/system10.tgz
scp user@BUILD_HOST:/path/to/aosp-images10/vendor-cur.tgz /tmp/vendor10.tgz
scp /tmp/system10.tgz /tmp/vendor10.tgz user@FNOS_HOST:/tmp/

ssh user@FNOS_HOST
bash /tmp/import-a12.sh redroid/redroid:10.0.0-a-mali-wifi-bt /tmp/system10.tgz /tmp/vendor10.tgz
```

### 启动 A10 容器

```bash
sudo docker rm -f redroid-a10
sudo mkdir -p /path/to/redroid-work/a10-test-data
sudo docker run -d --name redroid-a10 --privileged \
  --device /dev/mali0:/dev/mali0 \
  -v /path/to/redroid-work/a10-test-data:/data \
  -p 5582:5555 \
  redroid/redroid:10.0.0-a-mali-wifi-bt \
  androidboot.hardware=redroid \
  androidboot.redroid_gpu_mode=mali \
  androidboot.use_memfd=false \
  androidboot.redroid_fake_wifi=1 \
  androidboot.redroid_fake_gps=1 \
  androidboot.redroid_fake_bt=1 \
  androidboot.redroid_fake_net=1 \
  ro.adb.secure=0 ro.setupwizard.mode=DISABLED
```

### 把 dummy wlan 移进容器 netns

```bash
PID=$(sudo docker inspect -f '{{.State.Pid}}' redroid-a10)
sudo ip link add wlan11 type dummy 2>/dev/null || true
sudo ip link set wlan11 down
sudo ip link set wlan11 netns $PID
sudo nsenter -t $PID -n ip link set wlan11 name wlan0
sudo nsenter -t $PID -n ip link set wlan0 up
```

控制台容器 `redroid-console` 已自动做这一步；手动测试时用上面的命令。

### 验证

```bash
sudo docker exec redroid-a10 sh -c '
  getprop sys.boot_completed
  getprop ro.build.version.release
  getprop ro.hardware.egl
  getprop sys.gmali.version
  getprop init.svc.surfaceflinger
  dumpsys SurfaceFlinger | grep -m1 GLES
  dumpsys wifi | grep -m1 "Wi-Fi is"
  dumpsys wifi | grep numSupplicantCrashes
  dumpsys bluetooth_manager | grep -E "enabled:|state:"
  logcat -b crash -d | wc -l
'
```

`/tmp/a10-verify.sh` 已封装这些检查。

---

## 9. 关键文件

| 文件 | 作用 |
|---|---|
| `patches/aosp-mali/apply-mali10.sh` | A10 overlay、A11 runtime、RELR、ld.config、gatekeeper、EGL 默认值 |
| `patches/aosp-mali/apply-angle10.sh` | A10 工具链编译 ANGLE（Vulkan backend）并 stage 到 overlay |
| `patches/aosp-mali/manifest_mapper4.xml` | VINTF 声明 mapper@4.0 passthrough（Mali Vulkan 需要） |
| `patches/aosp-mali/build-aosp10.sh` | 构建、清理 stale staging、重打 vendor |
| `patches/aosp-mali/mali10.mk` | MALI_FILES / MALI_RUNTIME / PRODUCT_PACKAGES |
| `patches/aosp-mali/mali10.rc` | dma_heap 权限、libdrm/GLES 软链 |
| `patches/aosp-mali/mali10-runtime/` | unwind shim（versioned + unversioned） |
| `patches/aosp-mali/gralloc10/` | dma-buf redroid gralloc + bifrost handle 布局 |
| `patches/aosp-mali/mapper4-shim/` | A10 原生 mapper4 shim |
| `patches/aosp-mali/mapper4-redroid/` | 早期 A11 编译版本（已不用） |
| `patches/aosp-mali/gatekeeper10/` | A10 software gatekeeper HIDL service |
| `patches/aosp-mali/wifi10/` | wificond shim / wpa_supplicant / autoenable |
| `patches/aosp-mali/apply-wifi10.sh` | WiFi overlay |
| `patches/aosp-mali/apply-bt10.sh` | 蓝牙 RT 调度 |
| `docs/10-android10-build.md` | 更详细的 A10 记录 |
| `docs/11-android11-build.md` | 已验证的 A11 方案 |

---

## 10. 重要警告

1. **A11 源码树已被实验性修改**：
   - `/path/to/aosp11/hardware/interfaces/graphics/**/vts/**/Android.bp` 有被改名 `.disabled` 的文件
   - `hardware/interfaces/graphics/mapper/4.0`、`allocator/4.0` 曾被删除后恢复
   - 如果新 agent 要构建 A11，先恢复这些文件，或重新 sync A11 树
   - A10 构建现在不依赖 A11 树（mapper4 shim 在 A10 树内编译）

2. **当前测试容器是最新 ANGLE 实验镜像**（`ro.hardware.egl=angle`），SF 不能启动。  
   仓库 `apply-mali10.sh` 已把默认改回 `mali`，但需要重新构建/导入后才会生效。

3. **patchelf 会破坏 ELF**：
   - `patchelf --replace-needed` 曾把 `.dynstr` 移到未映射的 `0x80000`，导致 A10 linker SIGSEGV
   - 不要对 A11 大库随意 patchelf；优先用 `_a11` 重命名或 A10 原生编译

4. **不要再用 A12/A11 ANGLE 直接塞进 A10**：
   - 会崩在 `libhidlbase` 的 `std::locale::use_facet`
   - 必须 A10 工具链编译 ANGLE

5. **没有 git remote**：
   - 所有提交只在本地/构建机的 repo 副本；新 agent 需要先确认 `REPO_DIR` 和构建机上的源码/脚本同步
