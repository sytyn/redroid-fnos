#!/bin/bash
# Build and pack the Android 12 redroid_arm64 images.
# Usage: JOBS=32 bash build-aosp12.sh
set -e
SRC=/path/to/aosp12
R=/path/to/focal
JOBS=${JOBS:-32}

for m in proc sys dev dev/pts; do
  grep -q " $R/$m " /proc/mounts || mount --bind "/$m" "$R/$m"
done

# The same chroot is used for 13 and 12; remount /src to the 12 tree.
if mountpoint -q "$R/src"; then
  umount "$R/src" 2>/dev/null || umount -l "$R/src"
fi
mount --bind "$SRC" "$R/src"

chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && m -j$JOBS" \
  2>&1 | tee /path/to/build12.log

P=$SRC/out/target/product/redroid_arm64
mkdir -p /path/to/aosp-images12 /tmp/pm12-s /tmp/pm12-v
umount /tmp/pm12-s 2>/dev/null || true
umount /tmp/pm12-v 2>/dev/null || true
mount -o ro,loop "$P/system.img" /tmp/pm12-s
mount -o ro,loop "$P/vendor.img" /tmp/pm12-v
tar --xattrs -C /tmp/pm12-s -czf /path/to/aosp-images12/system-cur.tgz .
tar --xattrs -C /tmp/pm12-v -czf /path/to/aosp-images12/vendor-cur.tgz .
umount /tmp/pm12-s /tmp/pm12-v
echo "=== PACKED $(date -Is) ===" | tee -a /path/to/build12.log
