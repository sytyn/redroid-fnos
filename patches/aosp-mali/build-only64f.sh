#!/bin/bash
# ONLY64 + 32bit tags from ONE export-tree; fix dangling root links after 32-bit strip.
set -e
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -C $REF -xf -
docker rm $CID >/dev/null
ls $REF/system/bin/sh $REF/system/bin/toybox $REF/system/bin/init >/dev/null && echo tree-ok

# --- ONLY64: strip 32-bit, then REPAIR root links that pointed at removed trees
rm -rf $REF/system/lib $REF/vendor/lib
find $REF/system/apex -maxdepth 2 -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $REF/system/framework/arm
[ -L $REF/lib ] && { rm -f $REF/lib; cp -a $REF/system/lib64 $REF/lib; }   # /lib was -> /system/lib
# /etc /bin /sbin may be links -> system twins (system/etc, system/bin still exist; fine)
ls $REF/system/bin/sh $REF/system/bin/linker64 $REF/system/bin/app_process64 \
   $REF/system/etc/passwd $REF/vendor/bin/hw/wifisupp-stub $REF/system/bin/init >/dev/null && echo stripped-ok
rm -f $W/new-rootfs.tar; tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $REF
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
