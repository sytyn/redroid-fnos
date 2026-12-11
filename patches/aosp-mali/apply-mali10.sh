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
# does not export.  Put the whole A11 runtime in /vendor/lib[64]/a11 under its
# original sonames and let only the sphal namespace search that directory.
# This avoids patchelf NEEDED rewrites (which can move .dynstr outside the
# mapped segments and crash the A10 linker).
if ! command -v patchelf >/dev/null 2>&1; then
    echo "patchelf is required for the Mali runtime" >&2
    exit 1
fi
for a in lib64 lib; do
    mkdir -p "$MALI/$a/a11"
    for f in libc++.so libbase.so libhidlbase.so libutils.so libcutils.so \
             libvndksupport.so libprocessgroup.so libcgrouprc.so \
             libdl_android.so libbinder.so libbinderthreadstate.so \
             libbinder_ndk.so libandroid_runtime_lazy.so liblog.so; do
        if [ -f "$MALI/$a/$f" ]; then
            cp -f "$MALI/$a/$f" "$MALI/$a/a11/$f"
        fi
    done
    if [ -f "$MALI/$a/a11/libc++.so" ]; then
        patchelf --add-needed libmali_unwind_shim.so "$MALI/$a/a11/libc++.so" 2>/dev/null || true
    fi
done
echo "A11 runtime staged in /vendor/lib[64]/a11"

# 2. AHardwareBuffer_getId backport (the A11 GPU stack needs it)
python3 - "$SRC" "$HERE" <<'PY'
import os
import sys

src = sys.argv[1]
here = sys.argv[2]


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
if "namespace.sphal.search.paths += /vendor/${LIB}/a11\n" not in s:
    s = s.replace(
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n",
        "namespace.sphal.search.paths += /vendor/${LIB}/a11\n"
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n", 1)
if "namespace.sphal.search.paths += /system/${LIB}\n" not in s:
    s = s.replace(
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n",
        "namespace.sphal.search.paths += /vendor/${LIB}/hw\n"
        "namespace.sphal.search.paths += /system/${LIB}\n", 1)
if "namespace.sphal.permitted.paths += /system/${LIB}\n" not in s:
    s = s.replace(
        "namespace.sphal.permitted.paths += /system/vendor/${LIB}\n",
        "namespace.sphal.permitted.paths += /system/vendor/${LIB}\n"
        "namespace.sphal.permitted.paths += /system/${LIB}\n", 1)
write(ld, s)
print("ld.config sphal /system ok")

# 3b. A10's bionic elf.h uses the old Android-private RELR tags
# (0x6fffe000); Android 11 prebuilts use the standard 36/35/37.  Teach the
# linker both so the prebuilt GPU stack's RELR relocations are applied.
elfh = os.path.join(src, "bionic/libc/include/elf.h")
s = read(elfh)
if "DT_ANDROID_RELR" not in s:
    old = """#define DT_RELR 0x6fffe000
#define DT_RELRSZ 0x6fffe001
#define DT_RELRENT 0x6fffe003
#define DT_RELRCOUNT 0x6fffe005"""
    new = """// Standard RELR tags (used by Android 11+ prebuilts).
#define DT_RELR 36
#define DT_RELRSZ 35
#define DT_RELRENT 37
// Old Android-private RELR tags, kept for compatibility.
#define DT_ANDROID_RELR 0x6fffe000
#define DT_ANDROID_RELRSZ 0x6fffe001
#define DT_ANDROID_RELRENT 0x6fffe003
#define DT_ANDROID_RELRCOUNT 0x6fffe005
#define DT_RELRCOUNT 0x6fffe005"""
    if old not in s:
        raise SystemExit("bionic elf.h: RELR marker not found")
    s = s.replace(old, new, 1)
    write(elfh, s)
print("bionic elf.h RELR tags ok")

ldr = os.path.join(src, "bionic/linker/linker.cpp")
s = read(ldr)
if "DT_ANDROID_RELR:" not in s:
    s = s.replace("      case DT_RELR:\n",
                  "      case DT_RELR:\n      case DT_ANDROID_RELR:\n", 1)
    s = s.replace("      case DT_RELRSZ:\n",
                  "      case DT_RELRSZ:\n      case DT_ANDROID_RELRSZ:\n", 1)
    s = s.replace("      case DT_RELRENT:\n",
                  "      case DT_RELRENT:\n      case DT_ANDROID_RELRENT:\n", 1)
    s = s.replace("      case DT_RELRCOUNT:\n",
                  "      case DT_RELRCOUNT:\n", 1)
    write(ldr, s)
print("linker RELR cases ok")

# 4. remove the experimental A10-side gralloc4 backport sources.  The GPU
# stack uses the unmodified A11 gralloc4 HALs from the vendor overlay.
import shutil
for d in ["hardware/interfaces/graphics/mapper/4.0",
          "hardware/interfaces/graphics/allocator/4.0",
          "vendor/redroid/mali10/gralloc"]:
    p = os.path.join(src, d)
    if os.path.isdir(p):
        shutil.rmtree(p)
vndk_list = os.path.join(src, "build/make/target/product/gsi/29.txt")
s = read(vndk_list)
for line in ("VNDK-SP: android.hardware.graphics.mapper@4.0.so",
             "VNDK-SP: android.hardware.graphics.allocator@4.0.so",
             "VNDK-core: android.hardware.graphics.mapper@4.0.so",
             "VNDK-core: android.hardware.graphics.allocator@4.0.so"):
    s = s.replace(line + "\n", "")
write(vndk_list, s)
print("A10 4.0 sources removed, VNDK list restored")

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

# Use the bifrost gralloc0 bridge so framework buffers carry gralloc4 metadata.
s = read(prop)
if "ro.hardware.gralloc=bifrost" not in s:
    if "ro.hardware.gralloc=redroid" in s:
        s = s.replace("ro.hardware.gralloc=redroid", "ro.hardware.gralloc=bifrost")
    elif "ro.hardware.gralloc" not in s:
        s += "\nPRODUCT_PROPERTY_OVERRIDES += ro.hardware.gralloc=bifrost\n"
    write(prop, s)
print("redroid.mk gralloc=bifrost ok")

# 7. software gatekeeper HIDL service
# A10's default gatekeeper@1.0-service is a passthrough that expects a legacy
# "gatekeeper.default" HAL module (absent in redroid) and aborts.  Build the
# software HIDL service from the A10 SoftGateKeeper primitives instead.
import shutil

gk_src = "/path/to/mali-overlay10/gatekeeper10"
gk_dst = os.path.join(src, "hardware/interfaces/gatekeeper/1.0/software")
if os.path.isdir(gk_src):
    if os.path.isdir(gk_dst):
        shutil.rmtree(gk_dst)
    shutil.copytree(gk_src, gk_dst)
    print("gatekeeper software overlay ok")
else:
    print("gatekeeper software overlay missing; skipped")

prop = os.path.join(src, "device/redroid/redroid.mk")
s = read(prop)
old = "    android.hardware.gatekeeper@1.0-service \\\n"
new = "    android.hardware.gatekeeper@1.0-service.software \\\n"
if old in s:
    s = s.replace(old, new, 1)
    write(prop, s)
    print("redroid.mk gatekeeper service ok")
elif new not in s:
    raise SystemExit("redroid.mk: gatekeeper service marker not found")
PY

echo "applied Android 10 Mali vendor runtime to $SRC"
