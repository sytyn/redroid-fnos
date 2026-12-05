# Android 13 + Mali 加速编译方案（RK3588 / fnOS）

> 目的：把 README、`docs/08-aosp-build.md`、`patches/aosp-mali/` 里分散的记录收敛成
> 一条可执行、可回退的路线。
>
> 结论：**优先走已实测通过的 A 路线**（AOSP 13 r82 + redroid 补丁 + cnflysky
> lineage-20 的 Mali 用户态 + `folding-patch.py`）。工作树里基于 RK3588 厂商
> 树 g12（`gralloc.mali.so` / `libmali.so`）的 B 路线属于并行分支，**不要和 A
> 路线的文件混用**，否则 VINTF、dlopen 依赖、gralloc 实现会互相打架。

## 1. 目标与验收标准

| 项 | 通过标准 |
|---|---|
| 启动 | `getprop sys.boot_completed` = `1` |
| GPU | `getprop ro.hardware.egl` = `mali` |
| Mali 版本 | `getprop sys.gmali.version` 有值（已验证 `g18p0-01eac0-2`） |
| 渲染 | `dumpsys SurfaceFlinger \| grep GLES` → `ARM, Mali-G610, OpenGL ES 3.2` |
| 稳定性 | `logcat -b crash` 空；桌面能获焦，不无限重启 |
| 内存 | 启动参数 `androidboot.use_memfd=false`（Mali 必须走 dma_heap） |
| 可选 | 32 位兼容、GApps、假 WiFi/GNSS/BLE/蜂窝 |

## 2. 两条路线怎么选

| | A 路线（推荐，已验证） | B 路线（工作树当前方向） |
|---|---|---|
| Mali 来源 | `cnflysky/redroid-rk3588:lineage-20` 的 bifrost 用户态 | 厂商树 `user@VENDOR_BUILD_HOST:/path/to/redroid-rk3588/13.0/g12` |
| 典型文件 | `mapper@4.0-impl-bifrost`、`allocator-V1-bifrost`、`vulkan.rk3588.so` | `gralloc.mali.so`、`memtrack.mali.so`、`bin/hw/gralloc.mali`、`libmali.so` |
| 构建脚本 | `apply-mali.sh` + `folding-patch.py` | 需要按 g12 树补 `mali.mk` / VINTF / 依赖 |
| 状态 | `redroid/redroid:13.0.0-sytyn` 已跑通 | 工作树 `mali.mk` 已改写，但与 `folding-patch.py` 不是同一代 |
| 适用 | 现在就要出可启动镜像 | 想用厂商新 HAL/新 Mali 时再推进 |

> ⚠️ 仓库当前**同时存在两代 `mali.mk`**：`git HEAD` 是 A 路线（bifrost），工作树
> 是 B 路线（gralloc.mali）。`folding-patch.py` 的 `mali_mk()` 只认 A 路线的
> `libgralloc_priv_omx.so` 和“没有 `MALI_DEPS`”这两个前提，所以：
> - 走 A：以 `git show HEAD:patches/aosp-mali/mali.mk` 为准；
> - 走 B：不要直接跑 `folding-patch.py` 的 `mali_mk()`，先把依赖和 VINTF 手工补齐。

## 3. 构建环境

| 项 | 值 |
|---|---|
| 构建机 | `user@BUILD_HOST`，Ubuntu 24.04，48 核 / 62 GB，`/data` 1.8T |
| chroot | `/path/to/focal`（Ubuntu 20.04 + JDK 11） |
| 源码根 | `/path/to/aosp` |
| 源码 tag | `android-13.0.0_r82`（redroid 13 对应） |
| 产物 | `out/target/product/redroid_arm64/{system.img,vendor.img}` |
| 目标机 | fnOS `FNOS_HOST`，RK3588 / Mali-G610，内核 `6.18.18.c1276-trim` |
| 目标机驱动 | `mali.ko`（CSF）、`/dev/mali0`、`/dev/dma_heap/{system,cma,cma-uncached}` |

