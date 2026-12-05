#!/bin/bash
rm -rf /tmp/dq6; mkdir -p /tmp/dq6
docker rm -f q6 >/dev/null 2>&1 || true
BEFORE=$(dmesg | wc -l)
docker run -d --name q6 --privileged -v /tmp/dq6:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 45
docker ps --format "{{.Status}}" | grep -q Running && echo q6-running || echo q6-dead
docker logs q6 2>&1 | tail -10
dmesg | tail -n +$((BEFORE+1)) | grep -E "powerctl|shutdown|reboot|Reboot|panic|Panic|FATAL|property" | head -30
