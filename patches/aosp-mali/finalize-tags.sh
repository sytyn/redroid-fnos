#!/bin/bash
# 1) restore 32-bit libs into $W/root-lite (the 32-bit-compat base)
# 2) import final 3 tags with --platform linux/arm64
set -e
W=/path/to/redroid-work
R=$W/root-lite
mkdir -p $R/system/lib $R/system/lib64 $R/system/bin
tar -xf /tmp/system-cur.tgz -C $R/system --wildcards './system/lib/*' 2>/dev/null || \
  tar -C /tmp --no-same-owner -xf /tmp/system-cur.tgz ./system/lib
tar -xf /tmp/vendor-cur.tgz -C $R/vendor --wildcards './lib/*' 2>/dev/null || true
ls $R/system/lib/libc.so >/dev/null && echo libs32-restored
tar -tf /tmp/system-cur.tgz | grep -cE "^./system/lib/" | head -1

# 32bit-compat full image
rm -f $W/new-rootfs.tar; tar -C $R -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi | tail -1
echo tag2-ok

# 64-only image = same tree minus 32-bit libs (rebuild a copy)
O=$W/root-only64
rm -rf $O && cp -a $R $O
rm -rf $O/system/lib $O/vendor/lib
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O
echo tag1-ok

# gapps image: re-import current root tree (it already carries 32-bit + gapps)
G=$W/root
ls $G/system/product/priv-app/GmsCore/GmsCore.apk >/dev/null && echo gapps-tree-present
rm -f $W/new-rootfs.tar; tar -C $G -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-gapps >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-gapps | tail -1
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep fake-wifi
