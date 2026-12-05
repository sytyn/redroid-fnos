#!/bin/bash
set -x
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
docker rm -f n64 >/dev/null 2>&1 || true
rm -rf /path/to/redroid-13m/dataN64; mkdir -p /path/to/redroid-13m/dataN64
docker run -d --name n64 --privileged -v /path/to/redroid-13m/dataN64:/data $DST androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false androidboot.redroid_fake_wifi=1 ro.adb.secure=0
sleep 15
docker inspect n64 --format 'EXIT={{.State.ExitCode}} RUNNING={{.State.Running}} ERR={{.State.Error}}'
docker logs n64 2>&1 | tail -8
