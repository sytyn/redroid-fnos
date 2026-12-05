#!/bin/bash
W=/path/to/redroid-work
# repack of L (good baseline re-check) + repack of Q2 (system+vendor lib del)
tar -C $W/L -cf $W/L.tar .
docker rmi dyt/redroid:test-L >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/L.tar dyt/redroid:test-L | tail -1
rm -f $W/L.tar
tar -C $W/Q -cf $W/Q.tar .
docker rmi dyt/redroid:test-Q >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/Q.tar dyt/redroid:test-Q | tail -1
rm -f $W/Q.tar
docker rm -f rL2 rQ3 >/dev/null 2>&1 || true; rm -rf /tmp/drL2 /tmp/drQ3; mkdir -p /tmp/drL2 /tmp/drQ3
docker run -d --name rL2 --privileged -v /tmp/drL2:/data dyt/redroid:test-L androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rQ3 --privileged -v /tmp/drQ3:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 90
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rL2|rQ3"
