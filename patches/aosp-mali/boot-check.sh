#!/bin/bash
# boot a candidate tag and report boot_completed
set -e
W=/path/to/redroid-work
T=$1
docker rm -f redroid-13aosp >/dev/null 2>&1 || true
ip link del wlan0 2>/dev/null || true
docker run -d --name redroid-13aosp --privileged -v /path/to/redroid-13m/dataAosp:/data dyt/redroid:$T androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 30
ST=$(docker inspect -f '{{.State.Status}}' redroid-13aosp)
if [ "$ST" != "running" ]; then echo "tag=$T boot=FAILED($ST)"; exit 1; fi
PID=$(docker inspect -f "{{.State.Pid}}" redroid-13aosp)
ip link add wlan0 type dummy 2>/dev/null || true
ip link set wlan0 down 2>/dev/null || true
ip link set wlan0 netns $PID 2>/dev/null || true
for i in 1 2 3 4; do nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true; sleep 20; done
BC=$(docker exec redroid-13aosp sh -c 'getprop sys.boot_completed')
echo "tag=$T boot=$BC"
[ "$BC" = "1" ]
