# 串流与 ws-scrcpy

## 方案

使用 NetrisTV/ws-scrcpy（scrcpy 1.19 + WebSocket fork），因为它的 MSE/Broadway 播放器在 **纯 HTTP** 下也能出画面；ws-scrcpy-web 依赖 WebCodecs，需要 HTTPS，官方镜像只有 amd64，本机不适用。

- ws-scrcpy 监听 `127.0.0.1:18000`
- 控制台把网关的 `/s/*` 反代到它（HTTP + WebSocket upgrade）
- 页面里用 iframe 嵌入，自动直达流，不再显示设备列表

## 构建

`patches/ws-scrcpy-fnos.patch` 是对 `NetrisTV/ws-scrcpy` master 的完整改动。

```bash
WORK=/path/to/build/wss
cd $WORK
curl -fL -o ws.tgz "https://gh-proxy.com/https://github.com/NetrisTV/ws-scrcpy/archive/refs/heads/master.tar.gz"
tar xzf ws.tgz
cd ws-scrcpy-master
patch -p1 < /path/to/patches/ws-scrcpy-fnos.patch

# 必须 Node 16（node-pty@0.10 的 ABI）
docker run --rm -v $WORK:/w -w /w/ws-scrcpy-master node:16-bullseye bash -lc \
  "npm install --ignore-scripts --no-audit --no-fund && npm rebuild node-pty && npm run dist:prod"
cd dist
docker run --rm -v $WORK:/w -w /w/ws-scrcpy-master/dist node:16-bullseye bash -lc \
  "npm install --omit=dev --ignore-scripts --no-audit --no-fund && npm rebuild node-pty"
```

把 `dist/` 放进控制台构建上下文 `console/wss/`，并写 `config.yml`：

```yaml
runGoogTracker: true
runApplTracker: false
server:
  - secure: false
    port: 18000
```

## 补丁内容

| 改动 | 说明 |
|---|---|
| 自动进流 | `DeviceTracker.maybeAutoplay`：`#!autoplay=1&udid=...&player=...` 时拿到动态 ws 地址后跳转到 `action=stream`，并强制 reload（hash 变更不会重载文档） |
| 只监听本地 | `HttpServer.listen(port, '127.0.0.1', ...)` |
| 中文 | `i18n-zh.ts`：字典 + MutationObserver + 面板 CSS，覆盖控件栏、More 面板、画面设置、熄屏/亮屏 |
| 旋转按钮 | 加到右侧 `control-buttons-list`（原来只在 More 面板） |
| 码率/帧率滑块 | 码率 1–50 Mbps、帧率 20–60 fps，带数值显示 |
| 默认值 | 8 Mbps / 60 fps / 720×720 bounds / `MseDecoder2` 存储前缀 |
| 触摸释放 | 黑边区域坐标钳制（不再判 invalid 丢 UP）+ 全局 mouseup/blur + pointer capture |
| 触摸兜底 | document `mouseup`、window `blur`、同源父页面 `mouseup` |

## 播放器

| 显示名 | code | 场景 |
|---|---|---|
| H264 Converter | `mse` | 默认，MSE，低延迟 |
| Broadway | `broadway` | WASM 软件解码，兼容性最好 |
| WebCodecs | `webcodecs` | 只在 https 下可用（安全上下文要求） |

控制台页面按协议自动选择：http 默认 mse，https 可选 webcodecs。

## 分辨率上限（重要）

scrcpy-server 1.19 在这块板子上只有 **720p 档稳定出帧**。把 bounds 调到 1080/1920 时，设备端编码器有输出但客户端收不到画面。

默认 `720×720`，用户可以在「更多 → 画面设置」里把最大宽度/高度调高再点「画面设置」应用；失败时点「重载」恢复。

要真正上 1080p+，需要换 ws-scrcpy-web（scrcpy 3.x + WebCodecs + HTTPS），属于后续工作。

## 冷启动

首次连接需要 30–45 秒（推 scrcpy-server、起编码器、握手）。控制台在画面区显示「正在连接画面…」，出帧后消失，90 秒超时提示。

控制台与 ws-scrcpy 都必须在容器内 `sys.boot_completed=1` 后才 `adb connect` / 启动 scrcpy-server：

