#!/bin/bash
# Apply the Android 12 Mali overlay + VINTF/props to a redroid AOSP 12 tree.
# Usage: apply-mali12.sh /path/to/aosp12 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-mali12.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay12/mali}
MALI=$SRC/vendor/redroid/mali12

rm -rf "$MALI"
cp -a "$OVERLAY" "$MALI"
cp -a "$(dirname "$0")/manifest_graphics12.xml" \
  "$SRC/device/redroid/manifest_graphics12.xml"

python3 - "$SRC" <<'PY'
import os
import sys

src = sys.argv[1]
vendor_mk = os.path.join(src, "vendor/redroid/vendor.mk")
dev_mk = os.path.join(src, "device/redroid/redroid.mk")
board = os.path.join(src, "device/redroid/redroid_arm64/BoardConfig.mk")
prop = os.path.join(src, "device/redroid/redroid.prop")


def read(p):
    with open(p) as f:
        return f.read()


def write(p, s):
    with open(p, "w") as f:
        f.write(s)


s = read(vendor_mk)
if "mali12/mali12.mk" not in s:
    s += "\n$(call inherit-product, vendor/redroid/mali12/mali12.mk)\n"
    write(vendor_mk, s)
print("vendor.mk ok")

s = read(dev_mk)
if "manifest_graphics12.xml" not in s:
    s += ("\n# Android 12 HIDL mapper/allocator 4.0\n"
          "DEVICE_MANIFEST_FILE += device/redroid/manifest_graphics12.xml\n")
    write(dev_mk, s)
print("redroid.mk ok")

s = read(board)
if "TARGET_BOARD_PLATFORM" not in s:
    s += "\n# rk3588 bifrost gralloc asserts on this\nTARGET_BOARD_PLATFORM := rk3588\n"
if "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES" not in s:
    s += ("\n# prebuilt Mali stack is copied via PRODUCT_COPY_FILES\n"
          "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true\n")
write(board, s)
print("BoardConfig.mk ok")

s = read(prop)
for line in [
    "ro.hardware.egl=mali",
    "ro.hardware.gralloc=redroid",
    "ro.hardware.vulkan=rk3588",
    "ro.board.platform=rk3588",
]:
    if line not in s:
        s += line + "\n"
write(prop, s)
print("redroid.prop ok")
PY

echo "applied Android 12 Mali overlay to $SRC"
