#!/bin/bash
# FULL ONLY64 final: build from cur tree + delete ONLY system/lib, import, boot WITH data, exec-strip apex/arm, commit, verify wifi
set -ex
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
rm -rf $W/F && mkdir $W/F
tar -C $W/F -xf $W/cur.tar
rm -rf $W/F/system/lib $W/F/vendor/lib
tar -C $W/F -cf $W/f.tar .
rm -rf $W/F
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/f.tar $DST | tail -1
rm -f $W/f.tar
# boot WITH DATA (required for init/sh stability), then exec-strip remaining 32-bit
docker rm -f cZ >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataCZ; mkdir -p /path/to/redroid-13m/dataCZ
docker run -d --name cZ --privileged -v /path/to/redroid-13m/dataCZ:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 60
docker exec cZ ls /bin/sh >/dev/null && echo cZ-runs-with-data
docker exec cZ sh -c '
rm -rf /system/apex/com.android.runtime/lib
find /system/apex -mindepth 3 -depth -type d -name lib -not -path "*com.android.runtime*" -exec rm -rf {} + 2>/dev/null || true
rm -rf /system/framework/arm
mount -o remount,rw / 2>/dev/null || true
echo deep-strip-done
ls /system/bin/toybox >/dev/null && echo toybox-still-there
'
# commit the deep-stripped live state
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' cZ $DST | tail -1
docker rm -f cZ >/dev/null 2>&1 || true
# FINAL VERIFY cold boot + fake wifi
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "
getprop sys.boot_completed
echo -n 'syslib:'; ls /system/lib 2>&1|head -1
echo -n 'ap32:'; ls /system/bin/app_process32 2>&1|head -1
echo -n 'apex-art-lib32:'; ls /system/apex/com.android.art/lib 2>&1|head -1
echo -n 'vendor-lib:'; ls /vendor/lib 2>&1|head -1
echo -n 'wifisupp:'; getprop init.svc.wifisupp-stub
cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi
logcat -d | grep -m1 'wificond shim: preload active'"
