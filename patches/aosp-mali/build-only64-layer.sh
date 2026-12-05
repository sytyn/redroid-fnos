#!/bin/bash
# ONLY64: layer-surgery from WORKING test-verbatim base (tar-only pipeline, proven roundtrip)
set -ex
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
docker rm -f l64 >/dev/null 2>&1 || true
docker create --name l64 dyt/redroid:test-verbatim true >/dev/null
# wipe broken dirs, replace with cleaned copies
docker run --rm --privileged --entrypoint /bin/sh alpine:3.19 -c true >/dev/null 2>&1 || true
docker cp $W/sys-cur l64:/system-clean
docker cp $W/ven-cur l64:/vendor-clean
docker cp $W/init-cur l64:/init-clean
docker start l64 >/dev/null 2>&1 || true
docker rm -f l64b >/dev/null 2>&1 || true
docker create --name l64b --entrypoint /bin/sh dyt/redroid:test-verbatim -c '
rm -rf /system /vendor /init
mv /system-clean /system
mv /vendor-clean /vendor
mv /init-clean /init
chmod 755 /init
' >/dev/null
# l64b only created; need to run then commit: create-with-command + start waits. Use docker start + commit:
docker rm -f l64b >/dev/null 2>&1
docker create --name l64b --entrypoint /bin/sh dyt/redroid:test-verbatim -c 'sleep 100000' >/dev/null
docker start l64b >/dev/null
sleep 3
docker cp $W/sys-cur l64b:/system-new
docker cp $W/ven-cur l64b:/vendor-new
docker cp $W/init-cur l64b:/init-new
docker exec l64b sh -c '
rm -rf /system /vendor /init
mv /system-new /system
mv /vendor-new /vendor
mv /init-new /init
chmod 755 /init
ls /bin/sh /system/bin/app_process64 /system/bin/toybox >/dev/null && echo surgery-ok
'
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' l64b $DST | tail -1
docker rm -f l64 l64b >/dev/null 2>&1 || true
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
