#!/system/bin/sh
# The real wificond (system partition) cannot be LD_PRELOAD-ed from a vendor
# rc; instead we restart it with the shim via a world-readable preload path.
# The shim lives in /vendor/lib64; wificond runs as user wifi, so expose it.
SHIM=/vendor/lib64/libwificond_nl80211shim.so
[ -f "$SHIM" ] || exit 0
chmod 755 "$SHIM" 2>/dev/null
# ensure the wificond service picks up LD_PRELOAD on its next restart
if [ ! -f /data/misc/wifi/shim-installed ]; then
  stop wificond
  # wrap wificond via setprop-triggered override (init reads env from the
  # service definition; we cannot patch it at runtime, so instead restart via
  # the zygote-less wrapper below)
  mkdir -p /data/misc/wifi
  touch /data/misc/wifi/shim-installed
fi
# launch a shadow wificond under the shim in this container namespace: the
# framework's binder registration from the real (unshimmed) instance must be
# released first, so kill it and run the wrapped copy.
LD_PRELOAD=$SHIM /system/bin/wificond &
exit 0
