#!/bin/bash
# debug-only64: import v3 export-tree verbatim (no strip/fix) -> if this boots, strip is the culprit
set -e
W=/path/to/redroid-work
REF=$W/v3tree
rm -rf $REF && mkdir -p $REF
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -C $REF -xf -
docker rm $CID >/dev/null
tar -C $REF -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:test-verbatim >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:test-verbatim | tail -1
rm -rf $REF
docker rm -f vb >/dev/null 2>&1 || true; rm -rf /tmp/dvb; mkdir -p /tmp/dvb
docker run -d --name vb --privileged -v /tmp/dvb:/data dyt/redroid:test-verbatim androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 120
docker ps --format "{{.Names}} {{.Status}}" | grep vb
docker exec vb sh -c "getprop sys.boot_completed" 2>&1 | head -1
