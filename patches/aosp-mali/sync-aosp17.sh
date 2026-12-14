#!/bin/bash
# Sync AOSP 17 (android-17.0.0_r1) + the redroid device/vendor projects.
#
# Usage: sync-aosp17.sh [/path/to/aosp17]
#
# Notes:
#  - redroid upstream has no redroid-17.0.0 branch; device_redroid uses the
#    newest available (redroid-16.0.0) and vendor_redroid uses master.
#  - USTC rate-limits large -j values; keep -j2 with retries.
set -euo pipefail

SRC=${1:-/path/to/aosp17}
HERE=$(cd "$(dirname "$0")" && pwd)
AOSP_MANIFEST=${AOSP_MANIFEST:-https://mirrors.ustc.edu.cn/aosp/platform/manifest}
BRANCH=${BRANCH:-android-17.0.0_r1}

mkdir -p "$SRC"
cd "$SRC"

if [ ! -d .repo ]; then
    export REPO_URL=${REPO_URL:-file:///path/to/redroid-mirror/git-repo}
    repo init -u "$AOSP_MANIFEST" -b "$BRANCH" --depth=1 --repo-rev=stable
fi

mkdir -p .repo/local_manifests
cp -f "$HERE/local_manifests17.xml" .repo/local_manifests/redroid.xml

repo sync -c -j2 --retry-fetches=10 --no-tags --no-clone-bundle

echo "=== SYNCED $(date -Is) ==="
