#!/bin/bash
# rebuild $W/root from base + archives + latest wifi patches (idempotent)
# base-rootfs: root bin/etc/lib/lib64/sbin/system_ext/product = symlinks->system
# system-cur.tgz = FULL rootfs build; root-level symlinks break naive untar,
# so: untar to sxtmp (symlinks->dirs), fix, overlay onto base skeleton.
set -e
W=/path/to/redroid-work
rm -rf $W/root-new $W/sxtmp && mkdir -p $W/root-new $W/sxtmp

tar -xf $W/base-rootfs.tar -C $W/root-new
tar -xf /tmp/system-cur.tgz -C $W/sxtmp

# fix sxtmp: materialize symlink-dirs from their (dangling) targets' sources
for d in bin etc lib lib64 sbin; do
  [ -L $W/sxtmp/$d ] || continue
  rm -f $W/sxtmp/$d
  case $d in
    sbin) cp -a $W/sxtmp/system/bin $W/sxtmp/$d ;;
    *) cp -a $W/sxtmp/system/$d $W/sxtmp/$d ;;
  esac
done
# product/system_ext/odm: sxtmp symlinks -> empty real dirs (tgz has no content)
for d in product system_ext; do
  [ -L $W/sxtmp/$d ] && { rm -f $W/sxtmp/$d; mkdir -p $W/sxtmp/$d; }
done
[ -L $W/sxtmp/odm ] && rm -f $W/sxtmp/odm

# overlay full build onto base (drop base's now-dangling symlinks first)
for d in bin etc lib lib64 sbin product system_ext odm; do
  [ -L $W/root-new/$d ] && rm -f $W/root-new/$d
done
cp -a $W/sxtmp/. $W/root-new/

# vendor
rm -rf $W/root-new/vendor && mkdir -p $W/root-new/vendor
tar -xf /tmp/vendor-cur.tgz -C $W/root-new/vendor

# vintf manifest + wifi scripts + supplicant rc
cp /tmp/vendor-manifest.xml $W/root-new/vendor/etc/vintf/manifest.xml
cp /tmp/60-redroid-wifi.rc $W/root-new/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $W/root-new/vendor/bin/wificond-preload.sh
chmod 755 $W/root-new/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $W/root-new/vendor/etc/init/wifisupp-stub.rc

# init real file
rm -f $W/root-new/init
cp $W/root-new/system/bin/init $W/root-new/init
chmod 755 $W/root-new/init

ls $W/root-new/system/bin/sh $W/root-new/vendor/bin/hw/wifisupp-stub $W/root-new/init \
   $W/root-new/bin/sh $W/root-new/etc/passwd >/dev/null && echo assembled
echo "supplicant-in-vintf=$(grep -c supplicant $W/root-new/vendor/etc/vintf/manifest.xml)"
rm -rf $W/sxtmp
mv $W/root $W/root-old2 2>/dev/null || true
mv $W/root-new $W/root
rm -rf $W/root-old2
