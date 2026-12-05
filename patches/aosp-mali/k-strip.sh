#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# K: pristine P + delete ONLY system/lib and vendor/lib (apex untouched)
rm -rf $W/K && cp -a $W/P $W/K
rm -rf $W/K/system/lib $W/K/vendor/lib
tar -C $W/K -cf $W/k.tar .
docker rmi dyt/redroid:test-K >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/k.tar dyt/redroid:test-K | tail -1
rm -f $W/k.tar
docker rm -f rK >/dev/null 2>&1 || true; rm -rf /tmp/drK; mkdir -p /tmp/drK
docker run -d --name rK --privileged -v /tmp/drK:/data dyt/redroid:test-K androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 60
docker ps --format "{{.Names}} {{.Status}}" | grep rK || echo rK-dead
