#!/bin/bash
# arm64-only root: docker export + docker cp + FIX absolute 0-byte symlinks (root-level!)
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
chmod 755 $O/system
# *** the decisive fix: docker export -> tar writes all symlinks as 0-byte ABSOLUTE;
# inside the container root /system/... does not exist, so rewrite to relative
for d in bin etc sbin product system_ext odm; do
  [ -e $O/$d ] || [ -L $O/$d ] || continue
  rm -rf $O/$d
  case $d in
    product|system_ext) mkdir -p $O/$d ;;  # real dirs (system twins live inside /system)
    *) [ -d $O/system/$d ] && cp -a $O/system/$d $O/$d ;;
  esac
done
[ -L $O/odm ] && rm -f $O/odm
[ -L $O/init ] && rm -f $O/init
[ -f $O/system/bin/init ] && cp $O/system/bin/init $O/init && chmod 755 $O/init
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
find $O -maxdepth 1 -xtype l | head -5
ls $O/bin/sh $O/etc/passwd $O/system/bin/app_process64 $O/system/bin/linker64 $O/vendor/bin/hw/wifisupp-stub $O/init >/dev/null && echo assembled
test -e $O/system/lib && echo WARN-lib-still-there || echo lib32-gone
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O $W/base-exact.tar
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