- redroid 在 Android 用户态就绪前就暴露 adbd。过早启动 scrcpy-server 会缓存空的 `IDisplayManager`，之后串流在 `DisplayManager.getDisplayIds()` 抛 `AssertionError`，页面只能等到 90 秒超时。
- 控制台启动/重启任务期间禁用「画面」按钮并提示等待系统就绪；`/api/instances/:id/logs` 改用 `docker exec ... logcat`，不再因读日志提前 `adb connect`。
- ws-scrcpy 的 `Device.startServer()` 等待 `sys.boot_completed=1`，并合并并发启动请求。

## Android 13–17 ANGLE 的 32 位图形库（重要）

`redroid/redroid:13.0.0-angle` 原镜像把 64 位 ELF 放进了 `/vendor/lib/arm.graphics-V3-ndk.so`（也误放了 64 位的 `/vendor/lib/libgpudataproducer.so`）。32 位的 `android.hardware.media.omx@1.0-service` 加载 `mapper@4.0` 失败后回退 Gralloc2，随后拒绝 Android 13 的 usage 位：

```text
E/vndksupport: "/vendor/lib/arm.graphics-V3-ndk.so" is 64-bit instead of 32-bit
E/Gralloc2: buffer descriptor contains invalid usage bits 0x50000000000
E/GraphicBufferAllocator: Failed to allocate ... usage 10303: -22
```

结果就是 WebSocket 握手能完成但没有任何视频帧。修复方式是给 `/vendor/lib/arm.graphics-V3-ndk.so` 放回 ARM32（ELF32、SONAME 同名）的 AIDL stub；NAS 上已用派生镜像覆盖该文件并保留原镜像标签 `redroid/redroid:13.0.0-angle-orig-20261221`。修复后 32 位 OMX 服务可正常加载 `mapper@4.0`，SoftAVCEnc 能稳定出帧。后续重建 A13 镜像时需校验 `/vendor/lib` 下不含 64 位 ELF。

`redroid/redroid:14.0.0-angle` 原镜像只注入了 64 位 Mali 用户态，缺少 32 位图形栈。串流时 32 位 OMX 服务回退 Gralloc2，SurfaceFlinger 无法导入编码器 surface 的 buffer，导致黑屏：

```text
E/mali_gralloc: bad handle: numFds = 1
W/GraphicBufferMapper: importBuffer(...) failed: 2
E/CompositionEngine: ANativeWindow::dequeueBuffer failed for display [scrcpy] with error: -22
F/RenderEngine: output buffer not gpu writeable
```

修复方式是补齐 `/vendor/lib` 下的 32 位图形栈（含 `arm.graphics-V3-ndk.so`、`android.hardware.graphics.common-V3-ndk.so`、`android.hardware.graphics.mapper@4.0.so`、`android.hardware.graphics.common@1.2.so`、`libdrm_stack.so` 以及 `/vendor/lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so`）；NAS 上保留 `redroid/redroid:14.0.0-angle-orig-20261221` 备份标签。修复后 SurfaceFlinger 不再崩溃，黑屏解除。

`redroid/redroid:15.0.0-angle` 存在同样问题，并且 32 位 `mapper@4.0-impl-bifrost.so` 还依赖 `/vendor/lib/libdmabufheap.so`，所以修复文件比 A14 多这一项。NAS 上保留 `redroid/redroid:15.0.0-angle-orig-20261221` 备份标签。

`redroid/redroid:16.0.0-angle` 与 A15 相同，也需要上述 32 位图形栈和 `libdmabufheap.so`；NAS 上保留 `redroid/redroid:16.0.0-angle-orig-20261221` 备份标签。

`redroid/redroid:17.0.0-angle` 除了同样需要这组 32 位图形栈和 `libdmabufheap.so`，还需要启用 Codec2：原镜像 `/vendor/etc/init/redroid.common.rc` 默认 `debug.stagefright.ccodec=0`，而 Android 17 已移除 SoftOMX 编码器，导致 MediaCodecList 为空、scrcpy 拿不到 H.264 编码器。修复后把 `debug.stagefright.ccodec` 设为 `4` 并设置 `debug.stagefright.c2inputsurface=-1`，使用 `c2.android.avc.encoder`；NAS 上保留 `redroid/redroid:17.0.0-angle-orig-20261221` 备份标签。

