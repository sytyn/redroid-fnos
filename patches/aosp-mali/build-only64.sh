#!/bin/bash
# rebuild arm64-only root: base + v3 wifi bits + strip 32-bit (no dangling links)
set -e
W=/path/to/redroid-work
O=$W/ro64
rm -rf $O && mkdir -p $O
tar -xf $W/base-rootfs.tar -C $O
# build system content (32-bit included; stripped below)
tar -xf /tmp/system-cur.tgz -C $O 2>/dev/null || true
# root mirror dirs as real dirs (dereferenced copies)
for d in bin etc; do rm -rf $O/$d; done
tar -C $O -hcf - bin etc 2>/dev/null | tar -C $O -xf - 2>/dev/null || true
# materialize dangling root symlinks (from base) to real dirs to survive /system/lib removal
for d in lib lib64 sbin product system_ext; do
  [ -L $O/$d ] && { rm -f $O/$d; mkdir -p $O/$d; }
done
[ -L $O/odm ] && rm -f $O/odm
[ -L $O/apex ] && rm -f $O/apex
# init real file
[ -L $O/init ] && { rm -f $O/init; cp $O/system/bin/init $O/init; chmod 755 $O/init; }
# strip 32-bit (keep /lib64, /etc, /bin real dirs)
rm -rf $O/system/lib $O/system/apex/com.android.runtime/lib \
       $O/system/apex/com.android.i18n/lib $O/system/apex/com.android.art/lib \
       $O/system/apex/com.android.conscrypt/lib $O/system/apex/com.android.media/lib \
       $O/system/apex/com.android.tethering/lib $O/system/apex/com.android.btservices/lib \
       $O/system/apex/com.android.appsearch/lib $O/system/apex/com.android.uwb/lib \
       $O/system/apex/com.android.resolv/lib $O/system/apex/com.android.os.statsd/lib \
       $O/system/apex/com.android.vndk.current/lib 2>/dev/null || true
# vendor: from build + wifi scripts
rm -rf $O/vendor && mkdir -p $O/vendor
tar -xf /tmp/vendor-cur.tgz -C $O/vendor
rm -rf $O/vendor/lib
cp /tmp/60-redroid-wifi.rc $O/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $O/vendor/bin/wificond-preload.sh; chmod 755 $O/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $O/vendor/etc/init/wifisupp-stub.rc
cp $W/root-lite/vendor/bin/hw/wifisupp-stub $O/vendor/bin/hw/wifisupp-stub
cp /tmp/vendor-manifest.xml $O/vendor/etc/vintf/manifest.xml
# sanity: no dangling
find $O -maxdepth 1 -xtype l | head -3
ls $O/bin/sh $O/etc/passwd $O/init $O/system/bin/sh $O/system/bin/linker64 $O/system/bin/app_process64 $O/vendor/bin/hw/wifisupp-stub >/dev/null && echo assembled
# import
rm -f $W/new-rootfs.tar; tar -C $O -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $O
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
