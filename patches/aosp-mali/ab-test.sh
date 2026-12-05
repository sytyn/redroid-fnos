#!/bin/bash
W=/path/to/redroid-work
# A) cur extract -> repack -> import = should boot
docker rmi dyt/redroid:test-A >/dev/null 2>&1 || true
rm -rf $W/tA && mkdir $W/tA
tar -C $W/tA -xf $W/cur.tar
tar -C $W/tA -cf $W/tA.tar .
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/tA.tar dyt/redroid:test-A | tail -1
rm -f $W/tA.tar; rm -rf $W/tA
# B) A + delete ONLY system/lib
docker rmi dyt/redroid:test-B >/dev/null 2>&1 || true
rm -rf $W/tB && mkdir $W/tB
tar -C $W/tB -xf $W/cur.tar
rm -rf $W/tB/system/lib
tar -C $W/tB -cf $W/tB.tar .
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/tB.tar dyt/redroid:test-B | tail -1
rm -f $W/tB.tar; rm -rf $W/tB
# boot both
docker rm -f tA tB >/dev/null 2>&1 || true
rm -rf /tmp/dtA /tmp/dtB; mkdir -p /tmp/dtA /tmp/dtB
docker run -d --name tA --privileged -v /tmp/dtA:/data dyt/redroid:test-A androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name tB --privileged -v /tmp/dtB:/data dyt/redroid:test-B androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 80
docker ps --format "{{.Names}} {{.Status}}" | grep -E "tA|tB"
