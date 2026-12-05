#!/bin/bash
# ONLY64 v5: cur.tar + sed strip 32-bit lib lines (zero tar-structure risk)
set -e
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
tar -tf $W/cur.tar | wc -l
# member patterns to drop (exact): any member whose path == system/lib... or vendor/lib... as file or under them;
# plus apex lib/ dirs (the 32-bit apex libs) and their members; plus framework/arm.
sed -E '\
# 32-bit main libs
#^(\./)?(system|vendor)/lib(/|$)#d;
# 32-bit apex libs (lib/ under apex, NOT lib64)
#^(\./)?system/apex/[^/]+/lib(/|$)#d;
# arm (32) boot images
#^(\./)?system/framework/arm(/|$)#d;
' $W/cur.tar.list > /dev/null 2>&1 || true
tar -tf $W/cur.tar | sed -E '\
#^(\./)?(system|vendor)/lib(/|$)#d;
#^(\./)?system/apex/[^/]+/lib(/|$)#d;
#^(\./)?system/framework/arm(/|$)#d;
' > $W/keep.txt
wc -l $W/keep.txt
tar -C $(dirname $W/cur.tar) --no-recursion -T $W/keep.txt -cf $W/o64.tar $(tar -tf $W/cur.tar | head -0) 2>/dev/null || {
  rm -rf $W/cur && mkdir $W/cur
  tar -C $W/cur -xf $W/cur.tar
  cd $W/cur
  tar -cf $W/o64.tar $(cat $W/keep.txt | tr '\n' ' ')
  cd $W
}
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/o64.tar $DST | tail -1
rm -f $W/o64.tar $W/keep.txt; rm -rf $W/cur
# verify
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
