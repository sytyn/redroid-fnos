#!/bin/bash
W=/path/to/redroid-work
# N: L + delete framework/arm
rm -rf $W/N && cp -a $W/L $W/N
rm -rf $W/N/system/framework/arm
tar -C $W/N -cf $W/n.tar .
docker rmi dyt/redroid:test-N >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/n.tar dyt/redroid:test-N | tail -1
rm -f $W/n.tar
# O: N + delete apex lib dirs (ALL)
rm -rf $W/O && cp -a $W/N $W/O
find $W/O/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
tar -C $W/O -cf $W/o.tar .
docker rmi dyt/redroid:test-O >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/o.tar dyt/redroid:test-O | tail -1
rm -f $W/o.tar
# P2: O + delete system/lib (FINAL = full strip)
rm -rf $W/P2 && cp -a $W/O $W/P2
rm -rf $W/P2/system/lib
tar -C $W/P2 -cf $W/p2.tar .
docker rmi dyt/redroid:13.0.0-arm64-only-fake-wifi >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/p2.tar dyt/redroid:13.0.0-arm64-only-fake-wifi | tail -1
rm -f $W/p2.tar
docker rm -f rN rO rP2 >/dev/null 2>&1 || true
for v in rN rO rP2; do rm -rf /tmp/d$v; mkdir -p /tmp/d$v; done
docker run -d --name rN --privileged -v /tmp/drN:/data dyt/redroid:test-N androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rO --privileged -v /tmp/drO:/data dyt/redroid:test-O androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rP2 --privileged -v /tmp/drP2:/data dyt/redroid:13.0.0-arm64-only-fake-wifi androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 80
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rN|rO|rP2"
