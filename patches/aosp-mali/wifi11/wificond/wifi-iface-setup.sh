#!/system/bin/sh
# redroid fake-wifi: ensure wlan0 exists inside the container.
# The console helper moves a host dummy into our netns; if that has not
# happened yet, create our own dummy (works on kernels that allow it).
iface_up() {
  ip link show wlan0 >/dev/null 2>&1 || ip link add wlan0 type dummy 2>/dev/null
  ip link show wlan0 >/dev/null 2>&1 || return 1
  ip link set wlan0 up 2>/dev/null
  return 0
}
tries=0
while [ $tries -lt 12 ]; do
  iface_up && exit 0
  tries=$((tries + 1))
  sleep 5
done
exit 0
