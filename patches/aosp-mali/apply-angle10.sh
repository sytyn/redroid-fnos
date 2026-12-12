#!/bin/bash
# Build ANGLE with the Android 10 toolchain and stage its EGL/GLES libraries
# into the Mali overlay.
#
# Android 10's libEGL can load a system ANGLE driver via ro.hardware.egl=angle
# (libEGL_angle / libGLESv1_CM_angle / libGLESv2_angle from /vendor/lib[64]/egl).
# ANGLE's Vulkan backend then talks to the Mali g13p0 Vulkan ICD
# (/vendor/lib[64]/hw/vulkan.rk3588.so), avoiding the A11-only Mali EGL/GLES
# driver's eglCreateImageKHR incompatibility.
#
# The Android 12 tree's external/angle (July 2021) is the version that works:
# it has native-fence support and fixes the old custom-command-buffer crash.
# It still builds with the A10 clang after the small Android.bp adaptations
# below.  The older A11 snapshot (2020) compiles too but crashes inside the
# Mali Vulkan ICD while beginning render passes.
#
# Usage:
#   ANGLE_SRC=/path/to/aosp12/external/angle \
#   OVERLAY=/path/to/mali-overlay10/mali \
#   CHROOT=/path/to/focal JOBS=48 \
#   apply-angle10.sh /path/to/aosp10
set -euo pipefail

SRC=${1:?usage: apply-angle10.sh AOSP_SRC}
ANGLE_SRC=${ANGLE_SRC:-/path/to/aosp12/external/angle}
OVERLAY=${OVERLAY:-/path/to/mali-overlay10/mali}
CHROOT=${CHROOT:-/path/to/focal}
JOBS=${JOBS:-$(nproc)}
LOG=${LOG:-/path/to/build-angle10.log}
DST=$SRC/external/angle

[ -f "$ANGLE_SRC/Android.bp" ] || {
    echo "ANGLE source not found: $ANGLE_SRC" >&2
    exit 1
}
[ -d "$CHROOT" ] || {
    echo "build chroot not found: $CHROOT" >&2
    exit 1
}

# 1. Copy the ANGLE snapshot into the A10 tree.
mkdir -p "$(dirname "$DST")"
rsync -a --delete "$ANGLE_SRC/" "$DST/"

# 2. Adapt Android.bp to the Android 10 Soong:
#    - A10 cc_genrule has no sdk_version property; the platform build is used
#      because libnativewindow is not an NDK stub in A10.
#    - A10 Soong has no license/default_applicable_licenses/package modules.
#    - the Java Settings app needs A11+ java_api_finder.
#    - keep libc++_static symbols private (see below).
python3 - "$DST/Android.bp" <<'PY'
import re
import sys

p = sys.argv[1]
s = open(p).read()

# A10 Soong does not accept these properties/modules.
s = re.sub(r"^[ \t]*sdk_version:.*\n", "", s, flags=re.M)
s = re.sub(r"^[ \t]*min_sdk_version:.*\n", "", s, flags=re.M)
s = re.sub(r"^[ \t]*default_applicable_licenses:.*\n(?:[ \t]+.*\n)*?[ \t]*\],\n", "", s,
           flags=re.M)
s = re.sub(r"license \{[^}]*\}\n", "", s)
s = re.sub(r"package \{\s*\}\n", "", s)

# Drop the Java app modules at the end.  The marker differs between the A11
# and A12 snapshots.
for marker in (
        'filegroup {\n    srcs: [\n        "src/**/*.java",',
        'filegroup {\n    srcs: [\n        "src/android_system_settings/src/com/android/angle/EmptyMainActivity.java",'):
    if marker in s:
        s = s.split(marker, 1)[0]
        break

# Build the shared libraries for the system image; mali10.mk copies them into
# /vendor.  A12 marks them vendor:true, whose static deps are not available in
# the vendor variant on A10.
s = s.replace("    vendor: true,\n", "")

