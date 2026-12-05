#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# R = L + delete runtime/lib + framework/arm (keep /system/lib)
rm -rf $W/R && cp -a $W/L $W/R
rm -rf $W/R/system/apex/com.android.runtime/lib $W/R/system/framework/arm
tar -C $W/R -cf $W/r.tar .
docker rmi dyt/redroid:test-R >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/r.tar dyt/redroid:test-R | tail -1
rm -f $W/r.tar
docker rm -f rR >/dev/null 2>&1 || true; rm -rf /tmp/drR; mkdir -p /tmp/drR
docker run -d --name rR --privileged -v /tmp/drR:/data dyt/redroid:test-R androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 65; docker ps --format "{{.Names}} {{.Status}}" | grep rR || echo rR-dead
