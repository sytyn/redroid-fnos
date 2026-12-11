#!/bin/bash
# Android 10 Mali overlay: keep A10's Gralloc3 framework and ship the A11
# g13p0 GPU stack with a parallel A11 runtime under /vendor.
#
# Usage: apply-mali10.sh /path/to/aosp10 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-mali10.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay10/mali}
HERE=$(cd "$(dirname "$0")" && pwd)
MALI=$SRC/vendor/redroid/mali10

# 1. vendor overlay + the A10-built libc ABI shim
mkdir -p "$MALI"
cp -a "$OVERLAY"/. "$MALI"/
cp -a "$HERE/mali10.mk" "$HERE/mali10.rc" "$MALI/"
rm -rf "$MALI/allocator4" "$MALI/runtime"
cp -a "$HERE/mali10-runtime" "$MALI/runtime"

# The A11 libc++ needs _Unwind_*@LIBC_R / strtod_l@LIBC_O, which A10 bionic
# does not export.  Make libc++ depend on the shim; the version script in the
# shim provides those versions.
if ! command -v patchelf >/dev/null 2>&1; then
    echo "patchelf is required for the Mali runtime" >&2
    exit 1
fi
for a in lib64 lib; do
    if [ -f "$MALI/$a/libc++.so" ]; then
        patchelf --add-needed libmali_unwind_shim.so "$MALI/$a/libc++.so" 2>/dev/null || true
    fi
done

# 2. AHardwareBuffer_getId backport (the A11 GPU stack needs it)
python3 - "$SRC" <<'PY'
import os
import sys

src = sys.argv[1]


def read(p):
    with open(p) as f:
        return f.read()


def write(p, s):
    with open(p, "w") as f:
        f.write(s)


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
    s = s.replace(old, old + "int AHardwareBuffer_getId(const AHardwareBuffer* buffer, uint64_t* outId);\n", 1)
    write(vndk_hdr, s)
print("AHardwareBuffer_getId vndk header ok")

nw_map = os.path.join(
    src, "frameworks/native/libs/nativewindow/libnativewindow.map.txt")
s = read(nw_map)
if "AHardwareBuffer_getId" not in s:
    old = "    AHardwareBuffer_getNativeHandle; # vndk\n"
    if old not in s:
        raise SystemExit("libnativewindow.map.txt: marker not found")
    s = s.replace(old, old + "    AHardwareBuffer_getId; # introduced=31\n", 1)
    write(nw_map, s)
print("AHardwareBuffer_getId export ok")

# 3. sphal namespace must be able to load A10's libnativewindow/libui
ld = os.path.join(src, "system/core/rootdir/etc/ld.config.txt")
s = read(ld)
if "namespace.sphal.search.paths += /system/${LIB}\n" not in s:
    s = s.replace(
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n",
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n"
        "namespace.sphal.search.paths += /system/${LIB}\n", 1)
    s = s.replace(
        "namespace.sphal.permitted.paths += /system/vendor/${LIB}\n",
        "namespace.sphal.permitted.paths += /system/vendor/${LIB}\n"
        "namespace.sphal.permitted.paths += /system/${LIB}\n", 1)
    write(ld, s)
print("ld.config sphal /system ok")

# 4. drop the 4.0 interface libs from the system VNDK list: the A10 framework
# no longer builds/links them; they are vendor prebuilts from A11.
vndk_list = os.path.join(src, "build/make/target/product/gsi/29.txt")
s = read(vndk_list)
s = s.replace("VNDK-SP: android.hardware.graphics.mapper@4.0.so\n", "")
s = s.replace("VNDK-core: android.hardware.graphics.allocator@4.0.so\n", "")
write(vndk_list, s)
print("VNDK list cleaned")

# 5. remove the experimental Gralloc4 system backport / allocator service
for d in ["hardware/interfaces/graphics/mapper/4.0",
          "hardware/interfaces/graphics/allocator/4.0"]:
    p = os.path.join(src, d)
    if os.path.isdir(p):
        import shutil
        shutil.rmtree(p)
print("4.0 HAL system sources removed")

# 6. wiring
vendor_mk = os.path.join(src, "vendor/redroid/vendor.mk")
s = read(vendor_mk)
if "mali10/mali10.mk" not in s:
    s += "\n$(call inherit-product, vendor/redroid/mali10/mali10.mk)\n"
    write(vendor_mk, s)
print("vendor.mk ok")

board = os.path.join(src, "device/redroid/redroid_arm64/BoardConfig.mk")
s = read(board)
if "TARGET_BOARD_PLATFORM" not in s:
    s += "\nTARGET_BOARD_PLATFORM := rk3588\n"
if "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES" not in s:
    s += "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true\n"
write(board, s)
print("BoardConfig.mk ok")

prop = os.path.join(src, "device/redroid/redroid.mk")
s = read(prop)
if "ro.hardware.egl=mali" not in s:
    if not s.endswith("\n"):
        s += "\n"
    s += ("\nPRODUCT_PROPERTY_OVERRIDES += \\\n"
          "    ro.hardware.egl=mali \\\n"
          "    ro.hardware.gralloc=redroid \\\n"
          "    ro.hardware.vulkan=rk3588 \\\n"
          "    ro.board.platform=rk3588\n")
    write(prop, s)
print("redroid.mk props ok")
PY

echo "applied Android 10 Mali vendor runtime to $SRC"
