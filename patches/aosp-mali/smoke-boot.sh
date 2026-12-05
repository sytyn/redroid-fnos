#!/bin/bash
# smoke boot a tag; report boot_completed + wifi + gms
set -e
T=$1; NAME=smoke-$2
docker rm -f $NAME >/dev/null 2>&1 || true
DATA=/path/to/redroid-13m/dataSmoke$2
rm -rf $DATA; mkdir -p $DATA
docker run -d --name $NAME --privileged -v $DATA:/data dyt/redroid:$T androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 ro.setupwizard.mode=DISABLED >/dev/null
sleep 5
PID=$(docker inspect -f "{{.State.Pid}}" $NAME)
ip link del wlan0-$2 2>/dev/null || true
ip link add wlan0-$2 type dummy; ip link set wlan0-$2 down; ip link set wlan0-$2 netns $PID
nsenter -t $PID -n ip link set wlan0-$2 name wlan0 2>/dev/null || true
sleep 20
nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 140
docker exec $NAME sh -c "getprop sys.boot_completed; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 'Wi-Fi is'; ls /system/lib/libc.so >/dev/null 2>&1 && echo has32 || echo no32"
