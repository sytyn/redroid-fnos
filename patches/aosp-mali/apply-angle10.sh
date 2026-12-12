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
# The A11 tree's external/angle is a 2020 rvc-dev snapshot, close enough to the
# A10 tree that it builds with the A10 clang; see docs/10-handoff.md section 6.
#
# Usage:
#   ANGLE_SRC=/path/to/aosp11/external/angle \
#   OVERLAY=/path/to/mali-overlay10/mali \
#   CHROOT=/path/to/focal JOBS=48 \
#   apply-angle10.sh /path/to/aosp10
set -euo pipefail

SRC=${1:?usage: apply-angle10.sh AOSP_SRC}
ANGLE_SRC=${ANGLE_SRC:-/path/to/aosp11/external/angle}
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

# 1. Copy the A11 ANGLE snapshot into the A10 tree.
mkdir -p "$(dirname "$DST")"
rsync -a --delete "$ANGLE_SRC/" "$DST/"

# 2. Adapt Android.bp to the Android 10 Soong:
#    - A10 cc_genrule has no sdk_version property.
#    - libnativewindow is not an NDK stub in A10, so build ANGLE against the
#      A10 platform (still with the A10 toolchain) instead of sdk_version=28.
#    - the Settings app / Java helpers need A11-only java_api_finder.
python3 - "$DST/Android.bp" <<'PY'
import re
import sys

p = sys.argv[1]
s = open(p).read()

# Drop every sdk_version line (cc_genrule rejects it on A10; for cc modules the
# platform build is what A10 can satisfy).
s = re.sub(r"^[ \t]*sdk_version:.*\n", "", s, flags=re.M)

# Drop the Java app modules (ANGLE_Srcs / ANGLE_library / ANGLE).
marker = 'filegroup {\n    srcs: [\n        "src/**/*.java",'
if marker in s:
    s = s.split(marker, 1)[0]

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
P=$SRC/out/target/product/redroid_arm64
for a in lib64 lib; do
    mkdir -p "$OVERLAY/$a/egl"
    for f in libEGL_angle.so libGLESv2_angle.so libGLESv1_CM_angle.so; do
        for cand in "$P/system/$a/$f" "$P/system/$a/egl/$f"; do
            if [ -f "$cand" ]; then
                cp -f "$cand" "$OVERLAY/$a/egl/$f"
                break
            fi
        done
        [ -f "$OVERLAY/$a/egl/$f" ] || {
            echo "missing built library: $f ($a)" >&2
            exit 1
        }
    done
done

echo "ANGLE staged in $OVERLAY"
echo "Next:"
echo "  EGL_DRIVER=angle bash $(dirname "$0")/apply-mali10.sh $SRC $OVERLAY"
echo "  bash /path/to/build-aosp10.sh"
