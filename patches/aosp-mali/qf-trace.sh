#!/bin/bash
rm -rf /tmp/dqf; mkdir -p /tmp/dqf
docker rm -f qf >/dev/null 2>&1 || true
timeout 200 docker run -d --name qf --privileged -v /tmp/dqf:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
for i in 1 2 3 4 5 6; do
  sleep 25
  S=$(docker ps --format "{{.Status}}" | grep -q Running && echo running || echo DEAD)
  echo "t=$((i*25))s: $S"
  if [ "$S" = "running" ]; then
    docker exec qf sh -c "getprop sys.boot_completed; getprop init.svc.zygote 2>/dev/null" 2>/dev/null | head -2
  else
    docker inspect qf --format "EXIT={{.State.ExitCode}}"
    break
  fi
done
# grab logcat of the dying boot
docker exec qf sh -c "logcat -d -t 300" 2>/dev/null | tail -30
docker rm -f qf >/dev/null 2>&1 || true
