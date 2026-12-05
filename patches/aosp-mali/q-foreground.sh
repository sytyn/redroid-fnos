#!/bin/bash
rm -rf /tmp/dq; mkdir -p /tmp/dq
timeout 40 docker run --rm --privileged -v /tmp/dq:/data dyt/redroid:test-Q androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false 2>&1 | head -40
echo "=== EXIT: $?"
dmesg 2>/dev/null | tail -8
