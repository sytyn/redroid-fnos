#!/bin/bash
# redroid fake-wifi v3 assembly (with conflict cleanup)
set -e
W=/path/to/redroid-work
rm -rf $W/root $W/stage
mkdir -p $W/stage
tar -xf $W/base-rootfs.tar -C $W/stage
mv $W/stage $W/root
rm -rf $W/root/system $W/root/vendor
# base symlink-as-dirs that conflict with our full-rootfs tgz top-level dirs
for d in etc bin sbin lib lib64 system_ext product; do
  if [ -L $W/root/$d ]; then rm -f $W/root/$d; fi
done
tar -xf /tmp/system-cur.tgz -C $W/root
mkdir -p $W/root/vendor
tar -xf /tmp/vendor-cur.tgz -C $W/root/vendor
cp $W/root/system/bin/init $W/root/init
chmod 755 $W/root/init
ls $W/root/system/bin/sh $W/root/vendor/bin/hw/wifisupp-stub $W/root/init >/dev/null && echo assembled