# Keep ANGLE's static libc++ private.  Otherwise libhidlbase (loaded later by
# libvulkan) resolves std::locale::id against ANGLE's copy and aborts with
# std::bad_cast when ANGLE dlopens libvulkan.
if "--exclude-libs,libc++_static.a" not in s:
    for name in ("libEGL_angle", "libGLESv1_CM_angle", "libGLESv2_angle"):
        old = '    name: "%s",\n' % name
        new = ('    ldflags: [\n'
               '        "-Wl,--exclude-libs,libc++_static.a",\n'
               '        "-Wl,--exclude-libs,libc++abi.a",\n'
               '    ],\n'
               '    name: "%s",\n') % name
        if old not in s:
            raise SystemExit("Android.bp: missing module " + name)
        s = s.replace(old, new, 1)

# Hide the remaining libc++ symbols emitted into ANGLE's own objects (the
# archive exclusion above does not cover those).  The EGL/GLES entry points
# are annotated with default visibility, so they stay exported.
for name in ("libEGL_angle", "libGLESv1_CM_angle", "libGLESv2_angle"):
    idx = s.find('    name: "%s",\n' % name)
    if idx < 0:
        raise SystemExit("Android.bp: missing module " + name)
    cidx = s.find("    cflags: [\n", idx)
    if cidx < 0:
        raise SystemExit("Android.bp: cflags missing for " + name)
    ins = cidx + len("    cflags: [\n")
    if "-fvisibility=hidden" not in s[cidx:cidx + 2000]:
        s = s[:ins] + '        "-fvisibility=hidden",\n' + s[ins:]

open(p, "w").write(s)
print("patched", p)
PY

# 3. Build both 64- and 32-bit ANGLE libraries with the A10 toolchain.
for m in proc sys dev dev/pts; do
    grep -q " $CHROOT/$m " /proc/mounts || mount --bind "/$m" "$CHROOT/$m"
done
if mountpoint -q "$CHROOT/src"; then
    umount "$CHROOT/src" 2>/dev/null || umount -l "$CHROOT/src"
fi
mount --bind "$SRC" "$CHROOT/src"

chroot "$CHROOT" /bin/bash -lc \
    "cd /src && source build/envsetup.sh && lunch redroid_arm64-userdebug && SKIP_ABI_CHECKS=true m libEGL_angle libGLESv2_angle libGLESv1_CM_angle -j$JOBS" \
    2>&1 | tee "$LOG"

# 4. Stage the freshly built libraries into the overlay.  mali10.mk copies
# /vendor/lib[64]/egl/{libEGL_angle,libGLESv1_CM_angle,libGLESv2_angle}.so.
# A12 ANGLE installs into system/lib[64]/egl; the A11 snapshot installed into
# system/lib[64].  Accept both.
P=$SRC/out/target/product/redroid_arm64
for a in lib64 lib; do
    mkdir -p "$OVERLAY/$a/egl"
    for f in libEGL_angle.so libGLESv2_angle.so libGLESv1_CM_angle.so; do
        # A12 ANGLE installs into system/lib[64]/egl; the older A11 snapshot
        # installed into system/lib[64].  Prefer the egl/ copy: stale A11
        # binaries can still be present at the legacy path from earlier builds
        # and must not be staged (they crash inside the Mali Vulkan ICD).
        if [ -f "$P/system/$a/egl/$f" ]; then
            cp -f "$P/system/$a/egl/$f" "$OVERLAY/$a/egl/$f"
            rm -f "$P/system/$a/$f"
        elif [ -f "$P/system/$a/$f" ]; then
            cp -f "$P/system/$a/$f" "$OVERLAY/$a/egl/$f"
        else
            echo "missing built library: $f ($a)" >&2
            exit 1
        fi
    done
done

echo "ANGLE staged in $OVERLAY"
echo "Next:"
echo "  EGL_DRIVER=angle bash $(dirname "$0")/apply-mali10.sh $SRC $OVERLAY"
echo "  bash /path/to/build-aosp10.sh"
