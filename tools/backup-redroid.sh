#!/usr/bin/env bash
#
# redroid 备份脚本 —— 在【旧机器】上以 root 执行
#
#   用法:
#     sudo -i
#     bash backup-redroid.sh
#     或指定输出目录:  DEST=/mnt/usb/redroid-bak bash backup-redroid.sh
#
#   可选环境变量:
#     DEST=/path                 输出目录(默认 /path/to/redroid-backup-<时间>)
#     SKIP_DATA=1                只备份镜像/配置, 不打包 /data 数据(数据量大时先试跑)
#     ALL_VOLUMES=1              备份所有命名卷(不只 redroid 用到的)
#     COMPRESS=zstd|gzip|none    镜像压缩方式(默认 zstd, 没有则自动 gzip)
#
set -Eeuo pipefail

TS="$(date +%Y%m%d-%H%M%S)"
DEST="${DEST:-/path/to/redroid-backup-$TS}"
COMPRESS="${COMPRESS:-zstd}"
SKIP_DATA="${SKIP_DATA:-0}"
ALL_VOLUMES="${ALL_VOLUMES:-0}"

log(){ printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
warn(){ printf '[%s] WARN: %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
die(){ printf '[%s] FATAL: %s\n' "$(date +%H:%M:%S)" "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || die "请用 root 执行:  sudo -i  然后重跑"
command -v docker >/dev/null 2>&1 || die "找不到 docker 命令"
docker info >/dev/null 2>&1 || die "docker 守护进程不可用"

command -v jq >/dev/null 2>&1 || {
  warn "缺少 jq, 尝试安装..."
  if command -v apt-get >/dev/null 2>&1; then apt-get update -qq && apt-get install -y -qq jq
  elif command -v dnf >/dev/null 2>&1; then dnf install -y -q jq
  elif command -v yum >/dev/null 2>&1; then yum install -y -q jq
  else die "请先手动安装 jq"; fi
}

mkdir -p "$DEST"/{meta,images,volumes,files,containers}
log "输出目录: $DEST"

# ---------------------------------------------------------------- 1. 主机与 docker 元数据
log "采集主机信息..."
{
  echo "### date"; date
  echo "### uname"; uname -a
  echo "### os-release"; cat /etc/os-release 2>/dev/null || true
  echo "### docker version"; docker version
  echo "### docker info"; docker info
} >"$DEST/meta/host.txt" 2>&1

df -hT    >"$DEST/meta/df.txt"    2>&1 || true
free -h   >"$DEST/meta/mem.txt"   2>&1 || true
lscpu     >"$DEST/meta/cpu.txt"   2>&1 || true
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,MODEL,SERIAL >"$DEST/meta/lsblk.txt" 2>&1 || true
ip -br addr >"$DEST/meta/ip.txt"  2>&1 || true
cat /proc/cmdline >"$DEST/meta/cmdline.txt" 2>&1 || true
ls -l /dev/binder* /dev/*binder* 2>/dev/null >"$DEST/meta/binder-dev.txt" || true
lsmod 2>/dev/null | grep -Ei 'binder|ashmem' >"$DEST/meta/binder-lsmod.txt" || true

{
  echo "### containers"
  docker ps -a --format '{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
  echo; echo "### images"
  docker images --digests
  echo; echo "### volumes"
  docker volume ls
  echo; echo "### networks"
  docker network ls
  echo; echo "### compose"
  docker compose ls 2>/dev/null || true
} >"$DEST/meta/inventory.txt" 2>&1

docker ps -aq | xargs -r docker inspect >"$DEST/meta/containers-inspect.json" 2>/dev/null || true
docker network ls -q | xargs -r docker network inspect >"$DEST/meta/networks-inspect.json" 2>/dev/null || true

# ---------------------------------------------------------------- 2. 识别 redroid 容器
mapfile -t CIDS < <(docker ps -aq || true)
REDROID_CIDS=()
for id in "${CIDS[@]:-}"; do
  [[ -n "$id" ]] || continue
  img="$(docker inspect -f '{{.Config.Image}}' "$id" 2>/dev/null || true)"
  if [[ "$img" =~ (redroid|android|houdini|waydroid) ]]; then
    REDROID_CIDS+=("$id")
  fi
done

if ((${#REDROID_CIDS[@]} == 0)) || [[ -z "${REDROID_CIDS[0]:-}" ]]; then
  warn "没找到 redroid 相关容器, 将备份全部容器的挂载点与全部镜像标签"
  REDROID_CIDS=("${CIDS[@]:-}")
fi
log "redroid 相关容器: ${#REDROID_CIDS[@]} 个"

# ---------------------------------------------------------------- 3. 导出镜像
save_image(){
  local img="$1" base out
  base="$(printf '%s' "$img" | tr '/:@' '___')"
  out="$DEST/images/$base.tar"
  log "  docker save $img"
  docker save -o "$out" "$img"
  case "$COMPRESS" in
    zstd) if command -v zstd >/dev/null 2>&1; then zstd -q -T0 -3 --rm "$out"; else gzip -9 "$out"; fi ;;
    gzip) gzip -9 "$out" ;;
    none) ;;
  esac
  docker image inspect "$img" >"$DEST/images/$base.inspect.json" 2>/dev/null || true
}

if [[ "${SKIP_IMAGES:-0}" == "1" ]]; then
  log "SKIP_IMAGES=1, 跳过镜像导出"
else
log "导出镜像..."
mapfile -t IMGS < <(
  { docker ps -a --format '{{.Image}}'; docker images --format '{{.Repository}}:{{.Tag}}'; } \
  | grep -Eiv '^<none>' | sort -u || true
)
for img in "${IMGS[@]:-}"; do
  [[ -n "$img" ]] || continue
  if [[ "$img" =~ (redroid|android|houdini|waydroid) ]]; then
    save_image "$img" || warn "镜像导出失败: $img"
  fi
done
if ((${#IMGS[@]} > 0)); then
  printf '%s\n' "${IMGS[@]}" >"$DEST/images/all-image-tags.txt"
fi
fi

# ---------------------------------------------------------------- 4. 生成重建命令
log "生成容器重建脚本..."
for id in "${REDROID_CIDS[@]:-}"; do
  [[ -n "$id" ]] || continue
  name="$(docker inspect -f '{{.Name}}' "$id" | sed 's#^/##')"
  docker inspect "$id" >"$DEST/containers/$name.inspect.json"
  jq -r '
    (if type == "array" then .[0] else . end)
    | . as $c
    | "docker run -d"
    + " --name " + (.Name[1:]|@sh)
    + (if .HostConfig.Privileged then " --privileged" else "" end)
    + (if (.HostConfig.RestartPolicy.Name // "no") != "no"
         then " --restart " + (.HostConfig.RestartPolicy.Name|@sh) else "" end)
    + (if (.HostConfig.NetworkMode // "") != "" and (.HostConfig.NetworkMode // "") != "default"
         then " --network " + (.HostConfig.NetworkMode|@sh) else "" end)
    + ([ .HostConfig.PortBindings // {} | to_entries[] | .key as $k | (.value // [])[]
         | " --publish " + (if .HostIp and .HostIp != "" then .HostIp else "0.0.0.0" end)
           + ":" + .HostPort + ":" + ($k|sub("/.*$";""))
       ] | join(""))
    + ([ .Config.Env // [] | .[] | select(test("^(PATH|HOSTNAME|HOME|TERM)=")|not)
         | " --env \(@sh)" ] | join(""))
    + ([ .Mounts // [] | .[]
         | if .Type == "bind" then " --volume " + (.Source|@sh) + ":" + (.Destination|@sh) + (if .RW then "" else ":ro" end)
           else " --volume " + (.Name|@sh) + ":" + (.Destination|@sh) end
       ] | join(""))
    + (if (.HostConfig.Devices // [] | length) > 0
         then ([ .HostConfig.Devices[] | " --device " + .PathOnHost + ":" + .PathInContainer ] | join("")) else "" end)
    + (if (.HostConfig.CapAdd // [] | length) > 0
         then ([ .HostConfig.CapAdd[] | " --cap-add " + . ] | join("")) else "" end)
    + " " + (.Config.Image|@sh)
    + (if ((.Config.Cmd // []) | length) > 0
         then " " + ([ .Config.Cmd[] | @sh ] | join(" ")) else "" end)
  ' "$DEST/containers/$name.inspect.json" >"$DEST/containers/$name.run"
  echo "# 原容器: $name" >>"$DEST/containers/$name.run"
  log "  $name.run"
done

# ---------------------------------------------------------------- 5. 备份挂载数据
if [[ "$SKIP_DATA" == "1" ]]; then
  warn "SKIP_DATA=1, 跳过数据目录打包"
else
  declare -A SEEN=()
  log "打包挂载数据..."
  for id in "${REDROID_CIDS[@]:-}"; do
    [[ -n "$id" ]] || continue
    while IFS=$'\t' read -r mtype msrc mdst; do
      [[ -n "$msrc" ]] || continue
      key="$mtype:$msrc"
      [[ -n "${SEEN[$key]:-}" ]] && continue
      SEEN[$key]=1
      cname="$(docker inspect -f '{{.Name}}' "$id" | sed 's#^/##')"
      base="$(printf '%s' "$mdst" | sed 's#^/##; s#/#_#g')"
      base="${cname}__${base}"
      out="$DEST/volumes/${base}.tar"
      if [[ "$mtype" == "bind" ]]; then
        [[ -d "$msrc" ]] || { warn "挂载源不存在, 跳过: $msrc"; continue; }
        log "  bind  $msrc -> ${base}.tar"
        tar -C "$(dirname "$msrc")" --numeric-owner -cf "$out" "$(basename "$msrc")"
      else
        [[ -d "/var/lib/docker/volumes/$msrc/_data" ]] || { warn "卷不存在, 跳过: $msrc"; continue; }
        log "  volume $msrc -> ${base}.tar"
        tar -C "/var/lib/docker/volumes/$msrc/_data" --numeric-owner -cf "$out" .
      fi
      case "$COMPRESS" in
        zstd) command -v zstd >/dev/null 2>&1 && zstd -q -T0 -3 --rm "$out" ;;
        gzip) gzip -9 "$out" ;;
      esac
    done < <(docker inspect -f '{{range .Mounts}}{{.Type}}{{"\t"}}{{.Source}}{{"\t"}}{{.Destination}}{{"\n"}}{{end}}' "$id")
  done
fi

if [[ "$ALL_VOLUMES" == "1" ]]; then
  log "打包所有命名卷..."
  mkdir -p "$DEST/volumes-all"
  while read -r v; do
    [[ -n "$v" ]] || continue
    log "  volume $v"
    tar -C "/var/lib/docker/volumes/$v/_data" --numeric-owner -cf "$DEST/volumes-all/$v.tar" .
    case "$COMPRESS" in
      zstd) command -v zstd >/dev/null 2>&1 && zstd -q -T0 -3 --rm "$DEST/volumes-all/$v.tar" ;;
      gzip) gzip -9 "$DEST/volumes-all/$v.tar" ;;
    esac
  done < <(docker volume ls -q)
fi

# ---------------------------------------------------------------- 6. 备份配置文件
log "备份配置文件..."
for f in /etc/docker/daemon.json /etc/docker/key.json \
         /etc/modprobe.d/redroid.conf /etc/modules-load.d/redroid.conf \
         /etc/sysctl.d/*.conf /etc/fstab /etc/network/interfaces; do
  [[ -f "$f" ]] && cp -a "$f" "$DEST/files/" || true
done
crontab -l >"$DEST/files/root-crontab.txt" 2>/dev/null || true
systemctl list-units --type=service --all 2>/dev/null | grep -Ei 'redroid|docker' >"$DEST/files/services.txt" || true

log "搜索 compose 文件..."
while IFS= read -r f; do
  rel="$(printf '%s' "$f" | sed 's#^/##; s#/#_#g')"
  cp -a "$f" "$DEST/files/compose-$rel"
  log "  $f"
done < <(find /root /home /opt /srv /etc/docker /usr/local -maxdepth 5 \
           \( -name 'docker-compose*.y*ml' -o -name 'compose*.y*ml' \) 2>/dev/null | head -50)

# ---------------------------------------------------------------- 7. 校验与清单
log "生成校验和..."
( cd "$DEST" && find . -type f ! -name 'SHA256SUMS' -print0 | sort -z | xargs -0 sha256sum >SHA256SUMS )

cat >"$DEST/RESTORE-README.txt" <<'EOF'
redroid 备份包
==============
images/       : docker save 出来的镜像 (tar.zst / tar.gz)
containers/   : 每个容器的 inspect JSON + 自动生成的重建 docker run 命令
volumes/      : redroid 挂载的 /data 等目录
volumes-all/  : (可选) 所有命名卷
files/        : daemon.json / modprobe 配置 / compose 文件 / crontab
meta/         : 主机、磁盘、网络、docker 清单

在新机器(fnOS)上恢复:
  1) 安装 docker, 载入 binder 驱动/挂载 binderfs  (见 PLAN.md)
  2) docker load -i images/xxx.tar.zst
  3) 按 containers/<name>.run 里的命令启动(注意改端口和数据路径)
  4) tar --numeric-owner -xpf volumes/<dst>.tar -C /你的数据目录
  5) 校验: sha256sum -c SHA256SUMS
EOF

du -sh "$DEST" >"$DEST/meta/backup-size.txt" 2>/dev/null || true

log "完成: $DEST"
log "大小: $(cat "$DEST/meta/backup-size.txt" 2>/dev/null || echo '?')"
log ""
log "下一步 —— 把备份拷到别的机器/U盘:"
log "  rsync -avP --info=progress2 $DEST/  user@另一台机器:/path/"
log "或打包后 scp:"
log "  tar -C $(dirname "$DEST") -cf - $(basename "$DEST") | zstd -T0 -3 > /tmp/redroid-backup-$TS.tar.zst"
