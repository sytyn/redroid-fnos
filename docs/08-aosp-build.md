# 自编译 AOSP 13（Mali 硬件加速）

> 目标：在 x86_64 构建服务器上交叉编译 Android 13（arm64）redroid 镜像，
> 运行在 fnOS（FNOS_HOST，Orange Pi 5 Plus / RK3588）上，使用 Mali-G610
> 硬件渲染，替代现成的 `cnflysky/redroid-rk3588:lineage-20`。

## 构建服务器

| 项 | 值 |
|---|---|
| 地址 | `BUILD_HOST`（root 免密） |
| 系统 | Ubuntu 24.04.2，内核 6.8 |
| CPU / 内存 | 48 核 / 62 GB |
| 磁盘 | `/data` 1.8T（构建目录） |
| 构建根 | `/path/to/aosp` |
| 构建 chroot | `/path/to/focal`（Ubuntu 20.04，JDK 11） |

服务器无法直连 GitHub / android.googlesource.com。实际使用的通道：

- AOSP 源码：`https://mirrors.ustc.edu.cn/aosp/`（有 429 限速，降并发）
- redroid 的 GitHub 仓库：提前镜像到 `/path/to/redroid-mirror`（`file://`）
- 加速：Windows 桌面上的 Clash 代理通过反向 SSH 隧道暴露为
  `127.0.0.1:17890`，构建服务器用 `url.insteadOf` 把 USTC 地址改写为
  `https://android.googlesource.com/`，走代理下载。

```powershell
# Windows 侧（保持进程）
ssh -N -R 17890:127.0.0.1:17890 user@BUILD_HOST
```

```bash
# 构建服务器侧
git config --global http.proxy http://127.0.0.1:17890
git config --global https.proxy http://127.0.0.1:17890
git config --global url."https://android.googlesource.com/".insteadOf \
  "https://mirrors.ustc.edu.cn/aosp/"
```

## 源码

tag：`android-13.0.0_r82`（redroid 13 对应的 AOSP 版本）。

```bash
mkdir -p /path/to/aosp && cd /path/to/aosp
export REPO_URL=file:///path/to/redroid-mirror/git-repo
repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest \
  -b android-13.0.0_r82 --depth=1 --repo-rev=stable
# local_manifests/redroid.xml 见 patches/aosp-mali/local_manifests.xml
repo sync -c -j12 --no-tags --no-clone-bundle
```

本地 manifest 做了两件事：

1. 加入 redroid 自己的 `device/redroid`、`device/redroid-prebuilts`、
   `vendor/redroid`、`hardware/redroid/{c2,omx}`。
2. 移除用不到的 kernel / Pixel / Cuttlefish 项目（约省 15 GB，redroid
   不编译内核）。

## redroid 补丁

```bash
/path/to/redroid-patches/apply-patch.sh /path/to/aosp android-13.0.0_r82
```

补丁内容：booting、禁用 seccomp/selinux、允许内核 cmdline 覆盖
`ro.*`、网络/vold 兼容等。

## Mali-G610 用户态

从现成 Android 13 镜像提取（版本 `g18p0-01eac0`，与 fnOS 的
`/lib/modules/.../rk_gpu/mali.ko` 匹配）：

```bash
# 在 fnOS 上
bash patches/aosp-mali/extract-from-image.sh /tmp/mali-stack.tgz
# 传到构建服务器后
cp -a mali /path/to/mali-overlay/mali
/path/to/apply-mali.sh /path/to/aosp /path/to/mali-overlay/mali
```

`apply-mali.sh` 会：

- 把 `libGLES_mali.so`、mapper 4.0 `-impl-bifrost`、AIDL allocator V1、
  `vulkan.rk3588.so` 放进 `vendor/redroid/mali/`；
- 在 `vendor/redroid/vendor.mk` 里 inherit `mali.mk`；
- 在 `device/redroid/redroid.prop` 里写入：
  ```
  ro.hardware.egl=mali
  ro.hardware.gralloc=redroid
  ro.hardware.vulkan=rk3588
  ```

`ro.*` 属性是只读的，写入 build.prop 后 `gpu_config.sh` 的 guest 模式
无法覆盖，因此控制台传 `androidboot.redroid_gpu_mode=mali` 即可。

## 编译

```bash
bash /path/to/build-aosp13.sh          # JOBS=32 默认
# 等价于 chroot /path/to/focal:
#   source build/envsetup.sh
#   lunch redroid_arm64-userdebug
#   m -j32
```

产物（增量重建约 2-3 分钟，含自动打 tar）：

```
out/target/product/redroid_arm64/system.img
out/target/product/redroid_arm64/vendor.img
/path/to/aosp-images/system-cur.tgz + vendor-cur.tgz   # 供 fnOS 导入
```

## 打包为 docker 镜像（关键：保留权限位）

