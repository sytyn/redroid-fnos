#!/bin/sh
# redroid fake-WiFi host-side setup: create a dummy wlan0 in the container's
# network namespace so the framework has a real iface (the vendor HAL is a
# stub; wificond runs with libnl stubbed out).
#
# Usage: sh fake-wifi-setup.sh [container-name]     (default redroid-13aosp)
# Run on the fnOS host as root (sudo sh ...). Idempotent.
CID_NAME="${1:-redroid-13aosp}"
PID=$(docker inspect -f '{{.State.Pid}}' "$CID_NAME" 2>/dev/null)
[ -n "$PID" ] || { echo "container $CID_NAME not running" >&2; exit 1; }

if nsenter -t "$PID" -n ip link show wlan0 >/dev/null 2>&1; then
  nsenter -t "$PID" -n ip link set wlan0 up 2>/dev/null
  echo "wlan0 already present in $CID_NAME"
  exit 0
fi

# Create a dummy device in the host netns, move it into the container and
# rename it there.  Do not rely on modprobe/numdummies: the dummy module is
# usually already loaded, and `ip link add ... type dummy` also autoloads it.
ip link show redwdummy >/dev/null 2>&1 && ip link del redwdummy 2>/dev/null
ip link add redwdummy type dummy 2>/dev/null || {
  # Fall back to the module parameter path on kernels without rtnetlink
  # autoload.  dummy0 may be the name the module creates.
  modprobe dummy 2>/dev/null || true
  ip link show dummy0 >/dev/null 2>&1 && ip link set dummy0 name redwdummy
}
ip link show redwdummy >/dev/null 2>&1 || { echo "cannot create dummy iface" >&2; exit 1; }

ip link set redwdummy down
ip link set redwdummy netns "$PID" || { ip link del redwdummy 2>/dev/null; echo "move into netns failed" >&2; exit 1; }
nsenter -t "$PID" -n ip link set redwdummy name wlan0 || {
  nsenter -t "$PID" -n ip link del redwdummy 2>/dev/null
  echo "rename to wlan0 failed" >&2
  exit 1
}
nsenter -t "$PID" -n ip link set wlan0 up 2>/dev/null
echo "wlan0 ready in $CID_NAME (pid $PID)"
