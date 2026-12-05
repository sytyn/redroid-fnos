#!/bin/bash
set -e
W=/path/to/redroid-work
python3 - <<'PYEOF'
p = "/path/to/redroid-work/root/vendor/bin/wificond-preload.sh"
s = open(p).read()
old = """    LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
    child=$!
    setprop persist.redroid.wifishim.alive 0
    sleep 6
    if ! kill -0 $child 2>/dev/null; then
      wait $child 2>/dev/null; rc=$?
      log "shim died rc=$rc"
    fi
    continue"""
new = """    LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
    child=$!
    sleep 8
    if ! kill -0 $child 2>/dev/null; then
      wait $child; rc=$?
      log "shim died rc=$rc (127=exec fail, 137=SIGKILL, 139=SIGSEGV)"
    fi
    continue"""
assert old in s, "launch block not found"
s = s.replace(old, new)
open(p, "w").write(s)
print("death diag fixed")
PYEOF
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
