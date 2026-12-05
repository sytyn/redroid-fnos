#!/bin/bash
# ONLY64: cp -a clean base from cur + docker-cp system/vendor + materialize root bin/etc/lib/init
set -e
W=/path/to/redroid-work
O=$W/o64
rm -rf $O && mkdir $O
tar -C $O -xf $W/cur.tar
# docker-cp the two big trees (structure-preserving, like old working v3)
CID=$(docker create --entrypoint /bin/sh dyt/redroid:13.0.0-arm64-fake-wifi -c true)
docker cp $CID:/system $O/system.new
docker cp $CID:/vendor $O/vendor.new
docker cp $CID:/system/bin/init $O/init.new
docker rm $CID >/dev/null
rm -rf $O/system $O/vendor $O/init
mv $O/system.new $O/system
mv $O/vendor.new $O/vendor
mv $O/init.new $O/init
# materialize root links pointing into system (abs target now stripped)
rm -f $O/bin $O/etc $O/lib $O/product $O/system_ext
cp -a $O/system/bin $O/bin
cp -a $O/system/etc $O/etc
cp -a $O/system/lib64 $O/lib64
ln -s lib64 $O/lib
cp -a $O/system/product $O/product
cp -a $O/system/system_ext $O/system_ext
cp -a $O/bin $O/sbin
# strip 32-bit from the copies
rm -rf $O/system/lib $O/vendor/lib
find $O/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $O/system/framework/arm $O/lib64/../framework/arm 2>/dev/null || true
chmod 755 $O/init
# sanity
MISS=0
for f in bin/sh etc/passwd init lib64/libart.so system/bin/app_process64 vendor/bin/hw/wifisupp-stub apex/com.android.runtime/bin/linker64 system/bin/toybox; do
  [ -e $O/$f ] || { echo "MISS $f"; MISS=1; }
done
[ $MISS = 0 ] && echo tree-ok
tar -C $O -cf $W/o64.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/o64.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -f $W/o64.tar; rm -rf $O
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
