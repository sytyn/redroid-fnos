#!/bin/bash
# kill only MY test containers (pattern), never production ones
for n in $(docker ps -a --format "{{.Names}}" | grep -E '^(px|chk|n64|n64[a-z0-9]*|c[GHILMNOPQSVZ][0-9]?|r[GHILMNOPQSV][0-9]*|o[0-9]*|t[0-9]*|s[0-9]*|rt[0-9]*|vb|to[0-9]*|x[0-9a-z]*|f64|d64|p64|cZ|cs[0-9a-z]*)$'); do
  docker rm -f $n >/dev/null 2>&1
done
docker ps -a --format "{{.Names}} {{.Status}}"
free -m | head -2
rm -rf /tmp/dq3; mkdir -p /tmp/dq3
docker run -d --name q3 --privileged -v /tmp/dq3:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 90
docker ps --format "{{.Names}} {{.Status}}" | grep q3
docker exec q3 sh -c "getprop sys.boot_completed; echo -n 'syslib:'; ls /system/lib 2>&1|head -1; echo -n 'venlib:'; ls /vendor/lib 2>&1|head -1" 2>&1 | head -4
