#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# V = L + delete ONLY com.android.runtime/lib (apex)
rm -rf $W/V && cp -a $W/L $W/V
rm -rf $W/V/system/apex/com.android.runtime/lib
tar -C $W/V -cf $W/v.tar .
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/v.tar $DST | tail -1
rm -f $W/v.tar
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
echo -n 'system/lib: '; ls /system/lib 2>&1|head -1
echo -n 'app_process32: '; ls /system/bin/app_process32 2>&1|head -1
echo -n 'apex-runtime-lib: '; ls /system/apex/com.android.runtime/lib 2>&1|head -1
echo -n 'vendor/lib: '; ls /vendor/lib 2>&1|head -1
cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi
logcat -d | grep -m2 wificond-preload"
