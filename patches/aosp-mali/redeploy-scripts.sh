#!/bin/bash
# push updated wifi scripts into $W/root and rebuild+restart container
set -e
W=/path/to/redroid-work
cp /tmp/60-redroid-wifi.rc $W/root/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $W/root/vendor/bin/wificond-preload.sh
chmod 755 $W/root/vendor/bin/wificond-preload.sh
rm -f $W/new-rootfs.tar
tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change "ENTRYPOINT [\"/init\",\"androidboot.hardware=redroid\"]" $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
docker rm -f redroid-13aosp >/dev/null 2>&1 || true
docker run -d --name redroid-13aosp --privileged -v /path/to/redroid-13m/dataAosp:/data dyt/redroid:13.0.0-arm64-fake-wifi-v3 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 | tail -1
sleep 30
docker ps --format "{{.Names}} {{.Status}}" | grep 13aosp
