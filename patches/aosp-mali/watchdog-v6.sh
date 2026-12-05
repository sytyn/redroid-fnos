#!/bin/bash
# v6: root watchdog kills wificond, init respawns it inheriting LD_PRELOAD
set -e
W=/path/to/redroid-work
cat > $W/root/vendor/bin/wificond-preload.sh <<'EOF'
#!/system/bin/sh
# redroid fake-wifi: make the init-managed wificond run under the nl80211
# shim. We run as root (can ptrace-kill the wifi-domain wificond), set the
# container-wide LD_PRELOAD property, and kill the plain instance; init
# respawns wificond and the dynamic linker picks up the preload, so the
# respawned daemon gets the fake phy. One-shot: exit after verification.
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

# wait for wlan0 to be up (created/attached host-side; iface script is a
# fallback). The shimmed wificond exits while the iface is down.
i=0
while [ $i -lt 36 ]; do
  ip link show wlan0 2>/dev/null | grep -qE "state (UNKNOWN|UP)" && break
  sleep 5; i=$((i+1))
done
ip link show wlan0 2>/dev/null | grep -qE "state (UNKNOWN|UP)" || { log "no-wlan0-up"; exit 0; }

setprop dalvik.vm.native.monorepo "" 2>/dev/null
export LD_PRELOAD=/data/misc/wifi/wificond_shim.so
log "killing plain wificond for respawn-under-shim"
for p in $(pgrep -x wificond); do kill -9 "$p" 2>/dev/null; done
sleep 6
n=0
for p in $(pgrep -x wificond); do
  if grep -q wificond_shim /proc/$p/maps 2>/dev/null; then n=$((n+1)); fi
done
log "respawned shimmed wificond count=$n"
[ "$n" -ge 1 ] && exit 0
exit 1
EOF
chmod 755 $W/root/vendor/bin/wificond-preload.sh

# LD_PRELOAD via init service env on the wificond service itself is impossible
# cross-domain, so use the global linker env file: /system/etc/ld.preload not
# supported -> use the kernel-agnostic property mechanism below instead.
python3 - <<'PYEOF'
p = "/path/to/redroid-work/root/vendor/etc/init/60-redroid-wifi.rc"
s = open(p).read()
old = """service wifi-shim /vendor/bin/wificond-preload.sh
    class late_start
    user root
    group root wifi net_raw net_admin
    capabilities NET_RAW NET_ADMIN
    disabled
    oneshot"""
new = """service wifi-shim /vendor/bin/wificond-preload.sh
    class late_start
    user root
    group root wifi net_raw net_admin
    capabilities NET_RAW NET_ADMIN
    disabled
    oneshot

# global preload for every process started by init afterwards (wificond respawn)
on property:ro.boot.redroid_fake_wifi=1
    export LD_PRELOAD /data/misc/wifi/wificond_shim.so"""
assert old in s
if "export LD_PRELOAD" not in s:
    s = s.replace(old, new)
    open(p, "w").write(s)
print("rc: global LD_PRELOAD export")
PYEOF
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt
