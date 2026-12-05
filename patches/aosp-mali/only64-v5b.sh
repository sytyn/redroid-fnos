#!/bin/bash
# ONLY64 v5b: rebuild cur.tar member-list, drop 32-bit lines, re-extract, repack . (pure tar ops)
set -e
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
tar -tf $W/cur.tar > $W/all.txt
wc -l $W/all.txt
grep -cE '^(\./)?(system|vendor)/lib(/|$)' $W/all.txt
grep -vE '^(\./)?(system|vendor)/lib(/|$)' $W/all.txt \
 | grep -vE '^(\./)?system/apex/[^/]+/lib(/|$)' \
 | grep -vE '^(\./)?system/framework/arm(/|$)' > $W/keep.txt
wc -l $W/keep.txt
rm -rf $W/cur && mkdir $W/cur
tar -C $W/cur -xf $W/cur.tar -T $W/keep.txt
cd $W/cur
tar -cf $W/o64.tar .
cd $W
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/o64.tar $DST | tail -1
rm -f $W/o64.tar $W/all.txt $W/keep.txt; rm -rf $W/cur
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
