#!/system/bin/sh
# redroid fake-wifi: relaunch wificond under the nl80211 shim when
# androidboot.redroid_fake_wifi=1 (container has no real wiphy).
# The init-managed wifi-domain wificond holds the android.system.wifi.keystore
# HIDL name and answers binder calls without the shim; the framework resolves
# wificond via that name, so we must kill it and (re)exec a shimmed one that
# takes over the name. Watchdog loop keeps the shimmed instance dominant.
log() { echo "wificond-preload: $*" >> /dev/kmsg; }

[ "$(getprop ro.boot.redroid_fake_wifi)" = "1" ] || { log "prop-off"; exit 0; }
mkdir -p /data/misc/wifi
if [ ! -f /data/misc/wifi/wificond_shim.so ]; then
  cp /vendor/lib64/libwificond_nl80211shim.so /data/misc/wifi/wificond_shim.so 2>/dev/null
  chmod 644 /data/misc/wifi/wificond_shim.so 2>/dev/null
fi
[ -f /data/misc/wifi/wificond_shim.so ] || { log "no-shim"; exit 0; }

launch() {
  stop wificond
  for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
  sleep 2
  stop wificond
  LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
  sleep 6
}

while :; do
  shim_pids=0
  other_pids=0
  for p in $(pgrep -x wificond); do
    if grep -q wificond_shim /proc/$p/maps 2>/dev/null; then
      shim_pids=$((shim_pids+1))
    else
      other_pids=$((other_pids+1))
    fi
  done
  if [ "$shim_pids" = "0" ]; then
    # no shimmed instance (boot early phase, or our wificond died): force one
    log "launch (other=$other_pids)"
    launch
    continue
  fi
  # shim exists: only clear plain instances once, quietly (init may re-spawn;
  # a leftover plain wificond is harmless for service lookup after the shim
  # took the HIDL name, and the next no-shim cycle cleans it anyway)
  if [ "$other_pids" != "0" ]; then
    log "clearing plain instances"
    stop wificond
    for p in $(pgrep -x wificond); do
      grep -q wificond_shim /proc/$p/maps 2>/dev/null || kill -9 "$p" 2>/dev/null
    done
  fi
  sleep 6
done
