#!/bin/bash
# add file logging to preload watchdog, rebuild image
set -e
W=/path/to/redroid-work
F=$W/root/vendor/bin/wificond-preload.sh
python3 - <<'PYEOF'
p="/path/to/redroid-work/root/vendor/bin/wificond-preload.sh"
s=open(p).read()
old='log() { echo "wificond-preload: $*" >> /dev/kmsg; }'
new='''log() {
  echo "$(date -u +%H:%M:%S) preload: $*" >> /data/misc/wifi/preload.log 2>/dev/null
  echo "wificond-preload: $*" >> /dev/kmsg 2>/dev/null
}'''
assert old in s, "log fn not found"
if new not in s:
    s = s.replace(old, new)
    open(p,"w").write(s)
print("logging added")
PYEOF
rm -f $W/new-rootfs.tar
tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo imported