构建机不能直连 GitHub / googlesource 时，用 USTC 镜像 + 本机 Clash 反向隧道：

```bash
# Windows 侧保持进程
ssh -N -R 17890:127.0.0.1:17890 user@BUILD_HOST

# 构建机侧
git config --global http.proxy http://127.0.0.1:17890
git config --global https.proxy http://127.0.0.1:17890
git config --global url."https://android.googlesource.com/".insteadOf \
  "https://mirrors.ustc.edu.cn/aosp/"
```

## 4. 源码与 redroid 补丁（A 路线）

```bash
mkdir -p /path/to/aosp && cd /path/to/aosp
export REPO_URL=file:///path/to/redroid-mirror/git-repo
repo init -u https://mirrors.ustc.edu.cn/aosp/platform/manifest \
  -b android-13.0.0_r82 --depth=1 --repo-rev=stable
cp <repo>/patches/aosp-mali/local_manifests.xml .repo/local_manifests/redroid.xml
repo sync -c -j12 --no-tags --no-clone-bundle

# redroid 的 booting / seccomp / selinux / cmdline 补丁
/path/to/redroid-patches/apply-patch.sh /path/to/aosp android-13.0.0_r82
```

`local_manifests.xml` 做两件事：

1. 加入 `device/redroid`、`device/redroid-prebuilts`、`vendor/redroid`、
   `hardware/redroid/{c2,omx}`；
2. 移除 kernel / Pixel / Cuttlefish 等用不到的大项目（约省 15 GB）。

## 5. Mali 用户态（A 路线）

### 5.1 提取（在 arm64 的 fnOS 或任意 arm64 Docker 主机上）

```bash
bash <repo>/patches/aosp-mali/extract-from-image.sh /tmp/mali-stack.tgz
sha256sum /tmp/mali-stack.tgz
```

提取脚本以 `cnflysky/redroid-rk3588:lineage-20` 为源，目标版本
`g18p0-01eac0`，必须和 fnOS 内核的 `mali.ko` 匹配。

> 检查点：脚本里的文件清单必须覆盖 `mali.mk` 的 `MALI_FILES` / `MALI_DEPS`。
> 缺文件的表现是镜像能起但 `libGLES_mali.so` dlopen 失败，或 gralloc 分配直接失败。
> 建议在构建前跑一次“清单对比”，不要默认脚本是最新的。

### 5.2 组装 overlay（构建机）

```bash
mkdir -p /path/to/mali-overlay/mali
tar -xzf /tmp/mali-stack.tgz -C /path/to/mali-overlay/mali

# overlay 里还必须带 mali.mk / mali.rc。
# 注意：A 路线要用 git HEAD 的版本；工作树当前是 B 路线，不要直接 cp。
git -C <repo> show HEAD:patches/aosp-mali/mali.mk > /path/to/mali-overlay/mali/mali.mk
git -C <repo> show HEAD:patches/aosp-mali/mali.rc > /path/to/mali-overlay/mali/mali.rc
```

### 5.3 应用 + 折回源码补丁

```bash
/path/to/apply-mali.sh /path/to/aosp /path/to/mali-overlay/mali
# 等价于：
#   cp -a overlay/mali -> vendor/redroid/mali
#   python3 patches/aosp-mali/folding-patch.py /path/to/aosp
```

`folding-patch.py` 会做以下几类事，少一项都可能起不来：

| # | 位置 | 改动 | 作用 |
|---|---|---|---|
| 1 | `device/redroid/redroid_arm64/BoardConfig.mk` | `TARGET_BOARD_PLATFORM := rk3588` | bifrost allocator 的 `get_rk_board_platform()` 会 assert |
| 2 | 同上文件 | `BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true` | **必须放 BoardConfig**，放 product makefile 无效 |
| 3 | `device/redroid/manifest.xml` | mapper 声明 2.1 + **4.0** | SurfaceFlinger 找 `IMapper@4.0` |
| 4 | `device/redroid/manifest_allocator.xml` | AIDL allocator fragment，`DEVICE_MANIFEST_FILE` 用**顶层相对路径** | AIDL 项放主 manifest 会被剥 fqname |
| 5 | `vendor/redroid/mali/mali.mk` | 追加 `libgpudataproducer`、VNDK/dlopen 依赖、`libdrm_stack.so` | 预编译栈运行时需要，且 ABI 要对齐 r33 |
| 6 | `device/redroid/redroid.prop` | `ro.board.platform=rk3588` | 厂商库按板级判断 |
| 7 | `vendor/redroid/vendor.mk` | 修正 `PRODUCT_COPY_FILES` 续行 | 否则 inherit 不生效 |

