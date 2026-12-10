#!/bin/bash
# Apply the Android 10 Mali (gralloc4 backport) overlay to a redroid AOSP 10
# tree.  The 4.0 HAL source and prebuilts are taken from the Android 11 tree,
# which is already validated on this build host.
#
# Usage: A11_SRC=/path/to/aosp11 apply-mali10.sh /path/to/aosp10 [overlay]
set -euo pipefail

SRC=${1:?usage: apply-mali10.sh AOSP_SRC [OVERLAY]}
OVERLAY=${2:-/path/to/mali-overlay10/mali}
A11_SRC=${A11_SRC:-/path/to/aosp11}
HERE=$(cd "$(dirname "$0")" && pwd)
MALI=$SRC/vendor/redroid/mali10

# 1. vendor overlay (Mali userland + prebuilt 4.0 interface libs)
mkdir -p "$MALI"
cp -a "$OVERLAY"/. "$MALI"/
cp -a "$HERE/mali10.mk" "$HERE/mali10.rc" "$MALI/"
cp -a "$HERE/mali10-allocator4" "$MALI/allocator4"

# 2. HAL 4.0 interfaces (build them in the A10 tree so libui can link)
for d in mapper allocator; do
  rm -rf "$SRC/hardware/interfaces/graphics/$d/4.0"
  cp -a "$A11_SRC/hardware/interfaces/graphics/$d/4.0" \
        "$SRC/hardware/interfaces/graphics/$d/4.0"
  # VTS modules reference A11-only test deps (libgralloctypes, AIDL common);
  # they are not needed for the image.
  rm -rf "$SRC/hardware/interfaces/graphics/$d/4.0/vts" \
         "$SRC/hardware/interfaces/graphics/$d/4.0/utils/vts"
done

# 3. minimal Gralloc4 for Android 10's libui
cp -a "$HERE/gralloc4-a10/Gralloc4.cpp" "$SRC/frameworks/native/libs/ui/Gralloc4.cpp"
cp -a "$HERE/gralloc4-a10/Gralloc4.h" "$SRC/frameworks/native/libs/ui/include/ui/Gralloc4.h"

python3 - "$SRC" <<'PY'
import os
import re
import sys

src = sys.argv[1]


def read(p):
    with open(p) as f:
        return f.read()


def write(p, s):
    with open(p, "w") as f:
        f.write(s)


# --- libui Android.bp: compile Gralloc4.cpp and link the 4.0 interfaces ---
bp = os.path.join(src, "frameworks/native/libs/ui/Android.bp")
s = read(bp)
if "-Wno-documentation-unknown-command" not in s:
    old = '    cflags: [\n        "-Wall",\n        "-Werror",\n    ],\n'
    if old in s:
        s = s.replace(old, old.replace('    ],\n',
                                       '        "-Wno-documentation-unknown-command",\n    ],\n', 1), 1)
    else:
        # fall back: append to cppflags
        s = s.replace('    cppflags: [\n        "-Weverything",\n',
                      '    cppflags: [\n        "-Weverything",\n'
                      '        "-Wno-documentation-unknown-command",\n', 1)
if '"Gralloc4.cpp"' not in s:
    marker = '"Gralloc3.cpp",\n'
    if marker in s:
        s = s.replace(marker, marker + '        "Gralloc4.cpp",\n', 1)
    else:
        marker = '"Gralloc2.cpp",\n'
        if marker not in s:
            raise SystemExit("libui/Android.bp: Gralloc source marker not found")
        s = s.replace(marker, marker + '        "Gralloc4.cpp",\n', 1)
for lib in ["android.hardware.graphics.mapper@4.0",
            "android.hardware.graphics.allocator@4.0"]:
    if lib not in s:
        # libui currently links mapper@3.0/allocator@3.0; add next to them.
        pat = re.search(r"shared_libs: \[\n", s)
        if not pat:
            raise SystemExit("libui/Android.bp: shared_libs marker not found")
        s = s[:pat.end()] + '        "%s",\n' % lib + s[pat.end():]
write(bp, s)
print("libui Android.bp ok")

# --- GraphicBufferMapper: try Gralloc4 first ---
hdr = os.path.join(src, "frameworks/native/libs/ui/include/ui/GraphicBufferMapper.h")
s = read(hdr)
if "GRALLOC_4" not in s:
    s = s.replace("        GRALLOC_3,\n", "        GRALLOC_3,\n        GRALLOC_4,\n", 1)
    write(hdr, s)
print("GraphicBufferMapper.h ok")

