#!/bin/bash
for i in 1 2 3; do
  rm -rf /tmp/dq$i; mkdir -p /tmp/dq$i
  docker rm -f qd >/dev/null 2>&1 || true
  docker run -d --name qd --privileged -v /tmp/dq$i:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
  sleep 90
  echo "try$i: $(docker ps --format '{{.Status}}' | grep -q Running && echo UP || echo DEAD)"
  docker rm -f qd >/dev/null 2>&1 || true
done
