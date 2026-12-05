#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
docker rm -f jI >/dev/null 2>&1 || true
docker run -d --name jI --privileged --entrypoint /bin/sh $DST -c 'sleep 100000' >/dev/null
sleep 3
docker exec jI ls /system/lib >/dev/null 2>&1 && echo "syslib-STILL-THERE" || echo "syslib-absent"
ls -d $W/apexlibs.bak 2>/dev/null
rm -rf $W/ot64b && mkdir $W/ot64b
CID=$(docker create $DST true); docker export $CID | tar -C $W/ot64b -xf -; docker rm $CID >/dev/null
find $W/ot64b/system/apex -maxdepth 2 -type d -name lib | head -3
# restore apex libs from the pristine v3 image
rm -rf $W/pristine && mkdir $W/pristine
CID2=$(docker create --entrypoint /bin/sh dyt/redroid:13.0.0-arm64-fake-wifi -c true)
docker cp $CID2:/system $W/pristine/system
docker rm $CID2 >/dev/null
find $W/pristine/system/apex -maxdepth 2 -type d -name lib | wc -l
for d in $(cd $W/pristine/system/apex && find . -maxdepth 2 -type d -name lib); do
  mkdir -p $W/ot64b/system/apex/$(dirname $d)
  cp -a $W/pristine/system/apex/$d $W/ot64b/system/apex/$d.bak 2>/dev/null || true
  rm -rf $W/ot64b/system/apex/$d
  cp -a $W/pristine/system/apex/$d $W/ot64b/system/apex/ 2>/dev/null || true
done
# also restore /system/lib (32-bit) and /vendor/lib? NO: keep them deleted; only apex restored
ls $W/ot64b/system/bin/app_process32 >/dev/null 2>&1 && echo ap32-present || echo ap32-absent
ls $W/ot64b/system/lib >/dev/null 2>&1 && echo syslib-present || echo syslib-absent-deleted-good
tar -C $W/ot64b -cf $W/j.tar .
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/j.tar $DST | tail -1
rm -f $W/j.tar; rm -rf $W/ot64b $W/pristine
docker rm -f jI >/dev/null 2>&1 || true
# final verify
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker rm -f n64 >/dev/null 2>&1 || true
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0 >/dev/null
sleep 5; PID=$(docker inspect -f "{{.State.Pid}}" n64)
ip link del wlan0 2>/dev/null || true; ip link add wlan0 type dummy; ip link set wlan0 down; ip link set wlan0 netns $PID
sleep 20; nsenter -t $PID -n ip link set wlan0 up 2>/dev/null || true
sleep 150
docker ps --format "{{.Names}} {{.Status}}" | grep n64
docker exec n64 sh -c "getprop sys.boot_completed; echo syslib:; ls /system/lib 2>&1 | head -1; echo ap32:; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi"
