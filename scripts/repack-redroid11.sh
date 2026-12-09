#!/usr/bin/env bash
# Re-pack the AOSP 11 Mali rootfs on fnOS and import it as a Docker image.
# Run from the Windows workstation with the two tars produced by
# build-aosp11.sh copied locally (or pass paths that scp can read).
#
#   ./repack-redroid11.sh <system.tgz> <vendor.tgz> [tag]
set -euo pipefail

HOST=${FNOS_HOST:-user@FNOS_HOST}
SYS=${1:?usage: repack-redroid11.sh system.tgz vendor.tgz [tag]}
VEN=${2:?usage: repack-redroid11.sh system.tgz vendor.tgz [tag]}
TAG=${3:-redroid/redroid:11.0.0-a-mali-wifi-bt}

scp "$SYS" "$HOST:/tmp/repack11-s.tgz.part"
scp "$VEN" "$HOST:/tmp/repack11-v.tgz.part"
ssh "$HOST" 'mv /tmp/repack11-s.tgz.part /tmp/repack11-s.tgz; mv /tmp/repack11-v.tgz.part /tmp/repack11-v.tgz'

ssh "$HOST" TAG="$TAG" 'bash -s' <<'REMOTE'
set -euo pipefail
W=/path/to/redroid-work/a11-import
TAG=${TAG:-redroid/redroid:11.0.0-a-mali-wifi-bt}
sudo -n rm -rf "$W"
mkdir -p "$W/rootfs"
cd "$W/rootfs"
echo "extract system..."
tar --xattrs -xzf /tmp/repack11-s.tgz
echo "extract vendor..."
mkdir -p vendor
tar --xattrs -xzf /tmp/repack11-v.tgz -C vendor
chmod -R u+w .
chmod 755 system/bin/* system/xbin/* vendor/bin/* vendor/bin/hw/* 2>/dev/null || true
test -e system/bin/init
test -e vendor/lib64/egl/libGLES_mali.so
test -e vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so
test -e vendor/bin/hw/android.hardware.graphics.allocator@4.0-service
echo "tar rootfs..."
tar --xattrs -cf "$W/all.tar" .
echo "docker import..."
sudo -n docker import --platform linux/arm64 \
  -c 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' \
  "$W/all.tar" "$TAG"
sudo -n docker image inspect "$TAG" --format '{{.Id}} {{.Size}}'
echo "IMPORTED $TAG"
REMOTE