```bash
# 构建服务器：挂载镜像并打 rootfs tar（分别打，fnOS 端再合并）
P=out/target/product/redroid_arm64
mkdir -p /tmp/pm/system /tmp/pm/vendor
sudo mount -o ro,loop $P/system.img /tmp/pm/system
sudo mount -o ro,loop $P/vendor.img /tmp/pm/vendor
# 注意：tar 必须保留 mode！曾丢 -x 位导致 init 起不了 logd/surfaceflinger
(cd /tmp/pm/system && sudo tar --xattrs -czf /path/to/aosp-images/system.tgz .)
(cd /tmp/pm/vendor && sudo tar --xattrs -czf /path/to/aosp-images/vendor.tgz .)
sudo umount /tmp/pm/system /tmp/pm/vendor

# fnOS：解包合并成一个 rootfs，再导入
mkdir -p work/rootfs && cd work/rootfs
tar --xattrs -xzf system.tgz
tar --xattrs -xzf vendor.tgz -C vendor 2>/dev/null || { mkdir -p vendor; tar --xattrs -xzf vendor.tgz -C vendor; }
chmod -R u+w . && chmod 755 system/bin/* system/xbin/* vendor/bin/* 2>/dev/null
tar --xattrs -cf ../all.tar .
sudo docker import -c 'ENTRYPOINT ["/init", "androidboot.hardware=redroid"]' ../all.tar redroid/redroid:13.0.0-sytyn
```

## 自含镜像的 6 个源码补丁（`folding-patch.py` 已自动做）

裸 AOSP + redroid 补丁直接出的镜像在 fnOS 上起不来，缺的东西都在
`patches/aosp-mali/folding-patch.py` 里折回源码树：

1. `device/redroid/redroid_arm64/BoardConfig.mk`
   `TARGET_BOARD_PLATFORM := rk3588` —— bifrost allocator 的
   `get_rk_board_platform()` 会 assert 崩溃。
2. 同文件 `BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true` ——
   注意必须放 **BoardConfig**（product makefile 是 node 导入，设了无效）。
3. `device/redroid/manifest.xml` —— mapper 声明 2.1+**4.0**。
4. `device/redroid/manifest_allocator.xml`（AIDL allocator，经
   `DEVICE_MANIFEST_FILE` 挂为 fragment）—— **路径必须写顶层相对路径**，
   该变量不被 product 配置展开；且 AIDL 项放主 manifest 会被
   `split_fqname_hierarchy` 剥掉 fqname，必须用 fragment。
5. mali.mk 追加 dlopen 依赖（libgpudataproducer、libbacktrace、
   libutilscallstack、libdmabufheap、libgralloctypes、mapper@4.0、
   common@1.2、arm.graphics-V3-ndk 64+32 位）与 `libdrm_stack.so`
   （SONAME=libdrm.so.2，mali.rc 开机 symlink 成 libdrm.so/.so.2）。
6. 容器蓝牙崩溃修复：redroid.mk 移除 `android.hardware.bluetooth@1.1`
   声明与 sim 服务（osi alarm.cc 在容器里 CHECK 失败，com.android.bluetooth
   无限重启）；`bluetooth.disabled=true` 进 redroid.prop。

## 验证 Mali（已实测通过）

```bash
sudo docker run -d --name t --privileged --device /dev/mali0 \
  -v /path/to/redroid-13m/data:/data -p 5599:5555 \
  redroid/redroid:13.0.0-sytyn \
  androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false ro.adb.secure=0

sudo docker exec t sh -c "getprop sys.boot_completed"   # 1
sudo docker exec t sh -c "getprop ro.hardware.egl"      # mali
sudo docker exec t sh -c "getprop sys.gmali.version"    # g18p0-01eac0-2
sudo docker exec t sh -c "dumpsys SurfaceFlinger | grep GLES"
# GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g18p0-01eac0...
```

注意 `androidboot.use_memfd=false`：mali 模式必须走 dma_heap/ion，
memfd 会让 bifrost gralloc 分配失败（控制台的 `buildCreateArgs` 已按
gpu 模式区分）。`dumpsys | grep` 报 "Broken pipe" 是 dumpsys 输出被提前
关闭的无害提示，不是错误。

## 最终交付状态（2026-12-04）

- 镜像 `redroid/redroid:13.0.0-sytyn`（1.67GB），boot_completed=1、
  crash buffer 0 条、QuickstepLauncher 获焦、Mali-G610 GLES3.2。
- 验证容器 `redroid-13aosp`（restart=unless-stopped，宿主 5557，
  数据 `/path/to/redroid-13m/dataAosp`）。
- 控制台实例 `android13aosp`（端口 5557，数据 `/data/android13aosp`）；
  与手工容器二选一：删 `redroid-13aosp` 后从控制台启动 `redroid-android13aosp`。
- 已知：无 WebView / 无 GApps；蓝牙服务已禁用（容器环境不兼容）。

## 已知事项

- **dma_heap 权限（2026-12-17 补丁）**：`ueventd` 默认把 `/dev/dma_heap/*` 建成 `0444/0600`，
  预编译 Mali allocator 需要读写打开；全新数据目录启动时 launcher/SystemUI 会以
  `Failed to set damage region ... EGL_BAD_ACCESS` 崩溃循环。`patches/aosp-mali/mali.rc`
  已对所有 `system/cma/*-uncached/*-dma32` 节点 `chmod 0666` + `chown system system`，
  `folding-patch.py` 的 `mali_rc()` 也会自动修正权限。
  `redroid/redroid:13.0.0-a-mali-fakewifi-bt` 已用新 `mali.rc` patch（镜像内容 `/vendor/etc/init/mali.rc`）；
  旧 A13 镜像若未重建，需更新该文件或启动后对 `/dev/dma_heap/*` chmod 0666。
- 为省流量没有引入 `webview.xml`：系统里没有 WebView prebuilt，
  WebView 类应用需要后续补 LineageOS 的 prebuilt（走代理可拉）。
- 这是 AOSP userdebug，不带 GApps；需要 GApps 可参考 MindTheGapps。
- 32 位 + 64 位（`redroid_arm64`），与现有控制台的 `zygote64_32` 一致。
