#!/usr/bin/env bash
#
# 在 fnOS 上恢复 redroid
#   用法: sudo bash restore-redroid-fnos.sh <备份目录> [数据目录]
#   例:   sudo bash restore-redroid-fnos.sh /path/to/bak/redroid-backup-20261202-101500 /path/to/docker/redroid
#
set -Eeuo pipefail

BK="${1:-}"; [[ -n "$BK" && -d "$BK" ]] || { echo "用法: $0 <备份目录> [数据目录]" >&2; exit 1; }
DATA_DIR="${2:-/path/to/docker/redroid}"
BK="$(cd "$BK" && pwd)"

log(){ printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die(){ log "FATAL: $*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || die "请用 root"
command -v docker >/dev/null || die "没有 docker"
command -v zstd    >/dev/null || log "没有 zstd, 将用 gzip 处理 .gz 包"

# ---------------------------------------------------------------- 1. binder 检查
log "检查 binder..."
if [[ ! -e /dev/binderfs/binder-control ]]; then
  log "未发现 /dev/binderfs, 尝试挂载..."
  mkdir -p /dev/binderfs
  if mount -t binderfs binderfs /dev/binderfs 2>/dev/null; then
    log "binderfs 挂载成功"
  else
    die "binderfs 挂载失败 —— fnOS 内核未启用 CONFIG_ANDROID_BINDERFS。
  先到应用中心装 binder_linux 驱动, 或参考 PLAN.md 第 4 节路线 C。"
  fi
fi
ls /dev/binderfs

# ---------------------------------------------------------------- 2. 校验
log "校验备份..."
if [[ -f "$BK/SHA256SUMS" ]]; then
  ( cd "$BK" && sha256sum -c --quiet SHA256SUMS ) || die "校验失败, 备份包已损坏, 停止"
  log "校验通过"
else
  log "没有 SHA256SUMS, 跳过校验"
fi

# ---------------------------------------------------------------- 3. 载入镜像
log "载入镜像..."
shopt -s nullglob
n=0
for f in "$BK"/images/*.tar.zst; do
  [[ -f "$f" ]] || continue
  log "  $(basename "$f")"
  zstd -dc "$f" | docker load
  n=$((n+1))
done
for f in "$BK"/images/*.tar.gz "$BK"/images/*.tar; do
  [[ -f "$f" ]] || continue
  log "  $(basename "$f")"
  docker load -i "$f"
  n=$((n+1))
done
shopt -u nullglob
((n > 0)) || log "没有找到镜像包"
docker images | grep -Ei 'redroid|android' || true

# ---------------------------------------------------------------- 4. 解包数据
log "解包数据到 $DATA_DIR ..."
mkdir -p "$DATA_DIR"
shopt -s nullglob
for f in "$BK"/volumes/*.tar.zst; do
  [[ -f "$f" ]] || continue
  stem="$(basename "$f" .tar.zst)"
  log "  $stem -> $DATA_DIR/$stem"
  mkdir -p "$DATA_DIR/$stem"
  zstd -dc "$f" | tar --numeric-owner -xpf - -C "$DATA_DIR/$stem"
done
for f in "$BK"/volumes/*.tar.gz "$BK"/volumes/*.tar; do
  [[ -f "$f" ]] || continue
  stem="$(basename "$f")"; stem="${stem%.tar*}"; stem="${stem%.tar}"
  log "  $stem -> $DATA_DIR/$stem"
  mkdir -p "$DATA_DIR/$stem"
  tar --numeric-owner -xpf "$f" -C "$DATA_DIR/$stem"
done
shopt -u nullglob

# ---------------------------------------------------------------- 5. 重建命令
echo
log "备份时的容器重建命令如下, 请按需修改路径/端口后手动执行:"
echo "-----------------------------------------------------------------"
for f in "$BK"/containers/*.run; do
  [[ -f "$f" ]] || continue
  echo "# ---------- $(basename "$f") ----------"
  cat "$f"
  echo
done
echo "-----------------------------------------------------------------"
log "提示: 原数据路径可能不同, 把 --volume 的宿主路径换成 $DATA_DIR/<子目录>"
log "必须保留: --privileged / --volume /dev/binderfs:/dev/binderfs / -p 5555:5555"
