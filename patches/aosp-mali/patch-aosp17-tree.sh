#!/bin/bash
# Idempotent AOSP 17 tree adaptations for the redroid_arm64 build.
#
# Usage: bash patch-aosp17-tree.sh [/path/to/aosp17]
set -e

SRC=${1:-/path/to/aosp17}

# A17 platform already defines avcenc (external/libavc/examples) and
# vainfo (external/libva-utils); device/redroid-prebuilts used to provide
# prebuilt copies.  Drop those two from the prebuilt bin list on A17.
f="$SRC/device/redroid-prebuilts/Android.mk"
if [ -f "$f" ] && ! grep -q "filter-out avcenc vainfo" "$f"; then
  python3 - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = """ifeq (,$(filter $(PLATFORM_VERSION), 15 16))
bins:=avcenc h264encode hevcencode jpegenc vp8enc vp9enc vainfo
"""
new = """ifeq (,$(filter $(PLATFORM_VERSION), 15 16))
bins:=avcenc h264encode hevcencode jpegenc vp8enc vp9enc vainfo
ifneq (,$(filter $(PLATFORM_VERSION), 17 Baklava))
bins := $(filter-out avcenc vainfo,$(bins))
endif
"""
assert s.count(old) == 1, "prebuilt bin block not found"
open(p, "w").write(s.replace(old, new))
PY
  echo "patched: device/redroid-prebuilts avcenc/vainfo duplicate"
fi
