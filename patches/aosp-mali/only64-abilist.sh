#!/bin/bash
# ONLY64 FINAL: strip 32-bit libs + declare 64-only ABI (abilist32 empty, zygote64)
set -ex
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
rm -rf $W/O64 && mkdir $W/O64
tar -C $W/O64 -xf $W/cur.tar
# 1) declare 64-only ABI
sed -i 's/^ro.system.product.cpu.abilist=.*/ro.system.product.cpu.abilist=arm64-v8a/' $W/O64/system/build.prop
sed -i 's/^ro.system.product.cpu.abilist32=.*/ro.system.product.cpu.abilist32=/' $W/O64/system/build.prop
sed -i 's/^ro.zygote=.*/ro.zygote=zygote64/' $W/O64/system/build.prop
sed -i 's/^ro.vendor.product.cpu.abilist=.*/ro.vendor.product.cpu.abilist=arm64-v8a/' $W/O64/vendor/build.prop
sed -i 's/^ro.vendor.product.cpu.abilist32=.*/ro.vendor.product.cpu.abilist32=/' $W/O64/vendor/build.prop
grep -H "abilist32\|ro.zygote" $W/O64/system/build.prop $W/O64/vendor/build.prop | grep -v "^.*#.*="
# 2) strip 32-bit payloads (now safe: nothing 32-bit will ever start)
rm -rf $W/O64/system/lib $W/O64/vendor/lib
find $W/O64/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $W/O64/system/framework/arm
# 3) pack + import
tar -C $W/O64 -cf $W/o64.tar .
rm -rf $W/O64
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/o64.tar $DST | tail -1
rm -f $W/o64.tar
# 4) boot with fake wifi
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
echo -n 'abilist:'; getprop ro.product.cpu.abilist
echo -n 'abilist32:['; getprop ro.product.cpu.abilist32; echo ']'
echo -n 'zygote:'; getprop ro.zygote
echo -n 'syslib:'; ls /system/lib 2>&1|head -1
echo -n 'venlib:'; ls /vendor/lib 2>&1|head -1
echo -n 'wifisupp:'; getprop init.svc.wifisupp-stub
cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi
logcat -d | grep -m1 'wificond shim: preload active'"
