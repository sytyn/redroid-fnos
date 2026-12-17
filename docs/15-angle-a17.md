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
  - ✅ **构建成功并打包**（2026-12-16 04:46）：
    - `ninja: 1h3m33.78s Build Succeeded: 27417 steps`
    - `/path/to/aosp-images17/system-cur.tgz` 751M、
      `/path/to/aosp-images17/vendor-cur.tgz` 127M
    - 产物 `out/target/product/redroid_arm64/{system,vendor}.img`
      （1.5G / 355M）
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

## 首次构建结果（2026-12-16）

- `m -j16` 构建成功：
  - `ninja: 1h3m33.78s Build Succeeded: 27417 steps`
  - `/path/to/aosp-images17/system-cur.tgz` 751M、
    `/path/to/aosp-images17/vendor-cur.tgz` 127M
  - 产物 `system.img` 1.5G、`vendor.img` 355M
- 导入测试机后启动失败，排查出两处 A17/redroid 适配点：

### 1. AOSP 17 init 拆成 first-stage / second-stage

- 本构建的 `/system/bin/init` 是 **second-stage** 二进制：
  - `strings` 有 `Second-stage init requires an argument to main()`
  - 直接 `/init -> /system/bin/init` 启动会 `SIGABRT`（exit 127）
- AOSP 17 真正的 first-stage init 是独立模块 `init_first_stage`
  - 产物：`out/soong/.intermediates/system/core/init/init_first_stage/
    android_ramdisk_arm64_armv8-a/unstripped/init`
  - 容器没有 ramdisk，需要把该二进制放到 rootfs 的 `/init`（替代 symlink）
  - `build-aosp17.sh` 打包 `system-cur.tgz` 时自动把它写为 `./init`
  - `import-angle17.sh` 遇到旧包（`/init` 是 symlink）时会用
    `a17-init-first-stage` 替换
- 首启日志显示 first-stage init 在容器里因挂载错误中止：
  - `mount("sysfs", "/sys", "sysfs", ...) failed Device or resource busy`
  - `mount("selinuxfs", "/sys/fs/selinux", "selinuxfs", ...) failed No such file or directory`
  - `Init encountered errors starting first stage, aborting`
  - 根因：AOSP 17 把这些挂载错误当 fatal，而 redroid 容器需要容忍

### 2. A17 缺少 redroid 容器启动补丁

`/path/to/redroid-patches/android-15.0.0_r1` 中的 redroid 补丁 A17 尚未打；
已通过 `patches/aosp-mali/port-redroid-patches17.py` 移植（幂等）：

- 已直接应用成功的 A15 补丁：
  - `external/minijail` disable seccomp
  - `external/selinux` ignore selinux（`SE_HACK/se_hack1` 宏）
  - `frameworks/native` binder fix
  - `system/core` 0002 allow override `ro.*` prop、0004 ignore input、
    0005 ignore devfs mount、0006 auto alloc binder devices
  - `system/libhwbinder`、`system/libvintf`（忽略兼容性检查 / config.gz 读取）
  - `system/netd` 0002/0003
- 手动适配到 A17 代码（因路径/代码有变化）：
  - `system/fs/fs_mgr/libfstab/boot_config.cpp`：读 `/proc/self/cmdline`
    （A17 把 fs_mgr 从 `system/core/fs_mgr` 移到 `system/fs/fs_mgr`）
  - `system/core/init/first_stage_init.cpp`：
    - 不再因 first-stage 挂载错误 `LOG(FATAL)`；`FirstStageMount` 失败只报错
    - 加 `mount("/system/etc", "/etc")` + `unshare(CLONE_NEWCGROUP)`
    - 直接 exec `/system/bin/init second_stage` 并透传容器 cmdline 参数
      （绕过 `selinux_setup`）
  - `system/core/init/service.cpp`：`ComputeContextFromExecutable` 加 `se_hack1("HACKED")`
  - `system/core/rootdir/init.rc`：去掉 rootfs remount ro、fusectl mount
  - `frameworks/base` `ProcessList.java`：cgroup 创建失败不再抛 AssertionError
  - `packages/modules/Connectivity`：
    - `bpf/loader/NetBpfLoad.cpp`（A17 路径变了）：忽略 bpf_jit sysctl 写入失败、
      禁用 loadAllObjects 失败后的 sleep/return
    - `service/jni/com_android_server_connectivity_ClatCoordinator.cpp`：
      `fatal = false`
  - `system/netd`：`BandwidthController` / `Controllers` / `IptablesRestoreController`
    忽略 iptables/bandwidth 初始化错误
  - `system/vold/Utils.cpp`：忽略 project quota 错误
- 这些改动需要重跑 `m` 重新出包；`build-aosp17.sh` 已串入
  `port-redroid-patches17.py`
- 重新构建成功（2026-12-16 08:17 UTC）：
  - `ninja: 12m22.85s Build Succeeded: 2113 steps`
  - 新 `system-cur.tgz` 764M（含顶层 `init` first-stage 二进制，
    16.4MB，BuildID `f6b826cb...`）/ `vendor-cur.tgz` 127M
- 重新导入 `redroid/redroid:17.0.0-angle`（sha `8911687e`）并启动测试中
- 启动容器（`--privileged`，全新 `/data`）后测试机失联：
  - `ping FNOS_HOST` 正常，但 22 / 5592(A16) / 5597(A17) 全部
    `Connection refused`（Windows 与构建机结果一致），持续 10+ 分钟
  - 测试机原本已运行 7 天，需现场检查/重启
  - 后续重试前排查：特权容器内 init 若 panic/reboot 可能影响宿主机；
    尽量禁用 reboot（CAP_SYS_BOOT / seccomp），并先看主机 dmesg
