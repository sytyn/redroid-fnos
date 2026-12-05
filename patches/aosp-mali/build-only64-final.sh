#!/bin/bash
# ONLY64 final: cur.tar tree + cp -a materialize + strip already done + import
set -ex
W=/path/to/redroid-work
O=$W/only64-tree
cd $O
# strip 32-bit
rm -rf system/lib vendor/lib
find system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf system/framework/arm
rm -rf proc sys dev tmp lost+found
# materialize root links: rm then cp -a from system twins
rm -rf bin etc lib lib64 sbin product system_ext
cp -a system/bin bin
cp -a system/etc etc
cp -a system/lib64 lib64
cp -a system/bin sbin
cp -a system/product product
cp -a system/system_ext system_ext
# /lib32 gone: replace link with symlink to /lib64 (linker fallback path)
ln -sfn lib64 lib
# /init real file
rm -f init; cp system/bin/init init; chmod 755 init
# absolute links -> relative where sensible
find . -type l | while read -r p; do
  t=$(readlink "$p")
  case "$t" in /apex/*) ln -sfn "${t#/}" "$p";; esac
done
set +x
MISS=0
for f in bin/sh etc/passwd init lib64/libart.so system/bin/sh system/bin/app_process64 system/bin/linker64 system/etc/passwd vendor/bin/hw/wifisupp-stub apex/com.android.runtime/bin/linker64; do
  [ -e $O/$f ] || { echo "MISS $f"; MISS=1; }
done
[ $MISS = 0 ] && echo tree-complete
set -e
cd $W
tar -C $O -cf $W/new-rootfs.tar .
echo "tar size: $(stat -c %s $W/new-rootfs.tar)"
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1

# smoke
docker rm -f o64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataO64; mkdir -p /path/to/redroid-13m/dataO64
docker run -d --name o64 --privileged -v /path/to/redroid-13m/dataO64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" o64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep o64
docker exec o64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
