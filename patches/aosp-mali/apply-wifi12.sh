#!/bin/bash
# Apply the Android 12 fake Wi-Fi overlay (legacy HAL stub + wificond shim +
# real wpa_supplicant with LD_PRELOAD).
# Usage: apply-wifi12.sh /path/to/aosp12 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-wifi12.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay12/wifi12}
DST=$SRC/vendor/redroid/mali12/wifi12

rm -rf "$DST"
cp -a "$OVERLAY" "$DST"

python3 - "$SRC" <<'PY'
import os
import sys

src = sys.argv[1]
vendor_mk = os.path.join(src, "vendor/redroid/vendor.mk")
line = "$(call inherit-product, vendor/redroid/mali12/wifi12/wifi12.mk)"
s = open(vendor_mk).read()
if "mali12/wifi12/wifi12.mk" not in s:
    s += "\n" + line + "\n"
    open(vendor_mk, "w").write(s)
print("vendor.mk wifi12 ok")

# Preload the nl80211 shim into the real HIDL wpa_supplicant service.
rc = os.path.join(
    src,
    "external/wpa_supplicant_8/wpa_supplicant/hidl/1.4/"
    "android.hardware.wifi.supplicant-service.rc")
s = open(rc).read()
if "libwificond_nl80211shim" not in s:
    s = s.replace(
        "    class main\n",
        "    class main\n"
        "    setenv LD_PRELOAD /vendor/lib64/libwificond_nl80211shim.so\n",
        1)
    open(rc, "w").write(s)
print("wpa_supplicant rc ok")

# Android 12 wificond uses send() on a connected netlink socket.  The shim
# interposes sendto(); make wificond use sendto() with an explicit kernel
# sockaddr so the canned nl80211 replies are actually used.
nl = os.path.join(
    src, "system/connectivity/wificond/net/netlink_manager.cpp")
s = open(nl).read()
old = """  ssize_t bytes_sent =
      TEMP_FAILURE_RETRY(send(fd, data.data(), data.size(), 0));"""
new = """  struct sockaddr_nl kernel_addr {};
  kernel_addr.nl_family = AF_NETLINK;
  ssize_t bytes_sent = TEMP_FAILURE_RETRY(
      sendto(fd, data.data(), data.size(), 0,
             reinterpret_cast<const struct sockaddr*>(&kernel_addr),
             sizeof(kernel_addr)));"""
if old in s:
    s = s.replace(old, new, 1)
    open(nl, "w").write(s)
print("wificond sendto ok")

# redroid's BoardConfig never sets the wpa_supplicant variables, so the
# board's `WPA_SUPPLICANT_VERSION` guard leaves the whole
# external/wpa_supplicant_8 Android.mk out of the build: no
# /vendor/bin/hw/wpa_supplicant and no HIDL service.  Android 12's framework
# then fails with "Failed to startup supplicant" and keeps Wi-Fi disabled.
board = os.path.join(src, "device/redroid/redroid_arm64/BoardConfig.mk")
if os.path.exists(board):
    s = open(board).read()
    add = ""
    if "WPA_SUPPLICANT_VERSION" not in s:
        add += "WPA_SUPPLICANT_VERSION := VER_0_8_X\n"
    if "BOARD_WPA_SUPPLICANT_DRIVER" not in s:
        add += "BOARD_WPA_SUPPLICANT_DRIVER := NL80211\n"
    if "BOARD_HOSTAPD_DRIVER" not in s:
        add += "BOARD_HOSTAPD_DRIVER := NL80211\n"
    if "WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY" not in s:
        add += "WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true\n"
    if add:
        if not s.endswith("\n"):
            s += "\n"
        s += "\n# Android 12 fake Wi-Fi: build the HIDL wpa_supplicant service.\n" + add
        open(board, "w").write(s)
    print("boardconfig wpa_supplicant ok")
PY

echo "applied Android 12 fake Wi-Fi overlay to $SRC"
