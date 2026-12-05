#!/bin/bash
rm -rf /tmp/dq2; mkdir -p /tmp/dq2
docker rm -f q2 >/dev/null 2>&1 || true
docker run -d --name q2 --privileged -v /tmp/dq2:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memdf=false androidboot.use_memfd=false >/dev/null
sleep 60
docker ps --format "{{.Names}} {{.Status}}" | grep q2
docker exec q2 sh -c "getprop sys.boot_completed; echo -n 'syslib:'; ls /system/lib 2>&1 | head -1; echo -n 'venlib:'; ls /vendor/lib 2>&1 | head -1" 2>&1 | head -5
docker rm -f q2 >/dev/null 2>&1 || true