额外注意：

- `mali.rc` 在 `early-init` 建 `libdrm_stack.so` → `libdrm.so` / `libdrm.so.2`
  的 symlink，并放开 `/dev/mali0`、`/dev/dma_heap/*` 权限；
- allocator 有两种接法：
  - **A 路线（git HEAD）**：直接拷 overlay 里的预编译
    `bin/hw/android.hardware.graphics.allocator-V1-service` + 对应 `.rc`；
  - **B 路线（工作树）**：`PRODUCT_PACKAGES += android.hardware.graphics.allocator-V1-service`
    用源码内编译的 AIDL allocator。
  两条路线都通过 AIDL allocator fragment 注册，避免和 redroid 自带 HIDL
  allocator 抢实例；
- `deps.mk` 是“用同 tag 源码编译 VNDK 依赖”的可选方案；A 路线默认是从
  lineage-20 overlay 拷 ABI 匹配的预编译库，两种方式不要重复拷同一 SONAME；
- 32 位：`redroid_arm64` 默认带 32 位运行时；只做 64 位时再走瘦身脚本。

### 5.4 B 路线（g12 厂商树）补充

如果要用工作树当前的 `gralloc.mali.so` / `libmali.so`：

1. 以 `user@VENDOR_BUILD_HOST:/path/to/redroid-rk3588/13.0/g12` 的 `vendor/redroid/mali`
   为准，整目录同步到构建机 `/path/to/aosp/vendor/redroid/mali`；
2. 保留 `gralloc.mali`、`memtrack.mali`、AIDL allocator V1 服务，并确认
   `ro.hardware.gralloc=redroid` 时能找到实现；
3. 重新核对 VINTF（mapper 4.0 + AIDL allocator fragment）；
4. 不要直接复用 A 路线的 `folding-patch.py mali_mk()`，它的文件名假设是
   `libgralloc_priv_omx.so`，对 B 路线不成立；
5. 验证点同 A 路线，重点看 `logcat` 里 gralloc/ion/dma_heap 的错误。

## 6. 编译

```bash
bash /path/to/build-aosp13.sh        # 默认 JOBS=32
# 等价：
chroot /path/to/focal
cd /src
source build/envsetup.sh
lunch redroid_arm64-userdebug
m -j32
```

增量重建约 2–3 分钟（不含首次全量）。产物：

```
out/target/product/redroid_arm64/system.img
out/target/product/redroid_arm64/vendor.img
/path/to/aosp-images/system-cur.tgz
/path/to/aosp-images/vendor-cur.tgz
```

## 7. 打包成 Docker 镜像

关键：**tar 必须保留 mode / xattrs**，否则 `init` 起不了 logd/surfaceflinger。

### 7.1 构建机打 tar

```bash
P=out/target/product/redroid_arm64
mkdir -p /tmp/pm/system /tmp/pm/vendor
sudo mount -o ro,loop $P/system.img /tmp/pm/system
sudo mount -o ro,loop $P/vendor.img /tmp/pm/vendor
(cd /tmp/pm/system && sudo tar --xattrs -czf /path/to/aosp-images/system-cur.tgz .)
(cd /tmp/pm/vendor && sudo tar --xattrs -czf /path/to/aosp-images/vendor-cur.tgz .)
sudo umount /tmp/pm/system /tmp/pm/vendor
```

### 7.2 fnOS 合并导入

