#!/bin/bash
# 构建打过补丁的 ws-scrcpy，并放入控制台构建上下文
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-/path/to/build/wss}"
DEST="${DEST:-/path/to/build/console/wss}"
PATCH="${PATCH:-$REPO_DIR/patches/ws-scrcpy-fnos.patch}"

mkdir -p "$WORK"
cd "$WORK"

if [ ! -f ws.tgz ]; then
    curl -fL --retry 3 -o ws.tgz \
        "https://gh-proxy.com/https://github.com/NetrisTV/ws-scrcpy/archive/refs/heads/master.tar.gz"
fi

rm -rf src && mkdir src && tar xzf ws.tgz -C src
cd src/ws-scrcpy-master
patch -p1 < "$PATCH"

# 必须 Node 16：node-pty@0.10 的 ABI
docker run --rm -v "$WORK:/w" -w /w/src/ws-scrcpy-master node:16-bullseye bash -lc \
    "npm install --ignore-scripts --no-audit --no-fund && npm rebuild node-pty && npm run dist:prod"

cd dist
docker run --rm -v "$WORK:/w" -w /w/src/ws-scrcpy-master/dist node:16-bullseye bash -lc \
    "npm install --omit=dev --ignore-scripts --no-audit --no-fund && npm rebuild node-pty"

rm -rf "$DEST"
cp -a "$WORK/src/ws-scrcpy-master/dist" "$DEST"
cp "$REPO_DIR/console/wss-config.yml" "$DEST/config.yml"

echo "ws-scrcpy ready: $DEST"
du -sh "$DEST"
