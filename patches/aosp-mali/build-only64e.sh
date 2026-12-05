#!/bin/bash
# ONLY64: take the exact WORKING v3 rootfs (docker export), strip 32-bit, import.
# Also re-derive the 32-bit tag from the SAME export so both share one lineage.
set -e
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -C $REF -xf -
docker rm $CID >/dev/null
echo "tree top: $(ls $REF | wc -l) entries; bin-sh=$(stat -c %s $REF/bin/sh 2>/dev/null)"

# --- 32-bit compat tag (re-import exact tree = current behavior, stable lineage)
rm -f $W/new-rootfs.tar; tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi | tail -1

# --- only64 tag: strip 32-bit in the same tree
rm -rf $REF/system/lib $REF/vendor/lib
find $REF/system/apex -maxdepth 2 -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $REF/system/framework/arm
ls $REF/bin/sh $REF/system/bin/linker64 $REF/system/bin/app_process64 $REF/vendor/bin/hw/wifisupp-stub >/dev/null && echo stripped-ok
test -e $REF/system/lib && echo WARN || echo lib32-gone
rm -f $W/new-rootfs.tar; tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $REF
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep -E "fake-wifi"
