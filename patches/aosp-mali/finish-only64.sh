#!/bin/bash
set -e
W=/path/to/redroid-work
O=$W/ro64
# /system is complete now (system/bin real); fix perms + materialize root /etc
chmod 755 $O/system
rm -rf $O/etc
cp -a $O/system/etc $O/etc
# strip 32-bit (only64)
rm -rf $O/system/lib $O/vendor/lib
find $O/system/apex -maxdepth 2 -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $O/system/framework/arm 2>/dev/null || true
# wifi scripts + supplicant rc + vintf manifest
cp /tmp/60-redroid-wifi.rc $O/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $O/vendor/bin/wificond-preload.sh; chmod 755 $O/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $O/vendor/etc/init/wifisupp-stub.rc
cp /tmp/vendor-manifest.xml $O/vendor/etc/vintf/manifest.xml
# sanity
find $O -maxdepth 1 -xtype l | head -3
ls $O/bin/sh $O/etc/passwd $O/system/bin/app_process64 $O/system/bin/linker64 $O/vendor/bin/hw/wifisupp-stub >/dev/null && echo assembled
test -e $O/system/lib && echo WARN-lib-still-there || echo lib32-gone
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O $W/base-exact.tar
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
