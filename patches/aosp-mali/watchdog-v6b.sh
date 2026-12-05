#!/bin/bash
# v6b: watchdog execs wificond itself (root), then verifies + exits;
# rc has an on-property restart hook if the shimmed daemon ever dies.
set -e
W=/path/to/redroid-work
cat > $W/root/vendor/bin/wificond-preload.sh <<'EOF'
#!/system/bin/sh
# redroid fake-wifi: run wificond under the nl80211 shim (fake phy) as root.
# One-shot; if the daemon dies later, the rc on-property hook restarts us.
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

# wait for wlan0 up (host moves the dummy in; iface script is fallback)
i=0
while [ $i -lt 36 ]; do
  ip link show wlan0 2>/dev/null | grep -qE "state (UNKNOWN|UP)" && break
  sleep 5; i=$((i+1))
done
ip link show wlan0 2>/dev/null | grep -qE "state (UNKNOWN|UP)" || { log "no-wlan0-up"; exit 0; }

stop wificond
for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
sleep 2
stop wificond
log "exec shimmed wificond as root"
cd /
exec env LD_PRELOAD=/data/misc/wifi/wificond_shim.so /system/bin/wificond
EOF
chmod 755 $W/root/vendor/bin/wificond-preload.sh

cat > $W/root/vendor/etc/init/60-redroid-wifi.rc <<'EOF'
# Fake Wi-Fi (androidboot.redroid_fake_wifi=1):
#  * wificond relaunched under the nl80211 shim (root: ptrace-kill the plain one)
#  * AIDL supplicant stub started here (also via class hal)
#  * wlan0 normally moved in host-side; wifi-iface-setup is the fallback
service wifi-shim /vendor/bin/wificond-preload.sh
    class late_start
    user root
    group root wifi net_raw net_admin
    capabilities NET_RAW NET_ADMIN
    disabled
    oneshot

# (no auto-restart hook here: a property trigger cannot be re-fired once the
# property value stops changing; the boot_completed trigger covers cold boot,
# the framework tolerates wificond restarts)

service wifi-iface-setup /system/bin/sh /vendor/bin/wifi-iface-setup.sh
    class late_start
    user root
    group root
    disabled
    oneshot

on property:sys.boot_completed=1 && property:ro.boot.redroid_fake_wifi=1
    setprop wifi.interface wlan0
    start wifisupp-stub
    start wifi-iface-setup
    start wifi-shim
EOF
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
