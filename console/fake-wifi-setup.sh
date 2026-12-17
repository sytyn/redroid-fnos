#!/bin/sh
# redroid fake-WiFi host-side setup: create a dummy wlan0 in the container's
# network namespace so the framework has a real iface (the vendor HAL is a
# stub; wificond runs with libnl stubbed out).
#
# Usage: sh fake-wifi-setup.sh [container-name]     (default redroid-13aosp)
# Run on the fnOS host as root (or from the privileged console container with
# host PID namespace and iproute2/util-linux installed). Idempotent.
CID_NAME="${1:-redroid-13aosp}"
PID=$(docker inspect -f '{{.State.Pid}}' "$CID_NAME" 2>/dev/null)
[ -n "$PID" ] || { echo "container $CID_NAME not running" >&2; exit 1; }
if nsenter -t "$PID" -n ip link show wlan0 >/dev/null 2>&1; then
  nsenter -t "$PID" -n ip link set wlan0 up 2>/dev/null
  echo "wlan0 already present in $CID_NAME"
  exit 0
fi

# Create a virtual iface in the host netns, move it into the container and
# rename it there.  Prefer `dummy`, but some trimmed fnOS kernels ship without
# the dummy module; fall back to a veth pair (Docker already provides veth
# support).  Do not rely on modprobe/numdummies.
RWD_HOST="rwd${PID}"
ip link show redwdummy >/dev/null 2>&1 && ip link del redwdummy 2>/dev/null
if ip link add redwdummy type dummy 2>/dev/null; then
  :
elif ip link add redwdummy type veth peer name "$RWD_HOST" 2>/dev/null; then
  ip link set "$RWD_HOST" down 2>/dev/null || true
else
  echo "cannot create dummy/veth iface" >&2
  exit 1
fi
ip link show redwdummy >/dev/null 2>&1 || { echo "cannot create dummy/veth iface" >&2; exit 1; }

ip link set redwdummy down
ip link set redwdummy netns "$PID" || { ip link del redwdummy 2>/dev/null; echo "move into netns failed" >&2; exit 1; }
nsenter -t "$PID" -n ip link set redwdummy name wlan0 || {
  nsenter -t "$PID" -n ip link del redwdummy 2>/dev/null
  echo "rename to wlan0 failed" >&2
  exit 1
}
nsenter -t "$PID" -n ip link set wlan0 up 2>/dev/null
echo "wlan0 ready in $CID_NAME (pid $PID)"
