# Android 17 源码构建（启动，2026-12-14）

分支：`angle-matrix`

## 现状

- AOSP 17 已确认可用：manifest 有 `android-17.0.0_r1` / `android-17.0.0_r2`
  （以及 security 分支），是正式 release，不是 preview。
- redroid 上游**没有** `redroid-17.0.0` 分支：
  - `device_redroid` 最新是 `redroid-16.0.0`
  - `vendor_redroid` 用 `master`
- 构建机（`user@BUILD_HOST`）资源：
  - `/data` 剩余 ~622G
  - 现有源码：A13 198G、A11 188G、A12 200G
  - chroot 现有 `/path/to/focal`（Ubuntu 20.04），对 A17 工具链偏旧

## 已启动

1. `repo init`（A17）：
   - 源码目录：`/path/to/aosp17`
   - `repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest -b android-17.0.0_r1 --depth=1 --repo-rev=stable`
   - 本地 manifest：`/path/to/aosp17/.repo/local_manifests/redroid.xml`
     （`device_redroid` = `redroid-16.0.0`，`vendor_redroid` = `master`，
     以及 `redroid-c2` / `redroid-omx` / `device_redroid-prebuilts`）
2. `repo sync` 已开始：
   - `repo sync -c -j2 --retry-fetches=10 --no-tags --no-clone-bundle`
   - 日志：`/path/to/sync17.log`
   - 预计 200G 左右，按 USTC 限速会跑数小时
3. 新 chroot 已装好：
   - `/path/to/noble` = Ubuntu 24.04（glibc 2.39），用于 A17 prebuilts/clang
   - `debootstrap --variant=minbase noble ...` 已完成
   - 正在装 AOSP 构建依赖（`/path/to/noble-deps.log`，已加 `universe` 源）

## 设备配置（device_redroid@16.0.0）

- `PRODUCT_SHIPPING_API_LEVEL := 34`
- 默认会编 `libEGL_angle` / `libGLESv1_CM_angle` / `libGLESv2_angle` 和
  `vulkan.pastel`（ANGLE + SwiftShader），没有 Mali
- `BoardConfig.mk` 用 `BoardConfigGsiCommon.mk`，`DEVICE_MANIFEST_FILE += device/redroid/manifest.xml`
- A17 上先按这个配置最小构建；Mali 在构建后按 A15/A16 的方式注入
  （或把 A13 `apply-mali.sh` + `folding-patch.py` 适配到 A17 源码）

## 进度

- `repo sync`：✅ 完成（~141G，`repo sync has finished successfully`）
- `noble` chroot：✅ Ubuntu 24.04，AOSP 构建依赖已装（JDK 21、gcc/g++-multilib 等）
- A17 构建进行中（`/path/to/build17.log`）：
  - A17 的 `lunch` 格式变了，旧 `lunch redroid_arm64-userdebug` 会报
    `Invalid lunch combo`；要用 `lunch redroid_arm64-trunk_staging-userdebug`
  - 第一次 `soong_build` 因 8G swap 用尽被 OOM kill；已加 32G swap
    （`/path/to/swap17.img`，总 39G）并降到 `JOBS=16` 后重跑
  - `soong_build` 已通过（`out/soong/build.redroid_arm64.ninja` ~504MB）
  - 随后 kati 报重复模块：`avcenc` 同时由
    `device/redroid-prebuilts` 和 `external/libavc/examples` 定义
  - 修复：`patches/aosp-mali/patch-aosp17-tree.sh` 在 A17
    （`PLATFORM_VERSION` 为 `17` 或 `Baklava`）下从
    `device/redroid-prebuilts/Android.mk` 的预编译 bin 列表中剔除
    `avcenc`/`vainfo`（平台自带 `external/libavc/examples`、
    `external/libva-utils`），`build-aosp17.sh` 构建前自动调用它
  - 第二次构建跑到 188022 步后失败：`apexer` 调 `/usr/bin/fallocate`
    报 `Operation not supported`（`/data` 是 ext3，不支持 fallocate）；且
    `out` 已涨到 ~100G，磁盘余 ~348G
  - 修复：`patches/aosp-mali/fix-noble-fallocate.sh` 把 chroot 内
    `/usr/bin/fallocate` 换成包装脚本，遇到 ext3 不支持时回退 `truncate`
    （保持稀疏文件大小）；失败命令已手动重跑通过，构建已续跑
  - 续跑时 `soong_ui --dumpvars-mode` 出现 futex 挂起（无子进程）；
    清理 `out/.module_paths/files.db` + `out/soong/build.redroid_arm64.ninja*`
    后重启，dumpvars 通过并重建 `files.db`，已编译对象保留
  - 备注：重启脚本不要用 `pkill -f` 匹配包含自身命令行的模式（会自杀），
    且外层重试要保证幂等，避免重复启动多个构建
  - 备注：`/data` 为 ext3，单文件大小/无 extent 等限制在后续生成超大镜像时要留意
