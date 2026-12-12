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
# GLES driver selected through ro.hardware.egl.  "mali" is the bootable
# baseline (A11 g13p0 EGL/GLES); "angle" selects the ANGLE EGL/GLES pair built
# with the A10 toolchain (Vulkan backend -> Mali Vulkan ICD).
EGL_DRIVER=${EGL_DRIVER:-mali}
export EGL_DRIVER

# 1. vendor overlay + the A10-built libc ABI shim
mkdir -p "$MALI"
cp -a "$OVERLAY"/. "$MALI"/
cp -a "$HERE/mali10.mk" "$HERE/mali10.rc" "$MALI/"

# Redroid gralloc: dma-buf allocation + width/height/format/usage/stride in
# private_handle_t, consumed by the native mapper4 shim.
cp -f "$HERE/gralloc10/gralloc_priv.h" "$SRC/vendor/redroid/gralloc/gralloc_priv.h"
cp -f "$HERE/gralloc10/gralloc.cpp" "$SRC/vendor/redroid/gralloc/gralloc.cpp"
cp -f "$HERE/gralloc10/mapper.cpp" "$SRC/vendor/redroid/gralloc/mapper.cpp"
cp -f "$HERE/gralloc10/framebuffer.cpp" "$SRC/vendor/redroid/gralloc/framebuffer.cpp"
rm -rf "$MALI/allocator4" "$MALI/runtime"
cp -a "$HERE/mali10-runtime" "$MALI/runtime"

# The A11 libc++ needs _Unwind_*@LIBC_R / strtod_l@LIBC_O, which A10 bionic
# does not export.  Rename the A11 runtime with an _a11 suffix and rewrite its
# dependents so A10 vendor services keep using the A10 runtime while the GPU
# stack and the native mapper4 shim use the A11 one.
if ! command -v patchelf >/dev/null 2>&1; then
    echo "patchelf is required for the Mali runtime" >&2
    exit 1
fi
python3 - "$MALI" <<'PY'
import os
import subprocess
import sys

mali = sys.argv[1]

rename = {
    "libc++.so": "libc++_a11.so",
    "libbase.so": "libbase_a11.so",
    "libhidlbase.so": "libhidlbase_a11.so",
    "libutils.so": "libutils_a11.so",
    "libcutils.so": "libcutils_a11.so",
    "libvndksupport.so": "libvndksupport_a11.so",
    "libprocessgroup.so": "libprocessgroup_a11.so",
    "libcgrouprc.so": "libcgrouprc_a11.so",
    "libdl_android.so": "libdl_android_a11.so",
    "libbinder.so": "libbinder_a11.so",
    "libbinderthreadstate.so": "libbinderthreadstate_a11.so",
    "libbinder_ndk.so": "libbinder_ndk_a11.so",
    "libandroid_runtime_lazy.so": "libandroid_runtime_lazy_a11.so",
    "liblog.so": "liblog_a11.so",
}

runtime = list(rename.keys())
gpu = [
    "egl/libGLES_mali.so",
    "hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so",
    "hw/android.hardware.graphics.mapper@4.0-impl.so",
    "android.hardware.graphics.mapper@4.0.so",
    "libgralloctypes.so",
    "android.hardware.graphics.common-V1-ndk_platform.so",
    "android.hardware.common-V1-ndk_platform.so",
    "libdmabufheap.so",
    "arm.graphics-V3-ndk_platform.so",
]


def run(args):
    subprocess.run(args, check=False, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL)


for a in ("lib64", "lib"):
    d = os.path.join(mali, a)
    for rel in gpu + runtime:
        p = os.path.join(d, rel)
        if not os.path.isfile(p):
            continue
        for old, new in rename.items():
            run(["patchelf", "--replace-needed", old, new, p])
    for old, new in rename.items():
        p = os.path.join(d, old)
        if not os.path.isfile(p):
            continue
        run(["patchelf", "--set-soname", new, p])
        os.replace(p, os.path.join(d, new))
for a in ("lib64", "lib"):
    p = os.path.join(mali, a, "libc++_a11.so")
    if os.path.isfile(p):
        run(["patchelf", "--add-needed", "libmali_unwind_shim.so", p])
print("A11 runtime renamed to *_a11")
PY

