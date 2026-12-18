#!/usr/bin/env bash
# Re-pack the AOSP 13 Mali rootfs on fnOS for sytyn and (re)create the
# console-managed instance. Run from anywhere with access to FNOS_HOST.
#
#   ./repack-redroid13.sh <system.tgz> <vendor.tgz> [tag]
#
# Prereq: the two tars were produced on the builder with --xattrs (see
# docs/08-aosp-build.md). The fold-in fixes (libgpudataproducer, dlopen deps,
# vintf registration, ro.board.platform=rk3588) are applied here if missing,
# so old tars still produce a bootable image.
set -euo pipefail

HOST=${FNOS_HOST:?set FNOS_HOST, e.g. user@your-fnos-host}
SYS=${1:?usage: repack-redroid13.sh system.tgz vendor.tgz [tag]}
VEN=${2:?usage: repack-redroid13.sh system.tgz vendor.tgz [tag]}
TAG=${3:-redroid/redroid:13.0.0-sytyn}
CTR=redroid-android13aosp

scp "$SYS" "$VEN" "$HOST:/tmp/repack13-s.tgz.part" 2>/dev/null
ssh "$HOST" 'mv /tmp/repack13-s.tgz.part /tmp/repack13-s.tgz' 
scp "$VEN" "$HOST:/tmp/repack13-v.tgz.part"
ssh "$HOST" 'mv /tmp/repack13-v.tgz.part /tmp/repack13-v.tgz'

ssh "$HOST" TAG="$TAG" CTR="$CTR" 'bash -s' <<'"'"'REMOTE'"'"'
set -euo pipefail
W=/path/to/redroid-import/repack
CNF=cnflysky/redroid-rk3588:lineage-20
sudo -n rm -rf $W && mkdir -p $W/rootfs
cd $W/rootfs
tar --xattrs -xzf /tmp/repack13-s.tgz
mkdir -p vendor && tar --xattrs -xzf /tmp/repack13-v.tgz -C vendor
# preserve exec bits (imported tars can lose them via some scp/tar paths)
chmod -R u+w .
[ -d system/bin ] && chmod 755 system/bin/* system/xbin/* 2>/dev/null || true
[ -d vendor/bin ] && chmod 755 vendor/bin/* vendor/bin/hw/* 2>/dev/null || true

# --- fold-in fixes (idempotent) ---
if [ ! -f vendor/lib64/libgpudataproducer.so ]; then
  CID=$(sudo -n docker ps -q -f ancestor=$CNF | head -1)
  [ -n "$CID" ] || CID=$(sudo -n docker ps -aq -f ancestor=$CNF | head -1)
  M=$(sudo -n docker inspect ${CID:-$CNF} --format "{{.GraphDriver.Data.MergedDir}}" 2>/dev/null)
  for l in libgpudataproducer.so libbacktrace.so libutilscallstack.so libdmabufheap.so \
           libgralloctypes.so android.hardware.graphics.mapper@4.0.so \
           android.hardware.graphics.common@1.2.so arm.graphics-V3-ndk.so; do
    for a in lib64 lib; do
      src=$M/vendor/$a/$l; [ -f "$src" ] || src=$M/system/$a/$l
      [ -f "$src" ] && sudo -n cp "$src" vendor/$a/$l || true
    done
  done
  sudo -n cp $M/vendor/etc/vintf/manifest/manifest_allocator.xml vendor/etc/vintf/manifest/ 2>/dev/null || true
fi
grep -q "<version>4.0</version>" vendor/etc/vintf/manifest.xml 2>/dev/null || {
  python3 - vendor/etc/vintf/manifest.xml <<'"'"'PY'"'"'
import sys, re
p=sys.argv[1]; s=open(p).read()
s=s.replace("        <version>2.1</version>\n        <interface>\n            <name>IMapper</name>",
            "        <version>2.1</version>\n        <version>4.0</version>\n        <interface>\n            <name>IMapper</name>",1)
open(p,"w").write(s)
PY
}
sed -i "s/^ro.board.platform=$/ro.board.platform=rk3588/" vendor/build.prop
tar --xattrs -cf $W/all.tar .
sudo -n docker import -c "ENTRYPOINT [\"/init\", \"androidboot.hardware=redroid\"]" $W/all.tar $TAG >/dev/null
sudo -n docker rm -f $CTR 2>/dev/null || true
echo "IMPORTED $TAG"
REMOTE

echo "now start it from the console (instance android13aosp, port 5557)"
