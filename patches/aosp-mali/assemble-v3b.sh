#!/bin/bash
# redroid fake-wifi v3 assembly
# base tar: /bin etc. are FILES (not dirs); system tar top-level = AOSP system contents
set -e
W=/path/to/redroid-work
rm -rf $W/base $W/mt
mkdir -p $W/base $W/mt

# 1. base rootfs -> mt
tar -xf $W/base-rootfs.tar -C $W/mt
echo "== mt listing =="
ls $W/mt | tr '\n' ' '; echo

# 2. copy everything EXCEPT system/ to final root
mkdir -p $W/base
cp -a $W/mt/system $W/base-system-real 2>/dev/null || true
# copy mt but exclude the system directory
(cd $W/mt && tar -cf - $(ls | grep -v '^system$')) | tar -C $W/base -xf -
mkdir -p $W/base/system
cp -a $W/base-system-real/. $W/base/system/ 2>/dev/null || true
rm -rf $W/base-system-real

echo "== base listing =="
ls $W/base | tr '\n' ' '; echo

# 3. system tgz -> base/system
tar -xf /tmp/system-cur.tgz -C $W/base/system

# 4. vendor tgz -> base/vendor
rm -rf $W/base/vendor
mkdir -p $W/base/vendor
tar -xf /tmp/vendor-cur.tgz -C $W/base/vendor

# 5. /init real file
cp $W/base/system/bin/init $W/base/init
chmod 755 $W/base/init

ls $W/base/system/bin/sh $W/base/vendor/bin/hw/wifisupp-stub $W/base/init >/dev/null && echo assembled
rm -rf $W/mt
