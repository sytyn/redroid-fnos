#!/bin/bash
# Apply the Android 10 fake Wi-Fi overlay (legacy HAL stub + wificond shim +
# real wpa_supplicant HIDL 1.3 with LD_PRELOAD).
# Usage: apply-wifi11.sh /path/to/aosp11 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-wifi11.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay11/wifi11}
DST=$SRC/vendor/redroid/mali10/wifi10

rm -rf "$DST"
cp -a "$OVERLAY" "$DST"

python3 - "$SRC" <<'PY'
import os
import sys

src = sys.argv[1]
vendor_mk = os.path.join(src, "vendor/redroid/vendor.mk")
line = "$(call inherit-product, vendor/redroid/mali10/wifi10/wifi10.mk)"
s = open(vendor_mk).read()
if "mali10/wifi10/wifi10.mk" not in s:
    s += "\n" + line + "\n"
    open(vendor_mk, "w").write(s)
print("vendor.mk wifi10 ok")

# Preload the nl80211 shim into the real HIDL wpa_supplicant service.
# Android 10's HIDL 1.2 implementation is built into wpa_supplicant and the
# AOSP tree has no service .rc; wifi10/wpa_supplicant.rc provides one.
rc = os.path.join(
    src,
    "external/wpa_supplicant_8/wpa_supplicant/hidl/1.2/"
    "android.hardware.wifi.supplicant-service.rc")
if os.path.exists(rc):
    s = open(rc).read()
    if "libwificond_nl80211shim" not in s:
        s = s.replace(
            "    class main\n",
            "    class main\n"
            "    setenv LD_PRELOAD /vendor/lib64/libwificond_nl80211shim.so\n",
            1)
        open(rc, "w").write(s)
    print("wpa_supplicant rc patched")
else:
    print("AOSP supplicant rc absent; using overlay wpa_supplicant.rc")

# Android 10 wificond also uses send() on a connected netlink socket.  The
# shim interposes sendto(); make wificond use sendto() with an explicit kernel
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

# Android 10's libwifi-hal has a built-in fallback implementation of
# init_wifi_vendor_hal_func_table() returning WIFI_ERROR_NOT_SUPPORTED, and
# there is no vendor_hals/*.xml loader (that landed in the Android 12 wifi 1.5
# HAL).  Replace the fallback with a dlopen of our fake vendor HAL so the
# legacy wifi@1.0-service sees the stub.
fb = os.path.join(
    src, "frameworks/opt/net/wifi/libwifi_hal/wifi_hal_fallback.cpp")
s = open(fb).read()
if "redroid fake wifi" not in s or "android-base/logging.h" in s:
    s = """/*
 * Copyright 2016, The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <log/log.h>
#include <dlfcn.h>

#include "hardware_legacy/wifi_hal.h"

// redroid fake wifi: containers have no real wifi hardware.  Load the stub
// vendor HAL (libwifi_hal_1_0.so) instead of returning NOT_SUPPORTED.
wifi_error init_wifi_vendor_hal_func_table(wifi_hal_fn* fn) {
  typedef wifi_error (*InitFn)(wifi_hal_fn*);
  static void* handle = nullptr;
  if (handle == nullptr) {
#if defined(__LP64__)
    const char* path = "/vendor/lib64/libwifi_hal_1_0.so";
#else
    const char* path = "/vendor/lib/libwifi_hal_1_0.so";
#endif
    handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (handle == nullptr) {
      ALOGE("redroid fake wifi: cannot load %s: %s", path, dlerror());
      return WIFI_ERROR_NOT_SUPPORTED;
    }
  }
  InitFn init = reinterpret_cast<InitFn>(
      dlsym(handle, "init_wifi_vendor_hal_func_table"));
  if (init == nullptr) {
    ALOGE("redroid fake wifi: init symbol missing: %s", dlerror());
    return WIFI_ERROR_NOT_SUPPORTED;
  }
  return init(fn);
}
"""
    open(fb, "w").write(s)
print("wifi_hal_fallback ok")

# wifi_hal_fallback.cpp now includes <log/log.h>.
mk = os.path.join(src, "frameworks/opt/net/wifi/libwifi_hal/Android.mk")
s = open(mk).read()
old_fb = ("LOCAL_MODULE := libwifi-hal-fallback\n"
          "LOCAL_VENDOR_MODULE := true\n"
          "LOCAL_CFLAGS := $(wifi_hal_cflags)\n"
          "LOCAL_SRC_FILES := wifi_hal_fallback.cpp\n"
          "LOCAL_HEADER_LIBRARIES := libhardware_legacy_headers\n")
new_fb = ("LOCAL_MODULE := libwifi-hal-fallback\n"
          "LOCAL_VENDOR_MODULE := true\n"
          "LOCAL_CFLAGS := $(wifi_hal_cflags)\n"
          "LOCAL_SRC_FILES := wifi_hal_fallback.cpp\n"
          "LOCAL_HEADER_LIBRARIES := libhardware_legacy_headers liblog_headers\n")
if old_fb in s:
    s = s.replace(old_fb, new_fb, 1)
elif "LOCAL_HEADER_LIBRARIES := libhardware_legacy_headers liblog_headers" not in s:
    raise SystemExit("libwifi_hal/Android.mk: fallback module marker not found")

# The fallback now uses dlopen(); libwifi-hal does not link libdl by default.
if "libdl" not in s:
    old = "    libnl \\\n    libutils \\\n"
    new = "    libnl \\\n    libutils \\\n    libdl \\\n"
    if old not in s:
        raise SystemExit("libwifi_hal/Android.mk: shared-libs marker not found")
    s = s.replace(old, new, 1)
open(mk, "w").write(s)
print("libwifi_hal headers/libdl ok")

# redroid's BoardConfig never sets the wpa_supplicant variables, so the
# board's `WPA_SUPPLICANT_VERSION` guard leaves the whole
# external/wpa_supplicant_8 Android.mk out of the build: no
# /vendor/bin/hw/wpa_supplicant and no HIDL service.  Android 10's framework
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
        s += "\n# Android 10 fake Wi-Fi: build the HIDL wpa_supplicant service.\n" + add
        open(board, "w").write(s)
    print("boardconfig wpa_supplicant ok")
PY

echo "applied Android 10 fake Wi-Fi overlay to $SRC"