简单路线（`system-cur.tgz` 已是完整根文件系统）：

```bash
mkdir -p /path/to/redroid-work/rootfs && cd /path/to/redroid-work/rootfs
tar --xattrs -xzf /tmp/system-cur.tgz
mkdir -p vendor && tar --xattrs -xzf /tmp/vendor-cur.tgz -C vendor
chmod -R u+w .
chmod 755 system/bin/* system/xbin/* vendor/bin/* 2>/dev/null || true
tar --xattrs -cf ../all.tar .
sudo docker import \
  -c 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' \
  ../all.tar redroid/redroid:13.0.0-sytyn
```

稳健路线（基础镜像根层有 `/bin /etc /lib /lib64 /sbin /product` 指向 `/system`
的符号链接时）：用 `patches/aosp-mali/rebuild-root.sh`，先解 `base-rootfs.tar`
再叠 `system/vendor`，不要直接叠在符号链接上。

GApps 版额外注意：tar 可能丢硬链接内容（APK 变 0 字节），用
`gapps-assemble2.sh` 的 `docker import tgz + docker cp` 方式。

## 8. 运行与验证

```bash
# 镜像 tag 换成自己的产物
sudo docker run -d --name redroid-test --privileged \
  --device /dev/mali0:/dev/mali0 \
  -v /path/to/redroid-13m/dataXX:/data -p 5599:5555 \
  redroid/redroid:13.0.0-sytyn \
  androidboot.hardware=redroid \
  androidboot.redroid_gpu_mode=mali \
  androidboot.use_memfd=false \
  ro.adb.secure=0

sudo docker exec redroid-test sh -c 'getprop sys.boot_completed'   # 1
sudo docker exec redroid-test sh -c 'getprop ro.hardware.egl'      # mali
sudo docker exec redroid-test sh -c 'getprop sys.gmali.version'    # g18p0-...
sudo docker exec redroid-test sh -c 'dumpsys SurfaceFlinger | grep GLES'
# GLES: ARM, Mali-G610, OpenGL ES 3.2 v1.g18p0-01eac0...
```

要点：

- `androidboot.use_memfd=false` 是 Mali 的硬要求；`true` 会让 bifrost gralloc
  分配失败。
- `androidboot.redroid_gpu_mode=mali` 只是启动选择；`ro.hardware.egl=mali` 已
  写进 build.prop，不受 guest 模式覆盖。
- 控制台侧 `console/index.js` 已按 `gpu === 'mali'` 自动加 `/dev/mali0` 并把
  `use_memfd` 设为 `false`。

## 9. 常见故障对照

| 现象 | 原因 | 处理 |
|---|---|---|
| SurfaceFlinger 崩 / 黑屏 | `use_memfd=true` 或 dma_heap 不可用 | 改 `false`；检查 `/dev/dma_heap/*` |
| `get_rk_board_platform` assert | 没设 `TARGET_BOARD_PLATFORM` | BoardConfig 加 `rk3588` |
| ELF prebuilt 拷贝报错 | 开关放错文件 | 放 `BoardConfig.mk` |
| 找不到 `IMapper@4.0` | VINTF 只声明 2.1 | 加 `<version>4.0</version>` |
| 找不到 AIDL allocator | fragment 路径被展开 / 放主 manifest | 顶层相对路径 + 独立 fragment |
| `dlopen` 失败 | 缺 VNDK/平台库 | 补 `MALI_DEPS`，用同 tag 源码编译 |
| `libdrm.so.2` 找不到 | 预编译栈 SONAME 与 AOSP libdrm 不一致 | `libdrm_stack.so` + `mali.rc` symlink |
| init/logd 起不来 | tar 丢执行位 | `--xattrs`、`chmod 755` |
| 蓝牙无限重启 | 容器里 `osi alarm.cc` CHECK 失败 | 移除 bluetooth sim 声明，`bluetooth.disabled=true` |
| 断言/崩溃只在容器出现 | 厂商库依赖宿主机内核/驱动 | 先确认 `mali.ko` 版本与用户态匹配 |

