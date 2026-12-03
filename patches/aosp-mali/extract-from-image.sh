#!/bin/bash
# Extract the Mali-G610 userspace stack from the cnflysky RK3588 redroid image.
#
# Run this on the arm64 fnOS host that already has the image, or any arm64
# docker host. The extracted tarball is consumed by apply-mali.sh.
#
# Usage: extract-from-image.sh [OUT_TARBALL]
set -e

IMG=${IMG:-cnflysky/redroid-rk3588:lineage-20}
OUT=${1:-/tmp/mali-stack.tgz}
NAME=mali-extract-$$

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker create --name "$NAME" "$IMG" >/dev/null
WORK=$(mktemp -d)
for f in \
    lib64/egl/libGLES_mali.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.allocator-V1-bifrost.so \
    lib64/hw/android.hardware.graphics.allocator-V1-arm.so \
    lib64/hw/vulkan.rk3588.so \
    lib64/libgralloc_priv.so \
    lib64/libgralloc_priv_omx.so \
    bin/hw/android.hardware.graphics.allocator-V1-service \
    lib/egl/libGLES_mali.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.allocator-V1-bifrost.so \
    lib/hw/android.hardware.graphics.allocator-V1-arm.so \
    lib/hw/vulkan.rk3588.so \
    lib/libgralloc_priv.so \
    lib/libgralloc_priv_omx.so \
    etc/init/android.hardware.graphics.allocator-V1-service.rc
do
    mkdir -p "$WORK/$(dirname "$f")"
    docker cp "$NAME:/vendor/$f" "$WORK/$f"
done
tar -C "$WORK" -czf "$OUT" .
rm -rf "$WORK"
echo "wrote $OUT"
sha256sum "$OUT"
