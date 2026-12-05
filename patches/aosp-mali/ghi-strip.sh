#!/bin/bash
W=/path/to/redroid-work
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
# G: repack + LIVE EXEC delete /system/lib ONLY -> commit
docker rm -f cG >/dev/null 2>&1 || true
docker run -d --name cG --privileged --entrypoint /bin/sh dyt/redroid:test-verbatim -c 'sleep 100000' >/dev/null
sleep 3
docker exec cG ls /bin/sh /system/lib >/dev/null && echo cG-runs
docker exec cG sh -c 'rm -rf /system/lib; echo g-stripped'
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' cG dyt/redroid:test-G | tail -1
docker rm -f cG >/dev/null
# H: G + delete /vendor/lib
docker rm -f cH >/dev/null 2>&1 || true
docker run -d --name cH --privileged --entrypoint /bin/sh dyt/redroid:test-G -c 'sleep 100000' >/dev/null
sleep 3
docker exec cH ls /bin/sh >/dev/null && echo cH-runs
docker exec cH sh -c 'rm -rf /vendor/lib; echo h-stripped'
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' cH dyt/redroid:test-H | tail -1
docker rm -f cH >/dev/null
# I: H + delete apex lib dirs
docker rm -f cI >/dev/null 2>&1 || true
docker run -d --name cI --privileged --entrypoint /bin/sh dyt/redroid:test-H -c 'sleep 100000' >/dev/null
sleep 3
docker exec cI ls /bin/sh >/dev/null && echo cI-runs
docker exec cI sh -c 'find /system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null; echo i-stripped'
docker commit --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' cI $DST | tail -1
docker rm -f cI >/dev/null
# boot G,H,I
docker rm -f gH hH iH >/dev/null 2>&1 || true
for v in G H I; do rm -rf /tmp/d$v; mkdir -p /tmp/d$v; done
docker run -d --name rG --privileged -v /tmp/dG:/data dyt/redroid:test-G androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rH --privileged -v /tmp/dH:/data dyt/redroid:test-H androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name rI --privileged -v /tmp/dI:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 80
docker ps --format "{{.Names}} {{.Status}}" | grep -E "rG|rH|rI"
