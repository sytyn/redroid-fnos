#!/bin/bash
# diagnose the broken only64 image rootfs
set -e
ID=$(docker images -q dyt/redroid:13.0.0-arm64-only-fake-wifi)
CID=$(docker create $ID true)
docker export $CID > /tmp/cur.tar
docker rm $CID >/dev/null
echo "bin/ entries: $(tar -tf /tmp/cur.tar | grep -cE '^bin/')"
echo "vendor/bin/hw/ entries: $(tar -tf /tmp/cur.tar | grep -cE '^vendor/bin/hw/')"
tar -tf /tmp/cur.tar | grep -m3 -E '^(bin/sh|vendor/bin/hw/wifisupp-stub|init)$' || echo "key files missing"
tar -tvf /tmp/cur.tar | grep -m2 '^l' | head -2
ls -la /path/to/redroid-work/new-rootfs.tar
tar -tf /path/to/redroid-work/new-rootfs.tar | grep -cE '^\./bin/'