gm = os.path.join(src, "frameworks/native/libs/ui/GraphicBufferMapper.cpp")
s = read(gm)
if "Gralloc4Mapper" not in s:
    if "<ui/Gralloc4.h>" not in s:
        s = s.replace("#include <ui/Gralloc3.h>\n",
                      "#include <ui/Gralloc3.h>\n#include <ui/Gralloc4.h>\n", 1)
    if "Gralloc4Mapper::preload" not in s:
        s = s.replace("    Gralloc3Mapper::preload();\n",
                      "    Gralloc3Mapper::preload();\n    Gralloc4Mapper::preload();\n", 1)
    old = """    mMapper = std::make_unique<const Gralloc3Mapper>();
    if (!mMapper->isLoaded()) {
        mMapper = std::make_unique<const Gralloc2Mapper>();
        mMapperVersion = Version::GRALLOC_2;
    } else {
        mMapperVersion = Version::GRALLOC_3;
    }
"""
    new = """    mMapper = std::make_unique<const Gralloc4Mapper>();
    if (mMapper->isLoaded()) {
        mMapperVersion = Version::GRALLOC_4;
        return;
    }
    mMapper = std::make_unique<const Gralloc3Mapper>();
    if (!mMapper->isLoaded()) {
        mMapper = std::make_unique<const Gralloc2Mapper>();
        mMapperVersion = Version::GRALLOC_2;
    } else {
        mMapperVersion = Version::GRALLOC_3;
    }
"""
    if old not in s:
        raise SystemExit("GraphicBufferMapper.cpp: constructor marker not found")
    s = s.replace(old, new, 1)
    write(gm, s)
print("GraphicBufferMapper.cpp ok")

# --- GraphicBufferAllocator: try Gralloc4 first ---
ga = os.path.join(src, "frameworks/native/libs/ui/GraphicBufferAllocator.cpp")
s = read(ga)
if "Gralloc4Allocator" not in s:
    if "<ui/Gralloc4.h>" not in s:
        s = s.replace("#include <ui/Gralloc3.h>\n",
                      "#include <ui/Gralloc3.h>\n#include <ui/Gralloc4.h>\n", 1)
    old = """    mAllocator = std::make_unique<const Gralloc3Allocator>(
            reinterpret_cast<const Gralloc3Mapper&>(mMapper.getGrallocMapper()));
    if (!mAllocator->isLoaded()) {
        mAllocator = std::make_unique<const Gralloc2Allocator>(
                reinterpret_cast<const Gralloc2Mapper&>(mMapper.getGrallocMapper()));
    }
"""
    new = """    mAllocator = std::make_unique<const Gralloc4Allocator>(
            reinterpret_cast<const Gralloc4Mapper&>(mMapper.getGrallocMapper()));
    if (!mAllocator->isLoaded()) {
        mAllocator = std::make_unique<const Gralloc3Allocator>(
                reinterpret_cast<const Gralloc3Mapper&>(mMapper.getGrallocMapper()));
    }
    if (!mAllocator->isLoaded()) {
        mAllocator = std::make_unique<const Gralloc2Allocator>(
                reinterpret_cast<const Gralloc2Mapper&>(mMapper.getGrallocMapper()));
    }
"""
    if old not in s:
        raise SystemExit("GraphicBufferAllocator.cpp: allocator marker not found")
    s = s.replace(old, new, 1)
    write(ga, s)
print("GraphicBufferAllocator.cpp ok")

# --- AHardwareBuffer_getId backport (A12 Mali EGL needs it) ---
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
    old = "    AHardwareBuffer_getNativeHandle; # llndk # apex\n"
    if old not in s:
        old = "    AHardwareBuffer_getNativeHandle; # vndk\n"
    if old not in s:
        raise SystemExit("libnativewindow.map.txt: marker not found")
    s = s.replace(old, old + "    AHardwareBuffer_getId; # llndk # introduced=31\n", 1)
    write(nw_map, s)
print("AHardwareBuffer_getId export ok")

# --- VNDK list: the 4.0 interface libs are new VNDK-SP/core entries ---
vndk_list = os.path.join(src, "build/make/target/product/gsi/29.txt")
s = read(vndk_list)
if "mapper@4.0.so" not in s:
    s = s.replace("VNDK-SP: android.hardware.graphics.mapper@3.0.so\n",
                  "VNDK-SP: android.hardware.graphics.mapper@3.0.so\n"
                  "VNDK-SP: android.hardware.graphics.mapper@4.0.so\n", 1)
if "allocator@4.0.so" not in s:
    s = s.replace("VNDK-core: android.hardware.graphics.allocator@3.0.so\n",
                  "VNDK-core: android.hardware.graphics.allocator@3.0.so\n"
                  "VNDK-core: android.hardware.graphics.allocator@4.0.so\n", 1)
write(vndk_list, s)
print("VNDK list ok")

# --- vendor/device wiring ---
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

echo "applied Android 10 Mali gralloc4 overlay to $SRC"
