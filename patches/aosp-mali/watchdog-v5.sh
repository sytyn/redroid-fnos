#!/bin/bash
# watchdog v5: one-shot wificond takeover (verified via shim's own /tmp marker)
set -e
W=/path/to/redroid-work
cat > $W/root/vendor/bin/wificond-preload.sh <<'EOF'
#!/system/bin/sh
# redroid fake-wifi: replace the init-managed wifi-domain wificond with a
# shimmed one (fake nl80211 phy via LD_PRELOAD) so the framework's wificond
# binder (same process) serves a fake phy. One-shot: takeover -> verify via
# the shim's own marker (/tmp/wifishim.log) -> exit; init does NOT restart
# this oneshot service, so no wificond churn.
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

# wait until the iface shim script has wlan0 up (wificond exits when wlan0 is down)
i=0
while [ $i -lt 36 ]; do
  ip link show wlan0 2>/dev/null | grep -q "state UNKNOWN\|state UP" && break
  sleep 5; i=$((i+1))
done
ip link show wlan0 2>/dev/null | grep -q "state UNKNOWN\|state UP" || { log "no-wlan0-up"; exit 0; }

stop wificond
for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
sleep 2
stop wificond
rm -f /tmp/wifishim.log
LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond &
child=$!
log "launched pid=$child"
sleep 8
kill -0 $child 2>/dev/null || { log "child exited early"; exit 1; }
log "alive; marker=$(ls /tmp/wifishim.log 2>&1)"
exit 0
EOF
chmod 755 $W/root/vendor/bin/wificond-preload.sh
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
