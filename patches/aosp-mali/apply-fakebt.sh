#!/bin/bash
# Apply the fake-Bluetooth + Wi-Fi-autoenable changes to a redroid AOSP tree.
# Usage: apply-fakebt.sh /path/to/aosp [overlay-dir]
set -euo pipefail

SRC=${1:?usage: apply-fakebt.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-$(cd "$(dirname "$0")" && pwd)}
MALI=$SRC/vendor/redroid/mali

rm -rf "$MALI/fakebt"
cp -a "$OVERLAY/fakebt" "$MALI/fakebt"
cp -a "$OVERLAY/wifi-autoenable.sh" "$MALI/wificond/wifi-autoenable.sh"
chmod 755 "$MALI/wificond/wifi-autoenable.sh"

python3 - "$SRC" "$OVERLAY" <<'PY'
import os
import sys

src = sys.argv[1]
overlay = sys.argv[2]
mali = os.path.join(src, "vendor/redroid/mali")
mk = os.path.join(mali, "mali.mk")
prop = os.path.join(src, "device/redroid/redroid.prop")
devmk = os.path.join(src, "device/redroid/redroid.mk")
vendor_mk = os.path.join(src, "vendor/redroid/vendor.mk")
wifi_rc = os.path.join(mali, "wificond/60-redroid-wifi.rc")
alarm = os.path.join(
    src, "packages/modules/Bluetooth/system/osi/src/alarm.cc")


def read(p):
    with open(p) as f:
        return f.read()


def write(p, s):
    with open(p, "w") as f:
        f.write(s)


s = read(mk)
if "libbt-vendor-fake" not in s:
    s += """

# ---- Fake Bluetooth (HCI over socketpair; no kernel BT needed) ----
PRODUCT_PACKAGES += \\
    android.hardware.bluetooth@1.1-service \\
    libbt-vendor-fake

PRODUCT_COPY_FILES += \\
    vendor/redroid/mali/fakebt/bdaddr.txt:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth/bdaddr.txt

# ---- Fake Wi-Fi: auto-enable after boot ----
PRODUCT_COPY_FILES += \\
    vendor/redroid/mali/wificond/wifi-autoenable.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wifi-autoenable.sh
"""
    write(mk, s)
print("mali.mk ok")

s = read(devmk)
if "android.hardware.bluetooth@1.1.xml" not in s:
    s += ("\n# Fake Bluetooth HIDL HAL declaration\n"
          "DEVICE_MANIFEST_FILE += device/redroid/android.hardware.bluetooth@1.1.xml\n")
    write(devmk, s)
print("redroid.mk ok")

s = read(prop)
lines = []
for line in s.splitlines():
    if "bluetooth.disabled=true" in line:
        key = ("persist.bluetooth.disabled" if "persist." in line
               else "bluetooth.disabled")
        lines.append("# " + key + "=true")
    else:
        lines.append(line)
s = "\n".join(lines) + "\n"
if "ro.bt.bdaddr_path" not in s:
    s += "ro.bt.bdaddr_path=/vendor/etc/bluetooth/bdaddr.txt\n"
write(prop, s)
print("redroid.prop ok")

s = read(vendor_mk)
s = s.replace("PRODUCT_PACKAGES_REMOVE += com.android.btservices",
              "# fake BT needs the Bluetooth apex\n"
              "# PRODUCT_PACKAGES_REMOVE += com.android.btservices")
write(vendor_mk, s)
print("vendor.mk ok")

s = read(wifi_rc)
if "service wifi-autoenable" not in s:
    svc = """service wifi-autoenable /system/bin/sh /vendor/bin/wifi-autoenable.sh
    class late_start
    user root
    group root
    disabled
    oneshot

"""
    s = s.replace("service wifi-iface-setup", svc + "service wifi-iface-setup", 1)
if "start wifi-autoenable" not in s:
    s = s.replace("    start wifi-shim\n",
                  "    start wifi-shim\n    start wifi-autoenable\n", 1)
write(wifi_rc, s)
print("60-redroid-wifi.rc ok")

s = read(alarm)
marker = "  if (timer_create(clock_id, &sigevent, timer) == -1) {"
if "retrying with default scheduling" not in s:
    start = s.index(marker)
    end = s.index("  return true;\n}", start)
    new = """  if (timer_create(clock_id, &sigevent, timer) == -1) {
    int rt_errno = errno;
    LOG_ERROR(
        "%s timer_create with RT attrs failed for clock %d: %s; "
        "retrying with default scheduling",
        __func__, clock_id, strerror(rt_errno));
    sigevent.sigev_notify_attributes = nullptr;
    if (timer_create(clock_id, &sigevent, timer) == -1) {
      LOG_ERROR("%s unable to create timer with clock %d: %s", __func__,
                clock_id, strerror(errno));
      if (clock_id == CLOCK_BOOTTIME_ALARM) {
        LOG_ERROR(
            "The kernel might not have support for "
            "timer_create(CLOCK_BOOTTIME_ALARM): "
            "https://lwn.net/Articles/429925/");
        LOG_ERROR(
            "See following patches: "
            "https://git.kernel.org/cgit/linux/kernel/git/torvalds/"
            "linux.git/log/?qt=grep&q=CLOCK_BOOTTIME_ALARM");
      }
      return false;
    }
  }

"""
    s = s[:start] + new + s[end:]
    write(alarm, s)
print("alarm.cc ok")

# RT scheduling is not permitted in a container.  The Bluetooth stack treats
# failure as fatal on Android; make it a warning so the fake controller can run.
for rel in [
    "packages/modules/Bluetooth/system/stack/btu/btu_task.cc",
    "packages/modules/Bluetooth/system/btif/src/btif_a2dp_source.cc",
]:
    p = os.path.join(src, rel)
    s = read(p)
    s = s.replace(
        'LOG(FATAL) << __func__ << ": unable to enable real time scheduling"',
        'LOG(ERROR) << __func__ << ": unable to enable real time scheduling"')
    write(p, s)
print("RT scheduling patches ok")
PY

echo "applied fake BT + Wi-Fi autoenable to $SRC"
