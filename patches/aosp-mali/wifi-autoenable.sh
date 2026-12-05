#!/system/bin/sh
# redroid fake-wifi: turn Wi-Fi on after boot when the fake stack is enabled.
# The framework may persist Wi-Fi as off after the first boot; this makes a
# fresh /data instance usable without a manual "cmd wifi set-wifi-enabled".
log() { echo "wifi-autoenable: $*" >> /dev/kmsg; }

[ "$(getprop ro.boot.redroid_fake_wifi)" = "1" ] || { log "prop-off"; exit 0; }
[ "$(getprop sys.boot_completed)" = "1" ] || { log "boot-not-complete"; exit 0; }

# Wait for the wifi service (it can appear after sys.boot_completed).
for i in $(seq 1 30); do
  cmd wifi status >/dev/null 2>&1 && break
  sleep 2
done
# give wificond-preload/supplicant a moment to take over
sleep 5

for i in $(seq 1 30); do
  if cmd wifi set-wifi-enabled enabled >/dev/null 2>&1; then
    setprop sys.redroid.wifi_autoenabled 1
    log "enabled"
    exit 0
  fi
  sleep 2
done

log "failed"
exit 0
