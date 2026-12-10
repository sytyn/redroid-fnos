#!/bin/bash
# Build and pack the Android 11 redroid_arm64 images.
# Usage: JOBS=32 bash build-aosp11.sh
set -e
set -o pipefail
SRC=/path/to/aosp11
R=/path/to/focal
JOBS=${JOBS:-32}

for m in proc sys dev dev/pts; do
  grep -q " $R/$m " /proc/mounts || mount --bind "/$m" "$R/$m"
done

# The same chroot is used for 11/12/13; remount /src to the 11 tree.
if mountpoint -q "$R/src"; then
  umount "$R/src" 2>/dev/null || umount -l "$R/src"
fi
mount --bind "$SRC" "$R/src"

chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && SKIP_ABI_CHECKS=true m -j$JOBS" \
  2>&1 | tee /path/to/build11.log

P=$SRC/out/target/product/redroid_arm64
mkdir -p /path/to/aosp-images11 /tmp/pm11-s /tmp/pm11-v
umount /tmp/pm11-s 2>/dev/null || true
umount /tmp/pm11-v 2>/dev/null || true
mount -o ro,loop "$P/system.img" /tmp/pm11-s
mount -o ro,loop "$P/vendor.img" /tmp/pm11-v
tar --xattrs -C /tmp/pm11-s -czf /path/to/aosp-images11/system-cur.tgz .
tar --xattrs -C /tmp/pm11-v -czf /path/to/aosp-images11/vendor-cur.tgz .
umount /tmp/pm11-s /tmp/pm11-v
echo "=== PACKED $(date -Is) ===" | tee -a /path/to/build11.log
