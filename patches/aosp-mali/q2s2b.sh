#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# rebuild candidate trees from P (pristine) with EXACT deletions
rm -rf $W/Q2 $W/S2 && mkdir $W/Q2 $W/S2
tar -C $W/Q2 -xf $W/cur.tar
tar -C $W/S2 -xf $W/cur.tar
# Q2 = delete system/lib + vendor/lib only
rm -rf $W/Q2/system/lib $W/Q2/vendor/lib
# S2 = Q2 + delete runtime/lib only
rm -rf $W/S2/system/lib $W/S2/vendor/lib $W/S2/system/apex/com.android.runtime/lib
# verify
ls $W/Q2/system/apex/com.android.runtime/lib >/dev/null 2>&1 && echo "Q2 runtime-lib-kept"
ls $W/S2/system/apex/com.android.runtime/lib >/dev/null 2>&1 || echo "S2 runtime-lib-deleted"
tar -C $W/Q2 -cf $W/Q2.tar .; tar -C $W/S2 -cf $W/S2.tar .
docker rmi dyt/redroid:test-Q2 >/dev/null 2>&1 || true
docker rmi $DST >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/Q2.tar dyt/redroid:test-Q2 | tail -1
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/S2.tar $DST | tail -1
rm -f $W/Q2.tar $W/S2.tar; rm -rf $W/Q2 $W/S2
docker rm -f rQ2 rS2 >/dev/null 2>&1 || true; rm -rf /tmp/drQ2 /tmp/drS2; mkdir -p /tmp/drQ2 /tmp/drS2
docker run -d --name rQ2 --privileged -v /tmp/drQ2:/data dyt/redroid:test-Q2 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rS2 --privileged -v /tmp/drS2:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 90
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rQ2|rS2"
