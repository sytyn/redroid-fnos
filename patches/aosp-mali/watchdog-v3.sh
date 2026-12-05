#!/bin/bash
# watchdog v3: self-terminate (exit 0) once a shimmed wificond is verified
set -e
W=/path/to/redroid-work
cat > $W/root/vendor/bin/wificond-preload.sh <<'EOF'
#!/system/bin/sh
# redroid fake-wifi: replace the init-managed wifi-domain wificond with a
# shimmed one (fake nl80211 phy via LD_PRELOAD). The plain instance registers
# android.system.wifi.keystore first and the framework resolves wificond by
# that process, so the shim must take it over. Once verified, this script
# exits 0 and stops itself; the watchdog only returns if wificond dies.
log() {
  echo "$(date -u +%H:%M:%S) preload: $*" >> /data/misc/wifi/preload.log 2>/dev/null
}

[ "$(getprop ro.boot.redroid_fake_wifi)" = "1" ] || { log "prop-off"; exit 0; }
mkdir -p /data/misc/wifi
if [ ! -f /data/misc/wifi/wificond_shim.so ]; then
  cp /vendor/lib64/libwificond_nl80211shim.so /data/misc/wifi/wificond_shim.so 2>/dev/null
  chmod 644 /data/misc/wifi/wificond_shim.so 2>/dev/null
fi
[ -f /data/misc/wifi/wificond_shim.so ] || { log "no-shim"; exit 0; }

while :; do
  has_shim=0; has_other=0
  for p in $(pgrep -x wificond); do
    grep -q wificond_shim /proc/$p/maps 2>/dev/null && has_shim=1 || has_other=1
  done
  # plain instance while no shim: replace it now
  if [ "$has_shim" = "0" ]; then
    log "launch (other=$has_other)"
    stop wificond
    for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
    sleep 2
    stop wificond
    LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
    child=$!
    sleep 6
    if ! kill -0 $child 2>/dev/null; then
      wait $child 2>/dev/null; rc=$?
      log "shim died rc=$rc"
    fi
    continue
  fi
  # shim is up: purge the plain instance; stop wificond so init cannot revive it
  if [ "$has_other" = "1" ]; then
    log "purge plain"
    stop wificond
    for p in $(pgrep -x wificond); do
      grep -q wificond_shim /proc/$p/maps 2>/dev/null || kill -9 "$p" 2>/dev/null
    done
  fi
  # success: shim verified, no plain instances, wificond stopped in init
  if [ "$has_other" = "0" ] && [ "$has_shim" = "1" ]; then
    log "stable; exiting"
    exit 0
  fi
  sleep 6
done
EOF
chmod 755 $W/root/vendor/bin/wificond-preload.sh
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