- 脚本已加入仓库：
  - `patches/aosp-mali/sync-aosp17.sh`
  - `patches/aosp-mali/build-aosp17.sh`
  - `patches/aosp-mali/patch-aosp17-tree.sh`
  - `patches/aosp-mali/fix-noble-fallocate.sh`

## 后续步骤

1. 等 `repo sync` 完成（`/path/to/sync17.log` 出现 `Syncing work tree: 100%`）
2. 安装 chroot 构建依赖（AOSP `install-build-deps.sh` 或等价包）
3. 适配 redroid 设备配置到 A17：
   - `device/redroid` 用 `redroid-16.0.0`，A17 的 Soong/VINTF/sepolicy 若有变化需要改
   - `vendor/redroid` master
   - 先做最小构建（不追加 fake WiFi/BT 补丁，聚焦渲染）
4. `source build/envsetup.sh && lunch redroid_arm64-userdebug && m -j`
5. 产物打包 → 导入测试机 → 按 A15/A16 的方式注入 Mali/ANGLE：
   - `ro.board.platform=rk3588`
   - A13 Mali 用户态（或 A17 可用版本）
   - `vulkan=rk3588`、`mali.rc` dma_heap 0666、BT disable

## A17 Mali/ANGLE 注入（构建后）

A17 源码构建默认只带 ANGLE + SwiftShader（`redroid.mk` 里的 `libEGL_angle` +
`vulkan.pastel`），没有 Mali。构建出 `system.img`/`vendor.img` 后，按 A15/A16
的方式注入 A13 Mali 用户态：

1. `docker import` 镜像（`/path/to/aosp-images17/{system,vendor}-cur.tgz`）
2. 拷 A13 Mali 用户态（g18p0）+ `liblzma`：
   - `libGLES_mali.so` / `vulkan.rk3588.so`
   - `allocator-V1-bifrost` / `allocator-V1-arm` / `mapper@4.0-impl-bifrost`
   - `libgralloc_priv*` / `libgpudataproducer` / `libgralloctypes` / `libdrm_stack`
   - `allocator-V1-ndk` / `common-V3-ndk` / A13 `libbacktrace`/`libunwindstack` /
     `liblzma`
   - `allocator-V1-service` + rc
3. VINTF：AIDL allocator V1 + mapper `@4.0::IMapper/default`
4. props：
   - `ro.board.platform=rk3588`
   - `ro.hardware.vulkan=rk3588`（或在 `gpu_config.sh` guest 里改）
   - `ro.hardware.egl=angle`（默认已是）
5. `mali.rc` dma_heap 0666
6. `bt-disable`（A17 的 BT 栈同样可能因 SCHED_FIFO abort）
7. 验证：SF `ANGLE (ARM, Vulkan …, Mali-G610 …)`、Launcher 非黑、`crash=0`

如果 A13 g18p0 在 A17 上 ABI 不兼容，再考虑用 A16/A17 的 Mali 用户态替换。

## 风险

- redroid 没有 A17 分支/补丁；`/path/to/redroid-patches` 只到 A14，
  A15/A16 镜像是官方预编译。A17 只能用 `device_redroid@16.0.0` 试配，
  可能需要改 Soong/init/sepolicy。
- A17 的 Mali/ANGLE 兼容性未知；A13 的 g18p0 用户态在 A17 上可能需要替换。
- 首次同步/构建周期长（数小时到数天）。