## 10. 当前待办与风险

1. **统一 `mali.mk` 代际**：工作树 B 路线与 `folding-patch.py` / `extract-from-image.sh`
   不匹配，建议开分支固定，避免下次构建“文件在、依赖没加”。
2. **补齐提取清单**：`extract-from-image.sh` 的文件列表要覆盖 `mali.mk` 全部
   预编译文件，构建前自动 diff 一次。
3. **构建脚本入仓**：`/path/to/build-aosp13.sh` 目前只在构建机，建议把关键逻辑
   （打 tar、PACKED 标记）也放进 `patches/aosp-mali/`。
4. **WebView / GApps**：A 路线无 WebView；需要 WebView 时补 LineageOS prebuilt。
5. **32 位 / GApps 变体**：主线先保证 64 位可启动，再叠 32 位运行时和
   MindTheGapps（13 用 `tau` 分支）。
6. **不要提交 Mali 二进制**：约 70 MB，保持“构建前从镜像提取”的方式。

## 11. 本次实际产出（2026-12-05）

| 项 | 值 |
|---|---|
| 镜像 | `redroid/redroid:13.0.0-a-mali-fakewifi`（WiFi）<br>`redroid/redroid:13.0.0-a-mali-fakewifi-bt`（WiFi + BT） |
| 大小 | 1.68 GB |
| 类型 | 32/64 位，非 GApps |
| 构建 | AOSP 13 r82 + redroid 补丁 + A 路线 Mali + 假 WiFi + 假蓝牙 |
| 构建机产物 | `/path/to/aosp-images/{system,vendor}-cur.tgz`（557M / 125M） |
| 旧 GApps tar | `/path/to/aosp-images/{system,vendor}-gapps-20261204.tgz` |
| 验证 | `boot=1`；`GLES: ARM, Mali-G610, OpenGL ES 3.2`；`sys.gmali.version=g18p0-01eac0-2`；WiFi 自动启用；蓝牙 `State: ON`；crash buffer 0 |

### 假蓝牙实现

- `android.hardware.bluetooth@1.1-service` + VINTF 1.1；
- `vendor/redroid/mali/fakebt/fake_bt_vendor.cpp` 以 `socketpair` 模拟 HCI 控制器，
  不依赖 `/dev/vhci`、内核 Bluetooth 或真实 UART；
- 覆盖 Reset / Read Version / Supported Commands / Features / Buffer Size /
  BD_ADDR / Local Name / LE 能力等命令；LE 扫描返回假 `FakeBT` 广播，
  BR/EDR Inquiry 返回假设备；
- 容器补丁：`alarm.cc` 的 RT timer 回退、`btu_task.cc` /
  `btif_a2dp_source.cc` 的 `SCHED_FIFO` 失败降级；
- 一键应用：`patches/aosp-mali/apply-fakebt.sh`（幂等）。

验证结果：

```text
State: ON
Address: 01:00:00:00:00:02
Name: redroid13_arm64
crash buffer: 0 lines
```

WiFi 现在由 `60-redroid-wifi.rc` 在 boot_completed 后调用
`wifi-autoenable.sh` 自动启用；宿主机 wlan0 仍需移入容器 netns（见第 8 节）。
构建时临时注释了 `device/redroid/redroid_arm64/device.mk` 的 GApps inherit，
构建完成后已恢复；要出 GApps 版再打开并重建即可。

## 12. 参考入口

- `docs/08-aosp-build.md`：A 路线详细 runbook 与 6 个源码补丁。
- `patches/aosp-mali/README.md`：overlay 组成、提取/应用步骤。
- `patches/aosp-mali/folding-patch.py`：源码折回补丁的唯一事实来源。
- `patches/aosp-mali/{rebuild-root,assemble-final,gapps-assemble2}.sh`：打包/合并。
- `scripts/repack-redroid13.sh`：从 system/vendor tar 直接重打包并导入。
- `README.md`：当前 dyt 镜像、假外设栈和构建机地址。
