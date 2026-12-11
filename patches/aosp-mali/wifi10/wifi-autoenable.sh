#!/system/bin/sh
# redroid fake-wifi: turn Wi-Fi on after boot when the fake stack is enabled.
# Android 10's `cmd wifi` has no status/set-wifi-enabled commands; use the
# legacy `svc wifi enable` and poll dumpsys.
log() { echo "wifi-autoenable: $*" >> /dev/kmsg; }

[ "$(getprop ro.boot.redroid_fake_wifi)" = "1" ] || { log "prop-off"; exit 0; }
[ "$(getprop sys.boot_completed)" = "1" ] || { log "boot-not-complete"; exit 0; }

if dumpsys wifi 2>/dev/null | grep -q "Wi-Fi is enabled"; then
  setprop sys.redroid.wifi_autoenabled 1
  log "already-enabled"
  exit 0
fi

# give wificond-preload/supplicant a moment to take over
sleep 5

for i in $(seq 1 30); do
  svc wifi enable >/dev/null 2>&1
  sleep 2
  if dumpsys wifi 2>/dev/null | grep -q "Wi-Fi is enabled"; then
    setprop sys.redroid.wifi_autoenabled 1
    log "enabled"
    exit 0
  fi
done

log "failed"
exit 0
