#!/bin/bash
# redroid fake-wifi v3 assembly: base rootfs (symlinked /system) + built system + vendor
set -e
W=/path/to/redroid-work
rm -rf $W/mt $W/new
mkdir -p $W/mt $W/new
tar -xf $W/base-rootfs.tar -C $W/mt
cp -a $W/mt/. $W/new/
echo "mt /system type: $(stat -c %F $W/mt/system)"
rm -rf $W/new/system $W/new/vendor
mkdir -p $W/new/system $W/new/vendor
echo "stage: $(stat -c %F $W/new/system)"
tar --overwrite -C $W/sys -cf - . | tar --overwrite -C $W/new/system -xf -
tar --overwrite -C $W/ven -cf - . | tar --overwrite -C $W/new/vendor -xf -
cp $W/new/system/bin/init $W/new/init
chmod 755 $W/new/init
ls $W/new/system/bin/sh $W/new/vendor/bin/hw/wifisupp-stub $W/new/init >/dev/null && echo assembled
rm -rf $W/mt $W/root
mv $W/new $W/root
