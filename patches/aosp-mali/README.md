# AOSP 13 redroid 镜像（Mali-G610 硬件加速）

在 x86_64 构建服务器上交叉编译 redroid 的 Android 13 镜像（arm64），并把
RK3588 的 Mali-G610 用户态驱动打包进 vendor 分区，供 fnOS（FNOS_HOST）使用。

## 组成

| 文件 | 作用 |
|---|---|
| `extract-from-image.sh` | 从 `cnflysky/redroid-rk3588:lineage-20` 提取 Mali 用户态库 |
| `apply-mali.sh` | 把 Mali 库、HAL 和属性写入 AOSP 源码树 |
| `mali.mk` | `PRODUCT_COPY_FILES`，把库装到 `/vendor` |
| `mali.rc` | 放开 `/dev/mali0`、dma_heap，并给 allocator 服务加执行位 |

Mali 用户态库来自现成的 Android 13（LineageOS 20）镜像，版本
`g18p0-01eac0`，与 fnOS 内核的 `mali.ko`（CSF）匹配。库本身不放进 git，
构建前用脚本从镜像提取（约 70 MB）。

## 源码与构建（构建服务器 BUILD_HOST）

```bash
# 1. AOSP 13（redroid 使用的 tag）
repo init -u https://android.googlesource.com/platform/manifest \
    -b android-13.0.0_r82 --depth=1
# 2. redroid 的 local_manifests（device/vendor/hardware）
cp redroid.xml .repo/local_manifests/
repo sync -c -j8

# 3. redroid 补丁
/path/to/redroid-patches/apply-patch.sh /path/to/aosp android-13.0.0_r82

# 4. Mali 用户态
cp -a mali /path/to/mali-overlay/mali
/path/to/apply-mali.sh /path/to/aosp /path/to/mali-overlay/mali

# 5. 编译（Ubuntu 20.04 chroot，JDK 11）
cd /src
source build/envsetup.sh
lunch redroid_arm64-userdebug
m -j40
```

产物：`out/target/product/redroid_arm64/{system.img,vendor.img}`。

## 打成 docker 镜像

```bash
cd out/target/product/redroid_arm64
sudo mount system.img system -o ro
sudo mount vendor.img vendor -o ro
sudo tar --xattrs -c vendor -C system --exclude=./vendor . \
  | docker import -c 'ENTRYPOINT ["/init", "androidboot.hardware=redroid"]' - redroid/redroid:13.0.0-mali
sudo umount system vendor
```

运行时不需要额外传 `androidboot.redroid_gpu_mode`：镜像里已把
`ro.hardware.egl` 固定为 `mali`，`gpu_config.sh` 的 guest 模式无法覆盖只读属性。

## 关键点

- `ro.hardware.egl=mali` 必须在 build.prop 里，SurfaceFlinger 启动前生效。
- AIDL allocator V1 服务（Rockchip `-bifrost`）与 redroid 自带的 HIDL 2.0
  allocator 并存；Android 13 会优先使用 AIDL V1。
- mapper 4.0 impl 同时安装为 `-bifrost` / `-redroid` / `-default`，避免
  `ro.hardware.gralloc=redroid` 时找不到实现。
- fnOS 内核需要 `mali_csffw.bin` 和 `/dev/mali0`（已有）。
- `/vendor/etc/init/mali.rc` 必须把 `/dev/dma_heap/{system,cma,cma-uncached,system-uncached,system-dma32,system-uncached-dma32}`
  设成 `0666` 并 `chown system system`；否则全新 data 启动后 HWUI 报 `EGL_BAD_ACCESS` 崩溃循环。
  `folding-patch.py` 会自动补/改（2026-12-17）。

## 假蓝牙 + WiFi 自动启用（2026-12-05）

```text
fakebt/
  Android.bp            # libbt-vendor-fake -> 安装为 libbt-vendor.so
  fake_bt_vendor.cpp    # socketpair 用户态 HCI 控制器
  bdaddr.txt            # /vendor/etc/bluetooth/bdaddr.txt
wifi-autoenable.sh      # boot_completed 后自动 cmd wifi set-wifi-enabled enabled
apply-fakebt.sh         # 幂等应用：复制 overlay、改 makefiles/prop、打 Bluetooth RT 补丁
```

`apply-fakebt.sh` 还会：

- 把 `android.hardware.bluetooth@1.1-service` 和 `libbt-vendor-fake` 加入
  `PRODUCT_PACKAGES`；
- 给 `device/redroid/redroid.mk` 加 `android.hardware.bluetooth@1.1.xml`；
- 在 `redroid.prop` 写 `ro.bt.bdaddr_path`，注释 `bluetooth.disabled`；
- 在 `60-redroid-wifi.rc` 里加 `wifi-autoenable` 服务；
- 给 `alarm.cc` 加 RT timer 回退，把 `btu_task.cc` /
  `btif_a2dp_source.cc` 的 `SCHED_FIFO` 失败从 fatal 降为 error。

实测：`State: ON`、`Address: 01:00:00:00:00:02`、
`Name: redroid13_arm64`、crash buffer 0；WiFi 冷启动自动启用。
