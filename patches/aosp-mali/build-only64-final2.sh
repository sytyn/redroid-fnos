#!/bin/bash
# ONLY64 final v2: v3 export-tree; fix root links; strip 32-bit
set -e
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -C $REF -xf -
docker rm $CID >/dev/null

# --- fix root-level links: bin/etc -> dereferenced; /lib32 stays deleted
for d in bin etc; do
  rm -rf $REF/$d
  [ $d = bin ] && cp -a $REF/system/bin $REF/$d
  [ $d = etc ] && cp -a $REF/system/etc $REF/$d
done
[ -d $REF/sbin ] || cp -a $REF/bin $REF/sbin
rm -f $REF/lib $REF/lib64 $REF/product $REF/system_ext $REF/init 2>/dev/null || true
rm -rf $REF/lib $REF/lib64
cp $REF/system/bin/init $REF/init; chmod 755 $REF/init
[ -d $REF/system/product ] && { mv $REF/system/product $REF/product; }   # real dir at root now
[ -d $REF/system/system_ext ] && { mv $REF/system/system_ext $REF/system_ext; }

# --- strip 32-bit (after product/system_ext moved out, safe)
rm -rf $REF/system/lib $REF/vendor/lib
find $REF/system/apex $REF/product $REF/system_ext -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $REF/system/framework/arm
rm -rf $REF/d $REF/proc $REF/sys $REF/dev 2>/dev/null || true

# --- sanity
ls $REF/bin/sh $REF/etc/passwd $REF/init $REF/system/bin/app_process64 $REF/system/bin/linker64 \
   $REF/system/lib64/libart.so $REF/lib64 >/dev/null 2>&1
ls $REF/bin/sh $REF/etc/passwd $REF/init $REF/system/bin/app_process64 >/dev/null && echo assembled
test -e $REF/system/lib && echo WARN-lib || echo lib32-gone

tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $REF

# --- run + verify
docker rm -f o64 >/dev/null 2>&1 || true
rm -rf /tmp/do64; mkdir -p /tmp/do64
docker run -d --name o64 --privileged -v /tmp/do64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" o64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 140
docker ps --format "{{.Names}} {{.Status}}" | grep o64
docker exec o64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
