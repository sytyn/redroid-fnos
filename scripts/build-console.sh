#!/bin/bash
# 在 NAS 上构建控制台镜像并重启应用
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-/path/to/build/console}"
APP_DIR="${APP_DIR:-/path/to/redroid-app}"

mkdir -p "$WORK"

if [ "$REPO_DIR/console" != "$WORK" ]; then
    cp -a "$REPO_DIR/console/index.js" "$REPO_DIR/console/public" "$REPO_DIR/console/Dockerfile" "$REPO_DIR/console/fake-wifi-setup.sh" "$WORK/"
    if [ -d "$WORK/wss" ]; then
        cp "$REPO_DIR/console/wss-config.yml" "$WORK/wss/config.yml"
    fi
fi

[ -d "$WORK/wss" ] || { echo "缺少 $WORK/wss，请先运行 build-wss.sh"; exit 1; }

cd "$WORK"
docker build -t redroid-console:1 .

TRIM_APPDEST="$APP_DIR/target" bash "$APP_DIR/cmd/main" start
sleep 3
docker ps --format '{{.Names}}\t{{.Status}}' | grep redroid-console
