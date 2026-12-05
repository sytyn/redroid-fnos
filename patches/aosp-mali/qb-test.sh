#!/bin/bash
W=/path/to/redroid-work
# Q2b = Q + empty /system/lib + /vendor/lib dirs
rm -rf $W/Qb && cp -a $W/Q $W/Qb
mkdir -p $W/Qb/system/lib $W/Qb/vendor/lib
touch $W/Qb/system/lib/.keep $W/Qb/vendor/lib/.keep
tar -C $W/Qb -cf $W/qb.tar .
docker rmi dyt/redroid:test-Qb >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/qb.tar dyt/redroid:test-Qb | tail -1
rm -f $W/qb.tar; rm -rf $W/Qb
rm -rf /tmp/dqb; mkdir -p /tmp/dqb
docker rm -f rqb >/dev/null 2>&1 || true
docker run -d --name rqb --privileged -v /tmp/dqb:/data dyt/redroid:test-Qb androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 60
docker ps --format "{{.Names}} {{.Status}}" | grep rqb || echo rqb-dead
