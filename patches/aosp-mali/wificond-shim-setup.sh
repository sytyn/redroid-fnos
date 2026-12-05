#!/system/bin/sh
# One-time (per boot) setup for the wificond nl80211 shim:
# the shim is LD_PRELOADed, but Android's linker blocks DT_NEEDED libs from
# /data; a world-writable dlopen-able directory under /data works.
SHIMDIR=/data/misc/wifi/shim
mkdir -p "$SHIMDIR"
chmod 777 "$SHIMDIR"
if [ ! -f "$SHIMDIR/libwificond_nl80211shim_helper.so" ]; then
  cp /system/lib64/libwificond_nl80211shim.so "$SHIMDIR/libwificond_nl80211shim_helper.so" 2>/dev/null
  chmod 644 "$SHIMDIR/libwificond_nl80211shim_helper.so"
fi
exit 0
