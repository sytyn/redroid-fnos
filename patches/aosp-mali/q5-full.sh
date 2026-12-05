#!/bin/bash
rm -rf /tmp/dq5; mkdir -p /tmp/dq5
docker rm -f q5 >/dev/null 2>&1 || true
BEFORE=$(dmesg | wc -l)
docker run -d --name q5 --privileged -v /tmp/dq5:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 40
dmesg | tail -n +$((BEFORE+1)) > /tmp/q5-kmsg.txt
wc -l /tmp/q5-kmsg.txt
echo "== first 40 new lines:"
head -40 /tmp/q5-kmsg.txt
echo "== powerctl/shutdown/panic lines:"
grep -nE "powerctl|shutdown|panic|reboot|ctl.stop|property_service|Failed|failed" /tmp/q5-kmsg.txt | head -20
