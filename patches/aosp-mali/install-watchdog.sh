#!/bin/bash
# final watchdog script -> image
set -e
W=/path/to/redroid-work
F=$W/root/vendor/bin/wificond-preload.sh
cat > $F <<'EOF'
#!/system/bin/sh
# redroid fake-wifi: keep a shimmed wificond as the only wificond instance.
# The init-managed wifi-domain wificond registers android.system.wifi.keystore
# first and the framework resolves wificond via the same process; kill it and
# run our own LD_PRELOAD shim instance (fake nl80211 phy) in its place.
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
  # (re)launch shim when it's missing, or when a plain instance showed up after
  # we had one (init restart) and our shim died
  if [ "$has_shim" = "0" ]; then
    log "launch (other=$has_other)"
    stop wificond
    for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
    sleep 2
    stop wificond
    LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
    sleep 6
    continue
  fi
  # shim alive: purge plain instances so init eventually tracks ours
  if [ "$has_other" = "1" ]; then
    log "purge plain"
    stop wificond
    for p in $(pgrep -x wificond); do
      grep -q wificond_shim /proc/$p/maps 2>/dev/null || kill -9 "$p" 2>/dev/null
    done
  fi
  sleep 6
done
EOF
chmod 755 $F
echo "watchdog v2 installed"
