#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# Q: L + delete system/lib ONLY, KEEP framework/arm and apex libs
rm -rf $W/Q && cp -a $W/L $W/Q
rm -rf $W/Q/system/lib
tar -C $W/Q -cf $W/q.tar .
docker rmi dyt/redroid:test-Q >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/q.tar dyt/redroid:test-Q | tail -1
rm -f $W/q.tar
docker rm -f rQ >/dev/null 2>&1 || true; rm -rf /tmp/drQ; mkdir -p /tmp/drQ
docker run -d --name rQ --privileged -v /tmp/drQ:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 75
docker ps --format "{{.Names}} {{.Status}}" | grep rQ || echo rQ-dead