## Android 10 1080p / 非 16 倍数宽度黑屏（gralloc stride 对齐）

Android 10 的 ANGLE 镜像（`redroid/redroid:10.0.0-angle`）在 1080×1920 等宽度下截图/串流全黑（buffer 全 0，连 alpha 也是 0），而 720×1280、544×960、736×1280、1088×1280 正常；规律是**宽度必须是 16 的倍数**。

根因在 A10 自定义 `gralloc.redroid.so` 的 `gralloc_alloc`：

```cpp
const size_t tileWidth = 2;
size_t stride = align(width, tileWidth);          // (width + 1) & ~1
hnd->plane_info[0].byte_stride = stride * bytesPerPixel;
```

- 1080 宽 RGBA8888 的 stride 是 1080 像素 = **4320 字节**，`4320 % 64 = 32`，不满足 Mali GPU + 老版 ANGLE Vulkan 的 **64 字节行跨度对齐**要求（即 16 像素）；渲染/合成静默失败，SurfaceFlinger 仍正常翻转、无崩溃，但 buffer 保持全 0。
- 分配大小本身没有少分配：`size = (aligned_height * stride * bpp + 4 + 4095) & ~0xfff`，反汇编里的 `add #0x1003`（`0x1003 = 4 + 4095`）后接 `& ~0xfff` 是**向上取整到 4096 页**，不是向下取整。

修复：把行跨度按 64 字节对齐（RGBA8888 即 16 像素，540→544、1080→1088），同时修 32/64 位两份 `/vendor/lib*/hw/gralloc.redroid.so`：

- 源码修复在 `angle-matrix` 分支 `patches/aosp-mali/gralloc10/gralloc.cpp`（`alignPixels = 64 / gcd(64, bpp)`，非整除时按 64 像素）。
- 已发布镜像是对原 A10 镜像做二进制指令补丁（AArch64 `0x2a2c`/`0x2a34`、ARM Thumb-2 `0x17e6`/`0x17ec`，`add #1`/`bic #1` 改为 `#15`），补丁脚本 `patches/aosp-mali/fix-a10-gralloc-stride.py`；NAS 上保留备份标签 `redroid/redroid:10.0.0-angle-orig-20261222`。
- 验证：修复后全新 `/data` 启动 1080×1920 截图 `distinct=783`、首像素 `7e 5d 6e ff`、无全 0；540×960 与 720×1280 回归正常，`logcat -b crash` 为空。
- 控制台同步修复：编辑分辨率/端口/渲染等影响容器创建参数的设置后，下次启动/重启会按配置签名（`redroid.config-sig` 标签）检测到变化并自动 `docker rm -f` 重建旧容器，不再复用旧 `Cmd`。

## Android 10 复用 /data 二次启动后状态栏/桌面层丢失与图标空白

修好 1080p 黑屏后，A10 ANGLE 镜像还有两个互相独立、都会在**复用同一 `/data` 二次启动**后暴露的缺陷（原版 `10.0.0-angle-orig-20261222` 同样存在，与 gralloc 补丁无关）：

### 1. 状态栏 + Launcher 层整体不可见（只剩壁纸）

- 现象：首次启动（全新 `/data`）桌面完整；`docker restart` 后只有壁纸，状态栏、搜索框、图标全部消失，点屏幕也无反应（实际 Launcher 在前台，只是层不显示）。
- 根因：`/data/user_de/0/*/code_cache/` 下两个 ANGLE program-binary 缓存文件二次加载后，程序链接成功但绘制不出内容：
  - `com.android.opengl.shaders_cache`（libEGL `egl_cache`，`EGL_ANDROID_blob_cache`）
  - `com.android.skia.shaders_cache`（hwui `skiapipeline::ShaderCache`）
