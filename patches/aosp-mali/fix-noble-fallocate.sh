#!/bin/bash
# /data on the build host is ext3, which does not support fallocate(2).
# AOSP's apexer calls /usr/bin/fallocate inside the noble chroot to size the
# APEX payload image, so it fails with "Operation not supported".
# Install a wrapper that falls back to truncate(1) (sparse file of same size).
#
# Usage: bash fix-noble-fallocate.sh [/path/to/noble]
set -e

R=${1:-/path/to/noble}
f="$R/usr/bin/fallocate"

if [ -f "$f" ] && grep -q "ext3-fallocate-wrapper" "$f"; then
  echo "fallocate wrapper already installed"
  exit 0
fi

if [ -f "$R/usr/bin/fallocate.real" ]; then
  # wrapper exists but was overwritten by an apt upgrade: restore nothing
  echo "fallocate.real exists, reinstalling wrapper"
else
  mv "$f" "$R/usr/bin/fallocate.real"
fi

cat > "$f" <<'EOF'
#!/bin/bash
# ext3-fallocate-wrapper: fall back to truncate when the filesystem has no
# fallocate(2) support (e.g. /data is ext3).
real=/usr/bin/fallocate.real
err=$("$real" "$@" 2>&1)
rc=$?
if [ $rc -eq 0 ]; then
  exit 0
fi
case "$err" in
  *"Operation not supported"*)
    size=""
    offset=""
    file=""
    args=("$@")
    i=0
    while [ $i -lt ${#args[@]} ]; do
      a=${args[$i]}
      case "$a" in
        -l|--length) i=$((i+1)); size=${args[$i]} ;;
        --length=*) size=${a#--length=} ;;
        -o|--offset) i=$((i+1)); offset=${args[$i]} ;;
        --offset=*) offset=${a#--offset=} ;;
        -*) : ;;
        *) file=$a ;;
      esac
      i=$((i+1))
    done
    if [ -n "$size" ] && [ -n "$file" ]; then
      if [ -n "$offset" ] && [ "$offset" != "0" ]; then
        # only simple byte offsets are handled
        case "$offset" in
          *[!0-9]*) ;;
          *) size=$((offset + ${size%[kKmMgGtT]})) ;;
        esac
      fi
      if truncate -s "$size" "$file"; then
        exit 0
      fi
    fi
    ;;
esac
printf '%s\n' "$err" >&2
exit $rc
EOF
chmod +x "$f"
echo "installed fallocate wrapper in $R"
