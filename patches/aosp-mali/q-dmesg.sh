#!/bin/bash
# run Q, capture the dmesg lines of its lifetime (init panics print to kmsg)
rm -rf /tmp/dq4; mkdir -p /tmp/dq4
docker rm -f q4 >/dev/null 2>&1 || true
BEFORE=$(dmesg | wc -l)
docker run -d --name q4 --privileged -v /tmp/dq4:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 30
docker ps --format "{{.Status}}" | grep -q Running || echo "q4 dead"
AFTER=$(dmesg | wc -l)
echo "== new kmsg lines (last 60):"
dmesg | tail -n $((AFTER-BEFORE)) | tail -60