- 证据：好数据注入这两个文件即坏；坏数据只删 `code_cache/*` 即恢复；只删 systemui 的缓存状态栏恢复，只删 launcher3 的缓存 Launcher 层恢复。
- 修复：让 `ActivityThread.setupGraphicsSupport -> HardwareRenderer.setupShadersDiskCache(openglPath, skiaPath)` 的 JNI wrapper 直接返回，不再调用 `android::egl_set_cache_filename` / `ShaderCache::setFilename`，libEGL blob cache 与 hwui ShaderCache 保持关闭（内存缓存不受影响）。
  - 补丁脚本 `patches/aosp-mali/fix-a10-shader-cache.py`（通过 JNINativeMethod 表定位 `setupShadersDiskCache`）：
    - AArch64 `lib64/libandroid_runtime.so` @ `0x11e8a4`：`stp x22,x21,[sp,#-0x30]!` → `ret`
    - ARM Thumb-2 `lib/libandroid_runtime.so` @ `0xbf3b2`：`push {r4,r5,r6,r7,lr}` → `bx lr`
  - 验证：打补丁后全新数据启动不再写出 `com.android.*.shaders_cache`；坏数据直接启动也正常（旧缓存被忽略）。

### 2. 图标 / dock 图标空白（有文字标签无图像）

- 现象：桌面有状态栏、搜索框、Email/Gallery 文字标签，但所有图标（含 dock）是空白。
- 根因：Launcher3 `BaseIconCache` 在 API ≥ 28 时用 `inPreferredConfig = Bitmap.Config.HARDWARE` 从 `app_icons.db` 解码图标；A10 ANGLE/Mali 上 `BitmapFactory` 解码为 HARDWARE 位图时像素全 0（`copy(ARGB_8888)` 回读 `nonzero=0`、`alphaSum=0`），而同一 blob 以 ARGB_8888 解码正常，`Bitmap.createBitmap(Picture)` 创建的硬件位图回读也正常——问题在解码上传路径（CPU lock/upload 进 GraphicBuffer 对 GPU 不可见），不在显示/读回路径。
- 修复：让 `GraphicsJNI::isHardwareConfig(JNIEnv*, jobject)` 恒返回 `false`，`doDecode` 就会把 `inPreferredConfig` 改写为软件配置并保留软件解码位图，所有走 `BitmapFactory` 的解码都得到正常 ARGB_8888 位图。
  - 补丁脚本 `patches/aosp-mali/fix-a10-bitmap-hardware.py`（通过 `.dynsym` 定位 `_ZN11GraphicsJNI16isHardwareConfigEP7_JNIEnvP8_jobject`）：
    - AArch64 `lib64/libandroid_runtime.so` @ `0x15a110`：`cbz x1,...; stp x29,x30,[sp,#-0x10]!` → `mov w0, wzr; ret`
    - ARM Thumb-2 `lib/libandroid_runtime.so` @ `0xe8f30`：`cmp r1,#0; itt eq` → `movs r0,#0; bx lr`
  - 验证：`BitmapFactory.decodeByteArray(..., HARDWARE)` 返回的位图 `copy(ARGB_8888)` 非零；旧坏数据直接启动图标全部恢复；点击 Email 图标可正常打开应用。

### 镜像与验证

- 镜像 `redroid/redroid:10.0.0-angle` 已重打（ID `d0dda0c5123c`，在 `10.0.0-angle-gralloc-20261222` 之上叠加两个 `libandroid_runtime.so` 补丁）并推送到 Docker Hub `sytyn/redroid:10.0.0-angle`，digest `sha256:82b48a7b910fc4e0a4b622c0ccdece3f04f143121ea0d4b2d2d47a6a001ec2f5`（linux/arm64）；NAS 备份标签：`10.0.0-angle-orig-20261222`（原版）、`10.0.0-angle-gralloc-20261222`（仅 gralloc 补丁）。
- 验证矩阵：全新 `/data` 1080×1920 启动 + 连续 4 次重启正常；旧坏数据（用户实例 `/data/android10angle`）启动正常；720×1280 全新启动 + 重启正常；`user_de/0/*/code_cache` 不再生成 `com.android.{opengl,skia}.shaders_cache`。
- 控制台管理的实例不会因镜像内容变化自动重建容器（只在创建参数变化时按 `redroid.config-sig` 重建），升级镜像后需要删除旧容器再通过控制台启动一次。

## 已知问题

- 同一设备同时只能有一个流正常工作，多标签会抢编码器导致黑屏。
- 设备息屏/锁屏时画面是黑的，控制台启动实例后不会自动常亮；可用右侧「电源」键唤醒。
