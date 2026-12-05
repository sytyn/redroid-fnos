#!/bin/bash
# redroid fake-wifi v3 assembly (final v2)
# base root /etc, /bin etc. are DIRECTORIES containing system files.
# system tgz is full rootfs: extract system content -> root/system,
# non-system entries -> overlay onto root.
set -e
W=/path/to/redroid-work
rm -rf $W/root $W/stage
mkdir -p $W/stage
tar -xf $W/base-rootfs.tar -C $W/stage
mv $W/stage $W/root

rm -rf $W/root/system
mkdir -p $W/root/system

# system tgz -> temp, then split
rm -rf $W/sx && mkdir -p $W/sx
tar -xf /tmp/system-cur.tgz -C $W/sx
# everything except ./system -> overlay onto root
(cd $W/sx && tar -cf - $(ls | grep -v '^system$')) | tar -C $W/root -xf - --overwrite
# ./system contents -> root/system
(cd $W/sx/system && tar -cf - .) | tar -C $W/root/system -xf - --overwrite
rm -rf $W/sx

rm -rf $W/root/vendor && mkdir -p $W/root/vendor
tar -xf /tmp/vendor-cur.tgz -C $W/root/vendor

cp $W/root/system/bin/init $W/root/init
chmod 755 $W/root/init
ls $W/root/system/bin/sh $W/root/vendor/bin/hw/wifisupp-stub $W/root/init >/dev/null && echo assembled
