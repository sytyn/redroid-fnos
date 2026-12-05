#!/bin/bash
W=/path/to/redroid-work
# FINAL = P + delete ONLY system/lib and vendor/lib (exactly; nothing else)
rm -rf $W/F2 && mkdir $W/F2
tar -C $W/F2 -xf $W/cur.tar
rm -rf $W/F2/system/lib $W/F2/vendor/lib
tar -C $W/F2 -cf $W/f2.tar .
rm -rf $W/F2
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/f2.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -f $W/f2.tar
# verify: run
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; echo -n 'syslib:'; ls /system/lib 2>&1|head -1; echo -n 'ap32:'; ls /system/bin/app_process32 2>&1|head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
