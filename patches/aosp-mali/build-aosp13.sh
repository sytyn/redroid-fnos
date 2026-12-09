#!/bin/bash
# Build and repack (tar with xattrs) the Android 13 redroid_arm64 images.
# Usage: JOBS=32 bash build-aosp13.sh
set -e
SRC=/path/to/aosp
R=/path/to/focal
JOBS=${JOBS:-32}

for m in proc sys dev dev/pts; do
  grep -q " $R/$m " /proc/mounts || mount --bind "/$m" "$R/$m"
done

# The same chroot is used for all Android branches; always remount /src to
# the tree we are building, otherwise a leftover bind from another branch is
# silently used.
if mountpoint -q "$R/src"; then
  umount "$R/src" 2>/dev/null || umount -l "$R/src"
fi
mount --bind "$SRC" "$R/src"

chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && m -j$JOBS" \
  2>&1 | tee /path/to/build.log

P=$SRC/out/target/product/redroid_arm64
mkdir -p /path/to/aosp-images /tmp/pm-s /tmp/pm-v
umount /tmp/pm-s 2>/dev/null || true
umount /tmp/pm-v 2>/dev/null || true
mount -o ro,loop "$P/system.img" /tmp/pm-s
mount -o ro,loop "$P/vendor.img" /tmp/pm-v
tar --xattrs -C /tmp/pm-s -czf /path/to/aosp-images/system-cur.tgz .
tar --xattrs -C /tmp/pm-v -czf /path/to/aosp-images/vendor-cur.tgz .
umount /tmp/pm-s /tmp/pm-v
echo "=== PACKED $(date -Is) ===" | tee -a /path/to/build.log
