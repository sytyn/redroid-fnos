#!/bin/bash
# Build and pack the Android 10 redroid_arm64 images.
# Usage: JOBS=32 bash build-aosp10.sh
set -e
set -o pipefail
SRC=/path/to/aosp10
R=/path/to/focal
JOBS=${JOBS:-32}
P=$SRC/out/target/product/redroid_arm64

# Drop stale graphics HALs from earlier experiments so the prebuilt mapper4
# shim (and only it) is installed by mali10.mk.
rm -f "$P"/vendor/lib*/hw/gralloc.bifrost.so \
      "$P"/vendor/lib*/hw/android.hardware.graphics.mapper@4.0-impl*.so \
      "$P"/vendor/lib*/hw/android.hardware.graphics.allocator@4.0-impl*.so

for m in proc sys dev dev/pts; do
  grep -q " $R/$m " /proc/mounts || mount --bind "/$m" "$R/$m"
done

# The same chroot is used for 10/11/12/13; remount /src to the 10 tree.
if mountpoint -q "$R/src"; then
  umount "$R/src" 2>/dev/null || umount -l "$R/src"
fi
mount --bind "$SRC" "$R/src"

chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && SKIP_ABI_CHECKS=true m -j$JOBS" \
  2>&1 | tee /path/to/build10.log

mkdir -p /path/to/aosp-images10 /tmp/pm10-s /tmp/pm10-v

# Drop stale unrenamed A11 runtime libs left in the vendor staging by older
# experiments.  A10 vendor binaries must use the system A10 runtime via the
# sphal /system path; the GPU stack uses the _a11 copies.
for a in lib64 lib; do
  for f in libc++.so libbase.so libhidlbase.so libutils.so libcutils.so \
           libvndksupport.so libprocessgroup.so libcgrouprc.so \
           libdl_android.so libbinder.so libbinderthreadstate.so \
           libbinder_ndk.so libandroid_runtime_lazy.so liblog.so \
           libc++_shared.so; do
    rm -f "$P/vendor/$a/$f"
  done
done
# experimental 4.0 allocator service/libs are not part of the final stack
rm -f "$P/vendor/bin/hw/android.hardware.graphics.allocator@4.0-service" \
      "$P/vendor/etc/init/android.hardware.graphics.allocator@4.0-service.rc"
# the old A10 passthrough gatekeeper service is replaced by the software one
rm -f "$P/vendor/bin/hw/android.hardware.gatekeeper@1.0-service" \
      "$P/vendor/etc/init/android.hardware.gatekeeper@1.0-service.rc"
# stale A11 interface copies left by older experiments: the gralloc4
# interfaces must come from the VNDK (/system) so they are not double-loaded
# in the vendor default namespace and sphal.
rm -f "$P/vendor"/lib*/android.hardware.graphics.mapper@4.0.so \
      "$P/vendor"/lib*/android.hardware.graphics.allocator@4.0.so
rm -f "$P/vendor.img"
chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && SKIP_ABI_CHECKS=true m vendorimage -j$JOBS" \
  2>&1 | tee -a /path/to/build10.log

umount /tmp/pm10-s 2>/dev/null || true
umount /tmp/pm10-v 2>/dev/null || true
mount -o ro,loop "$P/system.img" /tmp/pm10-s
mount -o ro,loop "$P/vendor.img" /tmp/pm10-v
tar --xattrs -C /tmp/pm10-s -czf /path/to/aosp-images10/system-cur.tgz .
tar --xattrs -C /tmp/pm10-v -czf /path/to/aosp-images10/vendor-cur.tgz .
umount /tmp/pm10-s /tmp/pm10-v
echo "=== PACKED $(date -Is) ===" | tee -a /path/to/build10.log
