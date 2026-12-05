#!/bin/bash
set -e
docker rm -f redroid-13aosp >/dev/null 2>&1 || true
ip link del wlan0 2>/dev/null || true
docker run -d --name redroid-13aosp --privileged -v /path/to/redroid-13m/dataAosp:/data dyt/redroid:13.0.0-arm64-fake-wifi-v3 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 2
PID=$(docker inspect -f "{{.State.Pid}}" redroid-13aosp)
ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
for i in 1 2 3 4 5; do nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true; sleep 20; done
echo "== state =="
docker exec redroid-13aosp sh -c 'getprop sys.boot_completed; dmesg | grep wificond-preload | tail -4; ps -A | grep wificond'
docker exec redroid-13aosp sh -c 'cmd wifi set-wifi-enabled enabled; sleep 8; dumpsys wifi | grep -m1 "Wi-Fi is"; logcat -d | grep -E "Successfully setup|Failed to setup iface|Obtained ISupplicant" | tail -3'
