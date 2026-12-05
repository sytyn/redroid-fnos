#!/bin/bash
# build only64 via tar-pipe extract (proven-good lineage) + strip + import
set -ex
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
rm -rf $W/ot64 $W/exp64.tar && mkdir $W/ot64
CID=$(docker create $ID true)
docker export $CID | tar -C $W/ot64 -xf -
docker rm $CID >/dev/null
ls $W/ot64/bin/sh $W/ot64/system/bin/app_process64 >/dev/null && echo tree-good
# strip 32-bit
rm -rf $W/ot64/system/lib $W/ot64/vendor/lib
find $W/ot64/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $W/ot64/system/framework/arm
tar -C $W/ot64 -cf $W/nrf.tar .
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/nrf.tar $DST | tail -1
rm -f $W/nrf.tar; rm -rf $W/ot64
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
# run
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