# A12-built ANGLE libraries reference unversioned _Unwind_* symbols.
for a in lib64 lib; do
    for f in libEGL_angle.so libGLESv2_angle.so libGLESv1_CM_angle.so; do
        p="$MALI/$a/egl/$f"
        [ -f "$p" ] && patchelf --add-needed libmali_unwind_shim_unversioned.so "$p" 2>/dev/null || true
    done
done

# 2. AHardwareBuffer_getId backport (the A11 GPU stack needs it)
python3 - "$SRC" "$HERE" <<'PY'
import os
import re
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

# 3c. A10's Vulkan loader blocks in EnumerateDeviceExtensionProperties until
# SurfaceFlinger creates service.sf.present_timestamp.  SurfaceFlinger only
# creates it after RenderEngine::create(); when the GLES RenderEngine is backed
# by ANGLE/Vulkan, that is a deadlock during graphics init.  The property's
# default is "true", so skip the blocking wait.
vkd = os.path.join(src, "frameworks/native/vulkan/libvulkan/driver.cpp")
if os.path.isfile(vkd):
    s = read(vkd)
    needle = "    android::base::WaitForPropertyCreation(timestamp_property);\n"
    if needle in s:
        s = s.replace(
            needle,
            "    // SurfaceFlinger sets this only after RenderEngine::create(); the\n"
            "    // default is \"true\", so do not block a Vulkan-backed RenderEngine.\n",
            1)
        write(vkd, s)
    print("libvulkan present_timestamp wait ok")

# 3d. When ANGLE is loaded as the system EGL driver (ro.hardware.egl=angle,
# A10's attempt_to_load_system_driver path), the wrapper must not touch the
# ANativeWindow: ANGLE's Vulkan WSI calls native_window_api_connect() itself.
# A10 gates that on angleBackend, which the system-driver path never sets, so
# set it when the suffix is "angle".  (useAngle stays false, keeping the normal
# eglGetDisplay fallback.)
egl_entries = os.path.join(
    src, "frameworks/native/opengl/libs/EGL/Loader.cpp")
if os.path.isfile(egl_entries):
    s = read(egl_entries)
    old = """    dso = load_system_driver("EGL", suffix, exact);
    if (dso) {
        initialize_api(dso, cnx, EGL);
"""
    new = """    dso = load_system_driver("EGL", suffix, exact);
    if (dso) {
        if (suffix && !strcmp(suffix, "angle")) {
            // ANGLE's Vulkan WSI owns all native_window_* calls.
            cnx->angleBackend = EGL_PLATFORM_ANGLE_TYPE_VULKAN_ANGLE;
        }
        initialize_api(dso, cnx, EGL);
"""
    if old in s:
        s = s.replace(old, new, 1)
        write(egl_entries, s)
    print("libEGL angle system-driver backend ok")

# 3e. Declare mapper@4.0 as a passthrough HAL.  The A11 Mali Vulkan driver
# calls IMapper::getService("default", false); A10's getRawServiceInternal only
# falls back to passthrough when VINTF says the HAL is passthrough, so without
# this entry the driver gets a null IMapper and crashes in vkCreateSwapchainKHR.
mapper_manifest = os.path.join(here, "manifest_mapper4.xml")
if os.path.isfile(mapper_manifest):
    import shutil
    shutil.copyfile(
        mapper_manifest, os.path.join(src, "device/redroid/manifest_mapper4.xml"))
    prop = os.path.join(src, "device/redroid/redroid.mk")
    s = read(prop)
    if "manifest_mapper4.xml" not in s:
        if not s.endswith("\n"):
            s += "\n"
        s += "\nDEVICE_MANIFEST_FILE += device/redroid/manifest_mapper4.xml\n"
        write(prop, s)
    print("mapper@4.0 passthrough manifest ok")

# 3f. RenderEngine waits on buffer fences with EGL_SYNC_NATIVE_FENCE_ANDROID,
# which needs EGL_ANDROID_native_fence_sync.  ANGLE's Vulkan backend advertises
# EGL_KHR_wait_sync but not native fence import, so SyncFeatures::useWaitSync()
# returned true while waitFence() bailed out, making every SurfaceFlinger
# composition fail its fence wait (black screen, app dequeueBuffer timeouts).
# Only use the EGL wait path when native fences are actually available; the
# native Mali driver advertises them, ANGLE falls back to Fence::waitForever.
sync_features = os.path.join(src, "frameworks/native/libs/gui/SyncFeatures.cpp")
if os.path.isfile(sync_features):
    s = read(sync_features)
    old = """bool SyncFeatures::useWaitSync() const {
    return (useNativeFenceSync() || useFenceSync()) && mHasWaitSync;
}"""
    new = """bool SyncFeatures::useWaitSync() const {
    // RenderEngine waits with EGL_SYNC_NATIVE_FENCE_ANDROID; EGL_KHR_wait_sync
    // alone cannot import an Android fence fd.
    return useNativeFenceSync() && mHasWaitSync;
}"""
    if old in s:
        s = s.replace(old, new, 1)
        write(sync_features, s)
    print("SyncFeatures native-fence wait ok")

