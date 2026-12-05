#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# rebuild candidate trees
rm -rf $W/Q && cp -a $W/P $W/Q
rm -rf $W/Q/system/lib $W/Q/vendor/lib
rm -rf $W/S && cp -a $W/Q $W/S
rm -rf $W/S/system/apex/com.android.runtime/lib
tar -C $W/Q -cf $W/q2.tar .; tar -C $W/S -cf $W/s2.tar .
docker rmi dyt/redroid:test-Q2 >/dev/null 2>&1 || true
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/q2.tar dyt/redroid:test-Q2 | tail -1
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/s2.tar $DST | tail -1
rm -f $W/q2.tar $W/s2.tar
docker rm -f rQ2 rS2 >/dev/null 2>&1 || true
rm -rf /tmp/drQ2 /tmp/drS2; mkdir -p /tmp/drQ2 /tmp/drS2
docker run -d --name rQ2 --privileged -v /tmp/drQ2:/data dyt/redroid:test-Q2 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rS2 --privileged -v /tmp/drS2:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 75
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rQ2|rS2"
