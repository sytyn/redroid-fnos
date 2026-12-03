#!/bin/bash
# 在 fnOS 上编译并加载 ashmem 模块（Android 15/16 必需）
set -euo pipefail

K=$(uname -r)
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-/path/to/build/rmods}"
PATCH="${PATCH:-$REPO_DIR/patches/ashmem-6.18.patch}"

echo "kernel: $K"
[ -d "/lib/modules/$K/build" ] || { echo "缺少内核头文件: /lib/modules/$K/build"; exit 1; }

mkdir -p "$WORK"
cd "$WORK"

if [ ! -f m.tgz ]; then
    curl -fL --retry 3 -o m.tgz \
        "https://gh-proxy.com/https://github.com/remote-android/redroid-modules/archive/refs/heads/master.tar.gz"
fi

rm -rf src && mkdir src && tar xzf m.tgz -C src
cd src/redroid-modules-master
patch -p1 < "$PATCH"

cd ashmem
make -C "/lib/modules/$K/build" M="$PWD" modules

mkdir -p "/lib/modules/$K/updates"
cp ashmem_linux.ko "/lib/modules/$K/updates/"
depmod -a || true
echo ashmem_linux > /etc/modules-load.d/redroid-ashmem.conf

modprobe -r ashmem_linux 2>/dev/null || true
modprobe ashmem_linux

echo "--- result ---"
ls -l /dev/ashmem
lsmod | grep ashmem || true
