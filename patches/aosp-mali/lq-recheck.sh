#!/bin/bash
W=/path/to/redroid-work
for t in test-L test-Q test-verbatim test-taronly 13.0.0-arm64-fake-wifi 13.0.0-arm64-only-fake-wifi test-R test-S2; do
  docker rm -f chk >/dev/null 2>&1 || true
  rm -rf /tmp/dchk; mkdir -p /tmp/dchk
  timeout 70 docker run -d --name chk --privileged -v /tmp/dchk:/data dyt/redroid:$t androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null 2>&1
  sleep 45
  S=$(docker ps --format "{{.Names}} {{.Status}}" | grep -w chk || echo DEAD)
  echo "$t: $S"
  docker rm -f chk >/dev/null 2>&1 || true
done
