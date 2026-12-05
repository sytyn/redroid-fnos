#!/bin/bash
# build only64 by patching the WORKING v3 image in-place with docker cp (structure-preserving)
set -ex
SRC=dyt/redroid:13.0.0-arm64-fake-wifi
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
docker rm -f o64b >/dev/null 2>&1 || true
docker run -d --name o64b --entrypoint /bin/sh $SRC -c 'sleep 100000' >/dev/null
docker exec o64b sh -c '
rm -rf /system/lib /vendor/lib
find /system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf /system/framework/arm
'
docker exec o64b sh -c 'ls /system/bin/sh /system/bin/app_process64 /bin/sh >/dev/null; ls /system/lib 2>&1 | head -1' || true
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' o64b $DST | tail -1
docker rm -f o64b >/dev/null
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64

# smoke run
docker rm -f o64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataO64; mkdir -p /path/to/redroid-13m/dataO64
docker run -d --name o64 --privileged -v /path/to/redroid-13m/dataO64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" o64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep o64
docker exec o64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
