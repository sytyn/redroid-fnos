#!/bin/bash
# 安装/重装 fnOS 应用
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FPK="${1:-$REPO_DIR/dist/redroid.fpk}"

[ -f "$FPK" ] || { echo "找不到 $FPK"; exit 1; }

sudo appcenter-cli install-fpk "$FPK" -v 1
sudo appcenter-cli start redroid

echo "打开 fnOS 桌面 → Redroid 安卓"
