#!/bin/bash
# push updated wifi scripts + rebuild + cold-boot test with exact host-side iface move
set -e
W=/path/to/redroid-work
cp /tmp/60-redroid-wifi.rc $W/root/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $W/root/vendor/bin/wificond-preload.sh
chmod 755 $W/root/vendor/bin/wificond-preload.sh
docker rm -f redroid-13aosp >/dev/null 2>&1 || true
# clean old dummy on host
ip link del wlan0 2>/dev/null || true
rm -f $W/new-rootfs.tar
tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change "ENTRYPOINT [\"/init\",\"androidboot.hardware=redroid\"]" $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
docker run -d --name redroid-13aosp --privileged -v /path/to/redroid-13m/dataAosp:/data dyt/redroid:13.0.0-arm64-fake-wifi-v3 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 | tail -1
# create host dummy and move into container netns ASAP
sleep 2
PID=$(docker inspect -f "{{.State.Pid}}" redroid-13aosp)
ip link add wlan0 type dummy
ip link set wlan0 down
ip link set wlan0 netns $PID
echo "iface moved to PID $PID"
