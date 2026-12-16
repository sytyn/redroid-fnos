#!/bin/bash
# Build and pack the Android 17 redroid_arm64 images.
#
# Usage: JOBS=32 bash build-aosp17.sh
#
# Requires:
#  - /path/to/aosp17 synced by sync-aosp17.sh
#  - /path/to/noble (Ubuntu 24.04) with AOSP build dependencies
#    (A17 prebuilts/clang need a newer glibc than the focal chroot)
set -e
set -o pipefail

SRC=/path/to/aosp17
R=/path/to/noble
JOBS=${JOBS:-32}

for m in proc sys dev dev/pts; do
  grep -q " $R/$m " /proc/mounts || mount --bind "/$m" "$R/$m"
done

if mountpoint -q "$R/src"; then
  cur=$(findmnt -n -o TARGET "$R/src" 2>/dev/null || true)
  umount "$R/src" 2>/dev/null || umount -l "$R/src"
fi
mkdir -p "$R/src"
mount --bind "$SRC" "$R/src"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ -f "$SCRIPT_DIR/patch-aosp17-tree.sh" ]; then
  bash "$SCRIPT_DIR/patch-aosp17-tree.sh" "$SRC"
fi
if [ -f "$SCRIPT_DIR/port-redroid-patches17.py" ]; then
  python3 "$SCRIPT_DIR/port-redroid-patches17.py" "$SRC"
fi
if [ -f "$SCRIPT_DIR/fix-noble-fallocate.sh" ]; then
  bash "$SCRIPT_DIR/fix-noble-fallocate.sh" "$R"
fi

chroot "$R" /bin/bash -lc \
  "cd /src && source build/envsetup.sh && lunch redroid_arm64-trunk_staging-userdebug && m -j$JOBS" \
  2>&1 | tee /path/to/build17.log

P=$SRC/out/target/product/redroid_arm64
FIRST_INIT=$(find "$SRC/out/soong/.intermediates/system/core/init/init_first_stage" -path '*/unstripped/init' -type f | head -1)
test -n "$FIRST_INIT"
rm -rf /tmp/pm17-init
mkdir -p /tmp/pm17-init
install -m 755 -o 0 -g 2000 "$FIRST_INIT" /tmp/pm17-init/init
mkdir -p /path/to/aosp-images17 /tmp/pm17-s /tmp/pm17-v
umount /tmp/pm17-s 2>/dev/null || true
umount /tmp/pm17-v 2>/dev/null || true
mount -o ro,loop "$P/system.img" /tmp/pm17-s
mount -o ro,loop "$P/vendor.img" /tmp/pm17-v
# AOSP 17 keeps first-stage init in the ramdisk; redroid containers have no
# ramdisk, so replace the ./init symlink in system-cur.tgz with the built
# init_first_stage binary (the second-stage binary stays /system/bin/init).
tar --xattrs --numeric-owner --anchored --exclude=./init -C /tmp/pm17-s -czf /path/to/aosp-images17/system-cur.tgz . -C /tmp/pm17-init init
tar --xattrs --numeric-owner -C /tmp/pm17-v -czf /path/to/aosp-images17/vendor-cur.tgz .
umount /tmp/pm17-s /tmp/pm17-v
echo "=== PACKED $(date -Is) ===" | tee -a /path/to/build17.log
