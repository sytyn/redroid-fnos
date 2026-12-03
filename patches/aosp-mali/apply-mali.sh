#!/bin/bash
# Apply the Mali-G610 (RK3588) userspace stack to a redroid AOSP source tree.
#
# Usage: apply-mali.sh /path/to/aosp-src /path/to/mali-overlay/mali
set -e

SRC=${1:?usage: apply-mali.sh AOSP_SRC MALI_OVERLAY}
OVERLAY=${2:-/path/to/mali-overlay/mali}

rm -rf "$SRC/vendor/redroid/mali"
cp -a "$OVERLAY" "$SRC/vendor/redroid/mali"

# Fold the runtime fixes discovered on fnOS (board platform, vintf registration,
# dlopen'd deps, ELF-copy opt-out) back into the source tree.
python3 "$(dirname "$0")/folding-patch.py" "$SRC"

echo "applied Mali overlay to $SRC"