- 宿主测试机重启后继续排查（2026-12-17）：
  - 上次失联根因（看 `/var/log/kern.log`）：容器启动 1s 后
    `sysrq: Terminate All Tasks`。AOSP init 的 `reboot.cpp` 在
    `KillAllProcesses(true)` 时写 `i` 到 `/proc/sysrq-trigger`（procfs 非
    命名空间隔离），特权容器里直接杀掉宿主机全部用户态进程；同时
    服务 `reboot_on_failure` 失败会触发该 shutdown 路径
  - 安全措施（`port-redroid-patches17.py` + `import-angle17.sh`）：
    - `reboot_utils.cpp` `RebootSystem()` 在容器中直接 `_exit(1)`，不调用
      `reboot(2)`
    - `PROC_SYSRQ` 改为 `/dev/null`；导入脚本还会把 init 二进制里的
      `/proc/sysrq-trigger` 字符串换成 `/dev/null`
    - `service.cpp` 忽略 `reboot_on_failure`（仅记录日志）；导入脚本同时
      移除 rc 中的 `reboot_on_failure`
    - 启动容器使用 `--cap-drop=SYS_BOOT`
- A17 首启逐项排障（均已加入 `port-redroid-patches17.py` / 导入脚本）：
  1. cgroup2：A17 `CgroupSetup()` 遇到 v1 controller 挂载失败即 return false，
     导致 `/sys/fs/cgroup/system` 未创建、所有服务 `createProcessGroup`
     ENOENT。改为失败仅告警继续（`cgroup_map_write.cpp`）
  2. 单 mount namespace：`SwitchToMountNamespaceIfNeeded` 在
     `bootstrap_ns_id == default_ns_id` 时对同一 namespace 调 `setns` 报
     EINVAL，导致 `enter_default_mount_ns` 失败；直接返回
  3. first-stage：A17 `InitDevices` 才会创建 `/dev/block`，但 redroid 无
     fstab 导致 `FirstStageMount` 不可用被跳过；在 `FirstStageMain` 中显式
     `mkdir /dev/block` 和 `/dev/block/mapper`，apesxd-bootstrap 才能 mknod
     loop 设备挂载 39 个 APEX
  4. HIDL `hwservicemanager` 崩溃：A17 `getBinderCallingContext()` 在
     `getCallingSid()==nullptr` 时 CHECK 失败；移植 A15 libbinder 思路到
     `system/libhwbinder/IPCThreadState.cpp`，`mCallingSid = "HACKED"`
  5. `NetBpfLoad` 早退：共享内核已有 BPF 对象时 `bpfGetNextProgId/MapId`
     返回 32/33 导致 `bpfloader` 退出、init 的 `wait_for_prop
     bpf.progs_loaded 1` 卡住；忽略已有对象检查，并在 doLoad 失败时兜底
     设置 `bpf.progs_loaded=1` 后返回 0
  6. netd `BpfHandler::init` 失败会 `abort()`；改为返回 -1 继续（netd 还在
     `Controllers.cpp` 中因 XFRM netlink 不可用 `exit(4)`，改为仅告警继续）
  7. `system_server` ashmem：A17 libcutils 新逻辑要求
     `/dev/ashmem<boot_id>`，容器宿主内核只有 `/dev/ashmem`，导致
     `ApplicationSharedMemory` 抛 ENOENT、system_server 每 5s 崩溃并被
     netd 的 `onrestart restart zygote` 连锁重启；改
     `libcutils/ashmem-dev.cpp` 的 `get_ashmem_device_path()` 直接返回
     `/dev/ashmem`
  8. ANGLE/Vulkan ABI：A13 的 vendor `libbacktrace/libutilscallstack/
     libunwindstack` 引用旧 `android::base::Basename(std::string const&)`，
     A17 libbase 已改为 `Basename(std::string_view)`，加载
     `vulkan.rk3588.so` 报 cannot locate symbol；导入时用 A17 自己的
     `/system/lib64/{libunwindstack,libutilscallstack}.so` 替换 vendor 版本并
     删除 vendor `libbacktrace.so`
     - 验证时热替换后 SurfaceFlinger 立即恢复：
       `ANGLE (ARM, Vulkan 1.3.231 (Mali-G610 (0xA8670000)), Mali-G610-18.0.0),
       OpenGL ES 3.2 (ANGLE 2.1 git hash: 8d879693...)`
  - 其余已知非阻塞噪音：`/vendor/bin/hw/rild` 缺 `libcutils.so`
    （sphal 找不到，反复重启但非渲染关键）；netd 的 iptables legacy 报
    无法初始化 table（已按 A15 补丁忽略）

## 风险

- redroid 没有 A17 分支/补丁；`/path/to/redroid-patches` 只到 A14，
  A15/A16 镜像是官方预编译。A17 只能用 `device_redroid@16.0.0` 试配，
  已手动移植 A15 补丁；后续可能还需适配其他 redroid 补丁。
- A17 的 Mali/ANGLE 兼容性未知；A13 的 g18p0 用户态在 A17 上可能需要替换。
- 首次同步/构建周期长（数小时到数天）。