# 3g. GLExtensions::waitFence() needs both native fence import and wait-sync,
# but bindExternalTextureBuffer() only checked hasWaitSync().  With ANGLE's
# Vulkan backend (wait-sync yes, native-fence no) the caller took the EGL path
# and waitFence() immediately failed.  Tie hasWaitSync() to native fence
# support so SurfaceFlinger uses Fence::waitForever with ANGLE.
glext = os.path.join(
    src, "frameworks/native/libs/renderengine/gl/GLExtensions.h")
if os.path.isfile(glext):
    s = read(glext)
    old = "    bool hasWaitSync() const { return mHasWaitSync; }"
    new = ("    bool hasWaitSync() const { return mHasWaitSync && mHasNativeFenceSync; }")
    if old in s:
        s = s.replace(old, new, 1)
        write(glext, s)
    print("GLExtensions native-fence wait gate ok")

# 4. Build the native mapper4 shim against the A10 toolchain.  The A10
# interface source is copied in; the shim is loaded by the Mali stack through
# the sphal namespace where the A10 runtime is available.
import shutil

for src_dir, dst_dir in [
    (os.path.join(here, "graphics10/mapper4"),
     os.path.join(src, "hardware/interfaces/graphics/mapper/4.0")),
    (os.path.join(here, "mapper4-shim"),
     os.path.join(src, "vendor/redroid/mali10/mapper4-shim")),
]:
    if os.path.isdir(dst_dir):
        shutil.rmtree(dst_dir)
    shutil.copytree(src_dir, dst_dir)

vndk_list = os.path.join(src, "build/make/target/product/gsi/29.txt")
s = read(vndk_list)
s = s.replace("VNDK-SP: android.hardware.graphics.mapper@4.0.so\n", "")
anchor = "VNDK-SP: android.hardware.graphics.mapper@3.0.so\n"
if anchor not in s:
    raise SystemExit("29.txt: mapper@3.0 anchor not found")
s = s.replace(anchor, anchor + "VNDK-SP: android.hardware.graphics.mapper@4.0.so\n", 1)
write(vndk_list, s)
print("mapper4 shim source + VNDK entry ok")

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
egl_driver = os.environ.get("EGL_DRIVER", "mali")
# Repeated applies used to append one more copy of this block every time;
# collapse them all into a single canonical block so the last value wins
# deterministically.
s = re.sub(
    r"\n?PRODUCT_PROPERTY_OVERRIDES \+= \\\n"
    r"    ro\.hardware\.egl=[^\n]* \\\n"
    r"    ro\.hardware\.gralloc=[^\n]* \\\n"
    r"    ro\.hardware\.vulkan=[^\n]* \\\n"
    r"    ro\.board\.platform=[^\n]*\n",
    "", s)
if not s.endswith("\n"):
    s += "\n"
s += ("\nPRODUCT_PROPERTY_OVERRIDES += \\\n"
      "    ro.hardware.egl=%s \\\n"
      "    ro.hardware.gralloc=redroid \\\n"
      "    ro.hardware.vulkan=rk3588 \\\n"
      "    ro.board.platform=rk3588\n") % egl_driver
write(prop, s)
print("redroid.mk props ok (egl=%s)" % egl_driver)

# A10 framework keeps using redroid gralloc3; the A11 Mali driver reads the
# extended handle metadata through the native mapper4 shim.
s = read(prop)
if "ro.hardware.gralloc=redroid" not in s:
    if "ro.hardware.gralloc=bifrost" in s:
        s = s.replace("ro.hardware.gralloc=bifrost", "ro.hardware.gralloc=redroid")
    elif "ro.hardware.gralloc" not in s:
        s += "\nPRODUCT_PROPERTY_OVERRIDES += ro.hardware.gralloc=redroid\n"
    write(prop, s)
print("redroid.mk gralloc=redroid ok")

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
