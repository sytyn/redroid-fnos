#!/bin/bash
# boot gapps image with fresh /data (gapps need new dalvik cache; old data has stale package dbs)
set -e
W=/path/to/redroid-work
docker rm -f redroid-13gapps >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataGapps && mkdir -p /path/to/redroid-13m/dataGapps
ip link del wlan0g 2>/dev/null || true
docker run -d --name redroid-13gapps --privileged -v /path/to/redroid-13m/dataGapps:/data dyt/redroid:13.0.0-arm64-fake-wifi-gapps androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 ro.setupwizard.mode=DISABLED >/dev/null
sleep 5
PID=$(docker inspect -f "{{.State.Pid}}" redroid-13gapps)
ip link add wlan0g type dummy; ip link set wlan0g down; ip link set wlan0g netns $PID
# rename inside so wifi.interface=wlan0 matches
nsenter -t $PID -n ip link set wlan0g name wlan0
nsenter -t $PID -n ip link set wlan0 up
for i in $(seq 1 6); do nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true; sleep 25; done
docker ps --format "{{.Names}} {{.Status}}" | grep 13gapps
docker exec redroid-13gapps sh -c 'getprop sys.boot_completed; ps -A | grep -E "wificond|wifisupp|Gms" | head -5'
echo "boot-done"
