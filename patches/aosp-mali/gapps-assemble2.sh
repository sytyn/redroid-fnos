#!/bin/bash
# assemble gapps root: system layer from build image via docker cp (exact links)
set -e
W=/path/to/redroid-work
R=$W/rg
rm -rf $R && mkdir -p $R

# base skeleton
tar -xf $W/base-rootfs.tar -C $R

# build system: extract from gapps system tgz via docker (preserves all symlink types)
docker import --platform linux/arm64 /tmp/gapps-system.tgz tmp-gsys:1 2>/dev/null | tail -1
docker rm -f rdg >/dev/null 2>&1 || true
docker create --name rdg --entrypoint /bin/sh tmp-gsys:1 >/dev/null
docker cp rdg:/system $R/system
docker cp rdg:/product $R/product.build 2>/dev/null || true
docker cp rdg:/system_ext $R/system_ext.build 2>/dev/null || true
docker cp rdg:/apex $R/apex.b 2>/dev/null || true
docker rm rdg >/dev/null 2>&1
docker rmi tmp-gsys:1 >/dev/null 2>&1 || true
echo "system copied: $(find $R/system -maxdepth 1 | wc -l) top dirs; vendor link: $(readlink $R/system/vendor)"

# root bin/etc from system (dereferenced copies to survive without bind mounts)
rm -rf $R/bin $R/etc
cp -a $R/system/bin $R/bin
cp -a $R/system/etc $R/etc

# root /apex: flat content of system/apex
rm -rf $R/apex
cp -a $R/system/apex $R/apex

# init real file
rm -f $R/init
cp $R/system/bin/init $R/init; chmod 755 $R/init

# init.environ.rc correct
tar -xf $W/base-rootfs.tar -O ./init.environ.rc > $R/init.environ.rc
chmod 644 $R/init.environ.rc

# vendor from gapps build tgz
tar -xf /tmp/gapps-vendor.tgz -C $R/vendor

# fake-wifi scripts + supplicant + vintf
cp /tmp/60-redroid-wifi.rc $R/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $R/vendor/bin/wificond-preload.sh; chmod 755 $R/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $R/vendor/etc/init/wifisupp-stub.rc
cp $W/root-lite/vendor/bin/hw/wifisupp-stub $R/vendor/bin/hw/wifisupp-stub
cp /tmp/vendor-manifest.xml $R/vendor/etc/vintf/manifest.xml

# sanity
ls $R/bin/sh $R/etc/passwd $R/system/bin/app_process64 $R/system/usr/icu $R/system/vendor/manifest.xml \
   $R/system/product/priv-app/GmsCore/GmsCore.apk $R/system/system_ext/priv-app/GoogleServicesFramework \
   $R/apex/com.android.runtime/lib64/bionic/libc.so $R/vendor/bin/hw/wifisupp-stub >/dev/null && echo assembled
find $R -maxdepth 1 -xtype l | head -3
