#!/bin/bash
# FINAL only64 v8: export + cp -a materialize + copy system/{product,system_ext} + strip 32-bit
set -ex
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF $W/exp.tar && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID > $W/exp.tar
docker rm $CID >/dev/null
tar -C $REF -xf $W/exp.tar

# --- materialize root-level links as REAL dirs (cp -a dereferences nothing but links inside are relative-safe)
cd $REF
for d in bin etc lib lib64 sbin; do rm -rf $d; done
cp -a system/bin bin
cp -a system/etc etc
cp -a system/lib64 lib64
cp -a system/lib lib
cp -a system/bin sbin
cp -a system/product product
cp -a system/system_ext system_ext
rm -f init; cp system/bin/init init; chmod 755 init
# absolute /apex links -> relative
find . -type l | while read -r p; do
  t=$(readlink "$p")
  case "$t" in /apex/*) ln -sfn "${t#/}" "$p";; esac
done
cd $W

# --- strip 32-bit (root copies already made)
rm -rf $REF/system/lib $REF/vendor/lib $REF/lib
find $REF/system/apex $REF/product $REF/system_ext -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $REF/system/framework/arm

# --- verify
set +x
MISS=0
for f in bin/sh etc/passwd init lib64/libart.so system/bin/sh system/bin/app_process64 system/etc/passwd vendor/bin/hw/wifisupp-stub apex/com.android.runtime/bin/linker64; do
  [ -e $REF/$f ] || { echo "MISS $f"; MISS=1; }
done
[ $MISS = 0 ] && echo tree-complete
set -e
tar -C $REF -cf $W/new-rootfs.tar .
rm -f $W/exp.tar
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -rf $REF

# --- run
docker rm -f o64 >/dev/null 2>&1 || true; rm -rf /tmp/do64; mkdir -p /tmp/do64
docker run -d --name o64 --privileged -v /tmp/do64:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" o64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep o64
docker exec o64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
