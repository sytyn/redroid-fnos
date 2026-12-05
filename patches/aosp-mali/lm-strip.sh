#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# L: pristine + delete ONLY vendor/lib
rm -rf $W/L && cp -a $W/P $W/L
rm -rf $W/L/vendor/lib
tar -C $W/L -cf $W/l.tar .
docker rmi dyt/redroid:test-L >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/l.tar dyt/redroid:test-L | tail -1
rm -f $W/l.tar
# M: P + delete apex com.android.runtime/lib (32-bit bionic) only
rm -rf $W/M && cp -a $W/P $W/M
rm -rf $W/M/system/apex/com.android.runtime/lib
tar -C $W/M -cf $W/m.tar .
docker rmi dyt/redroid:test-M >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/m.tar dyt/redroid:test-M | tail -1
rm -f $W/m.tar
docker rm -f rL rM >/dev/null 2>&1 || true; rm -rf /tmp/drL /tmp/drM; mkdir -p /tmp/drL /tmp/drM
docker run -d --name rL --privileged -v /tmp/drL:/data dyt/redroid:test-L androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rM --privileged -v /tmp/drM:/data dyt/redroid:test-M androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 70
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rL|rM"
