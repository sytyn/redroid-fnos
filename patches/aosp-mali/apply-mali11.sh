#!/bin/bash
# Apply the Android 11 Mali overlay + VINTF/props to a redroid AOSP 11 tree.
# Usage: apply-mali11.sh /path/to/aosp11 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-mali11.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay11/mali}
MALI=$SRC/vendor/redroid/mali11

# Keep any wifi11/ subdirectory added by apply-wifi11.sh: this script is
# re-runnable after the Wi-Fi overlay.
mkdir -p "$MALI"
cp -a "$OVERLAY"/. "$MALI"/
cp -a "$(dirname "$0")/manifest_graphics11.xml" \
  "$SRC/device/redroid/manifest_graphics11.xml"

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
if "mali11/mali11.mk" not in s:
    s += "\n$(call inherit-product, vendor/redroid/mali11/mali11.mk)\n"
    write(vendor_mk, s)
print("vendor.mk ok")

s = read(dev_mk)
if "manifest_graphics11.xml" not in s:
    s += ("\n# Android 11 gralloc 4.0 (Mali bifrost)\n"
          "DEVICE_MANIFEST_FILE += device/redroid/manifest_graphics11.xml\n")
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
        if not s.endswith("\n"):
            s += "\n"
        s += line + "\n"
write(prop, s)
print("redroid.prop ok")

# Android 12's g13p0 libGLES_mali.so needs AHardwareBuffer_getId(), which was
# only exposed as a C API in Android 12.  Android 11's GraphicBuffer already
# has mId/getId(), so backport the tiny wrapper and export it from
# libnativewindow.
ahwb = os.path.join(src, "frameworks/native/libs/nativewindow/AHardwareBuffer.cpp")
s = read(ahwb)
if "int AHardwareBuffer_getId" not in s:
    marker = ("// ----------------------------------------------------------------------------\n"
              "// VNDK functions\n")
    add = """int AHardwareBuffer_getId(const AHardwareBuffer* buffer, uint64_t* outId) {
    if (!buffer || !outId) return BAD_VALUE;

    const GraphicBuffer* gb = AHardwareBuffer_to_GraphicBuffer(buffer);
    if (!gb) return BAD_VALUE;

    *outId = gb->getId();

    return OK;
}

"""
    if marker not in s:
        raise SystemExit("AHardwareBuffer.cpp: VNDK marker not found")
    s = s.replace(marker, add + marker, 1)
    write(ahwb, s)
print("AHardwareBuffer_getId impl ok")

vndk_hdr = os.path.join(
    src, "frameworks/native/libs/nativewindow/include/vndk/hardware_buffer.h")
s = read(vndk_hdr)
if "AHardwareBuffer_getId" not in s:
    old = "const native_handle_t* AHardwareBuffer_getNativeHandle(const AHardwareBuffer* buffer);\n"
    if old not in s:
        raise SystemExit("vndk/hardware_buffer.h: marker not found")
    s = s.replace(
        old,
        old + "int AHardwareBuffer_getId(const AHardwareBuffer* buffer, uint64_t* outId);\n",
        1)
    write(vndk_hdr, s)
print("AHardwareBuffer_getId vndk header ok")

nw_map = os.path.join(
    src, "frameworks/native/libs/nativewindow/libnativewindow.map.txt")
s = read(nw_map)
if "AHardwareBuffer_getId" not in s:
    old = "    AHardwareBuffer_getNativeHandle; # llndk # apex\n"
    if old not in s:
        raise SystemExit("libnativewindow.map.txt: marker not found")
    s = s.replace(
        old, old + "    AHardwareBuffer_getId; # llndk # introduced=31\n", 1)
    write(nw_map, s)
print("AHardwareBuffer_getId export ok")
PY

echo "applied Android 11 Mali overlay to $SRC"
