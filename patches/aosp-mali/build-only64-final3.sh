#!/bin/bash
# ONLY64: v3 export-tree; delete ALL links under system/ + /dev etc; strip 32-bit; import
set -e
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -C $REF -xf -
docker rm $CID >/dev/null

# strip 32-bit
rm -rf $REF/system/lib $REF/vendor/lib
find $REF/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $REF/system/framework/arm
rm -rf $REF/d $REF/proc $REF/sys $REF/dev $REF/tmp $REF/mnt $REF/storage 2>/dev/null || true

# replace EVERY root-level symlink with a real dir (dereferenced) + drop links under /system
find $REF/system -xtype l -delete 2>/dev/null || true
for d in bin etc lib64 sbin product system_ext; do
  src=$REF/system/$d
  [ -d $src ] || continue
  rm -f $REF/$d
  mv $src $REF/$d
  # recreate the twin inside system/ as a real copy where android expects both paths
  [ $d = bin ] && { mkdir -p $REF/system/bin; cp -a $REF/bin/. $REF/system/bin/; }
  [ $d = etc ] && { mkdir -p $REF/system/etc; cp -a $REF/etc/. $REF/system/etc/; }
done
[ -d $REF/bin ] && { cp -a $REF/bin $REF/sbin 2>/dev/null || true; }
rm -f $REF/init $REF/lib $REF/lib64 $REF/product $REF/system_ext 2>/dev/null || true
cp $REF/bin/init $REF/init; chmod 755 $REF/init

ls $REF/bin/sh $REF/etc/passwd $REF/init $REF/system/bin/sh $REF/lib64/libart.so >/dev/null && echo assembled
find $REF -maxdepth 1 -xtype l | head -3
tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $REF

docker rm -f o64 >/dev/null 2>&1 || true; rm -rf /tmp/do64; mkdir -p /tmp/do64
docker run -d --name o64 --privileged -v /tmp/do64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" o64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 140
docker ps --format "{{.Names}} {{.Status}}" | grep o64
docker exec o64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1"
