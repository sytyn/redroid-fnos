#!/bin/bash
# redroid fake-wifi v3 assembly (corrected)
# base tar has BOTH root /system/ AND symlink-as-dirs /bin /etc /product /system_ext (-> system/*)
# system tgz top-level = AOSP system contents -> extract into root/system/
# vendor tgz top-level = AOSP vendor contents -> replace root/vendor/
set -e
W=/path/to/redroid-work
rm -rf $W/root $W/stage
mkdir -p $W/stage
tar -xf $W/base-rootfs.tar -C $W/stage
mv $W/stage $W/root
rm -rf $W/root/system $W/root/vendor
mkdir -p $W/root/system $W/root/vendor
tar -xf /tmp/system-cur.tgz -C $W/root/system
tar -xf /tmp/vendor-cur.tgz -C $W/root/vendor
cp $W/root/system/bin/init $W/root/init
chmod 755 $W/root/init
ls $W/root/system/bin/sh $W/root/vendor/bin/hw/wifisupp-stub $W/root/init >/dev/null && echo assembled
