#!/bin/bash
# ONLY64 root: start from the WORKING full root tree, strip 32-bit, re-import.
set -e
W=/path/to/redroid-work
O=$W/ro64
rm -rf $O
cp -a $W/root-lite $O          # verified-working tree (32-bit + wifi stubs)
# strip 32-bit
rm -rf $O/system/lib $O/vendor/lib $O/lib
find $O/system/apex -maxdepth 2 -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $O/system/framework/arm 2>/dev/null || true
# sanity
ls $O/bin/sh $O/etc/passwd $O/system/bin/app_process64 $O/system/bin/linker64 \
   $O/vendor/bin/hw/wifisupp-stub $O/system/bin/toybox >/dev/null && echo assembled
test -e $O/system/lib && echo WARN-lib || echo lib32-gone
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O
