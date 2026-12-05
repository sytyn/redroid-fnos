#!/bin/bash
set -e
W=/path/to/redroid-work
python3 - <<'PYEOF'
p="/path/to/redroid-work/root/vendor/bin/wificond-preload.sh"
s=open(p).read()
old="""  has_shim=0; has_other=0
  for p in $(pgrep -x wificond); do
    grep -q wificond_shim /proc/$p/maps 2>/dev/null && has_shim=1 || has_other=1
  done"""
new="""  has_shim=0; has_other=0
  for p in $(pgrep -x wificond); do
    grep -q wificond_shim /proc/$p/maps 2>/dev/null && has_shim=1 || has_other=1
  done
  [ "$DIAG" = "1" ] && log "scan shim=$has_shim other=$has_other pids=[$(pgrep -x wificond | tr '\\n' ' ')]"
  DIAG=1"""
assert old in s
s=s.replace(old,new)
open(p,"w").write(s)
print("scan diag added")
PYEOF
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
