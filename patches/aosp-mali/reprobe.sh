#!/bin/bash
W=/path/to/redroid-work
for t in test-repack test-taronly test-verbatim 13.0.0-arm64-fake-wifi 13.0.0-arm64-only-fake-wifi; do
  I=$(docker images -q dyt/redroid:$t | head -1)
  if [ -z "$I" ]; then echo "$t: NO-IMAGE"; continue; fi
  rm -rf /tmp/dpx; mkdir -p /tmp/dpx
  docker rm -f px >/dev/null 2>&1 || true
  docker run -d --name px --privileged -v /tmp/dpx:/data dyt/redroid:$t androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null 2>&1
  sleep 25
  S=$(docker ps --format "{{.Names}} {{.Status}}" | grep -w px || echo DEAD)
  echo "$t: $S"
  docker rm -f px >/dev/null 2>&1 || true
done
