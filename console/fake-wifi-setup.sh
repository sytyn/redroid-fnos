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
modprobe dummy numdummies=1 2>/dev/null
n=1
while ip link show redwdummy >/dev/null 2>&1 && [ $n -lt 20 ]; do
  n=$((n + 1))
  sleep 1
done
ip link show redwdummy >/dev/null 2>&1 && { echo "timed out waiting for redwdummy" >&2; exit 1; }
ip link set redwdummy down
ip link set redwdummy name wlan0 || { ip link del redwdummy 2>/dev/null; echo "rename failed" >&2; exit 1; }
ip link set wlan0 netns "$PID" || { ip link del wlan0 2>/dev/null; echo "move into netns failed" >&2; exit 1; }
nsenter -t "$PID" -n ip link set wlan0 up 2>/dev/null
echo "wlan0 ready in $CID_NAME (pid $PID)"
