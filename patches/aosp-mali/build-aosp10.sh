#!/bin/bash
# Build and pack the Android 10 redroid_arm64 images.
# Usage: JOBS=32 bash build-aosp10.sh
set -e
set -o pipefail
SRC=/path/to/aosp10
R=/path/to/focal
JOBS=${JOBS:-32}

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

P=$SRC/out/target/product/redroid_arm64
mkdir -p /path/to/aosp-images10 /tmp/pm10-s /tmp/pm10-v

# PRODUCT_PACKAGES installs only the system variants of the gralloc4
# interface libs and libbinder_ndk.  The prebuilt Mali stack runs in the
# vendor namespace, so put the A10-built copies there too and regenerate
# vendor.img from the staging directory.
for a in lib64 lib; do
  for f in android.hardware.graphics.mapper@4.0.so \
           android.hardware.graphics.allocator@4.0.so \
           libbinder_ndk.so \
           libbinder.so \
           libbinderthreadstate.so \
           libandroid_runtime_lazy.so; do
    [ -f "$P/system/$a/$f" ] && cp -f "$P/system/$a/$f" "$P/vendor/$a/$f"
  done
done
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
