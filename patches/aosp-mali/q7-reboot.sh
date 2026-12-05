#!/bin/bash
rm -rf /tmp/dq7; mkdir -p /tmp/dq7
docker rm -f q7 >/dev/null 2>&1 || true
docker run -d --name q7 --privileged -v /tmp/dq7:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 45
docker rm -f q7 >/dev/null 2>&1 || true
sleep 1
dmesg | grep -E "init|powerctl|reboot|shutdown|sysctl" > /tmp/q7-kmsg.txt
tail -80 /tmp/q7-kmsg.txt
