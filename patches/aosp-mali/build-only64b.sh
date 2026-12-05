#!/bin/bash
# arm64-only root: docker export exact base + docker cp system/vendor + strip 32-bit
set -e
W=/path/to/redroid-work
O=$W/ro64
rm -rf $O $W/base-exact.tar && mkdir -p $O
docker rm -f rdx >/dev/null 2>&1 || true
docker create --name rdx 052fa02c7df6 >/dev/null
docker export rdx > $W/base-exact.tar
docker rm rdx >/dev/null
tar -xf $W/base-exact.tar -C $O
SRC=dyt/redroid:13.0.0-arm64-fake-wifi
CID=$(docker create --entrypoint /bin/sh $SRC -c true)
rm -rf $O/system $O/vendor
docker cp $CID:/system $O/system
docker cp $CID:/vendor $O/vendor
docker rm $CID >/dev/null
echo copied
# strip 32-bit
rm -rf $O/system/lib $O/vendor/lib
find $O/system/apex -maxdepth 2 -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $O/system/framework/arm 2>/dev/null || true
# wifi scripts + supplicant rc + vintf manifest
cp /tmp/60-redroid-wifi.rc $O/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $O/vendor/bin/wificond-preload.sh; chmod 755 $O/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $O/vendor/etc/init/wifisupp-stub.rc
cp /tmp/vendor-manifest.xml $O/vendor/etc/vintf/manifest.xml
# sanity
ls $O/bin/sh $O/etc/passwd $O/system/bin/app_process64 $O/vendor/bin/hw/wifisupp-stub >/dev/null && echo assembled
test -e $O/system/lib && echo WARN-lib-still-there || echo lib32-gone
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
