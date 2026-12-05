#!/bin/bash
# build gapps root v3: base + gapps build content, keep base root layout (symlinks)
set -e
W=/path/to/redroid-work
rm -rf $W/rg && mkdir -p $W/rg

# 1. base rootfs (root: bin/etc/lib/lib64/sbin/product/system_ext = symlinks->system)
tar -xf $W/base-rootfs.tar -C $W/rg

# 2. gapps build system content -> root/system (the symlink target; base's real
#    /system was extracted as a dir already — replace it)
rm -rf $W/rg/system && mkdir -p $W/rg/system
tar -xf /tmp/gapps-system.tgz -C $W/rg/system ./system --strip-components=1
# product / system_ext content -> system/product, system/system_ext
tar -xf /tmp/gapps-system.tgz -C $W/rg/system ./product --strip-components=1 2>/dev/null || true
tar -xf /tmp/gapps-system.tgz -C $W/rg/system ./system_ext --strip-components=1 2>/dev/null || true

# 3. vendor
rm -rf $W/rg/vendor && mkdir -p $W/rg/vendor
tar -xf /tmp/gapps-vendor.tgz -C $W/rg/vendor

# 4. fake-wifi scripts + supplicant binary + vintf
cp /tmp/60-redroid-wifi.rc $W/rg/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $W/rg/vendor/bin/wificond-preload.sh; chmod 755 $W/rg/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $W/rg/vendor/etc/init/wifisupp-stub.rc
cp $W/root-lite/vendor/bin/hw/wifisupp-stub $W/rg/vendor/bin/hw/wifisupp-stub
cp /tmp/vendor-manifest.xml $W/rg/vendor/etc/vintf/manifest.xml

# 5. /init stays as base symlink (-> /system/bin/init, real file now)
[ -L $W/rg/init ] || { rm -f $W/rg/init; cp $W/rg/system/bin/init $W/rg/init; chmod 755 $W/rg/init; }

ls -la $W/rg/init $W/rg/bin/sh $W/rg/etc/passwd $W/rg/system/lib64/libc.so $W/rg/system_ext/priv-app/GmsCore >/dev/null && echo assembled
rm -f $W/new-rootfs.tar; tar -C $W/rg -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-gapps >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-gapps | tail -1
rm -rf $W/root-old && mv $W/root $W/root-old 2>/dev/null || true
mv $W/rg $W/root
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep gapps
