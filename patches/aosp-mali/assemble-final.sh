#!/bin/bash
# rebuild $W/root fresh: base + system full-rootfs + split dirs + vendor
set -e
W=/path/to/redroid-work
rm -rf $W/rb && mkdir -p $W/rb
tar -xf $W/base-rootfs.tar -C $W/rb
tar -xf /tmp/system-cur.tgz -C $W/rb 2>/dev/null || true
# split dirs from sx into root level
for d in system_ext product bin etc lib lib64 sbin; do
  [ -e $W/sx/$d ] && { rm -rf $W/rb/$d; mv $W/sx/$d $W/rb/$d; }
done
# base /system was a symlink? replace with real dir from system tgz
[ -L $W/rb/system ] && { rm -f $W/rb/system; }
mkdir -p $W/rb/system
tar -xf /tmp/system-cur.tgz -C $W/rb/system ./system 2>/dev/null || true
# flatten: our system dir should hold AOSP system content; system tgz's ./system/ holds exactly that
[ -d $W/rb/system/system ] && { rm -rf $W/rb/system-tmp; mv $W/rb/system $W/rb/system-tmp; mv $W/rb/system-tmp/system $W/rb/system; rm -rf $W/rb/system-tmp; }
[ -d $W/rb/system/system_ext ] && { rm -rf $W/rb/system/system_ext; }
[ -d $W/rb/system/product ] && { rm -rf $W/rb/system/product; }
[ -d $W/rb/system/bin ] && { rm -rf $W/rb/system/bin; }
[ -d $W/rb/system/etc ] && { rm -rf $W/rb/system/etc; }
rm -rf $W/rb/vendor && mkdir -p $W/rb/vendor
tar -xf /tmp/vendor-cur.tgz -C $W/rb/vendor
[ -L $W/rb/init ] && rm -f $W/rb/init
cp $W/rb/system/bin/init $W/rb/init
chmod 755 $W/rb/init
for p in $W/rb/system/bin/sh $W/rb/vendor/bin/hw/wifisupp-stub $W/rb/init $W/rb/bin/sh $W/rb/etc/passwd; do
  ls $p >/dev/null || { echo "MISSING $p"; exit 1; }
done
ls -d $W/rb/system_ext >/dev/null && echo ok
rm -rf $W/root-old && mv $W/root $W/root-old && mv $W/rb $W/root
