#!/bin/bash
# Import the A17 redroid_arm64 build (system-cur.tgz / vendor-cur.tgz) and
# inject the A13/A15 Mali (g18p0) userspace + ANGLE runtime config, following
# the A15/A16 injection steps.
#
# Run on the test host (has docker, /tmp/mali15.tgz).
# Usage: bash import-angle17.sh [TAG]
set -euo pipefail

W=${W:-/path/to/redroid-work/a17-import}
TAG=${1:-${TAG:-redroid/redroid:17.0.0-angle}}
SYS=${SYS:-/path/to/redroid-work/system-cur.tgz}
VEN=${VEN:-/path/to/redroid-work/vendor-cur.tgz}
MALI=${MALI:-/tmp/mali15.tgz}
INIT_FIRST=${INIT_FIRST:-/path/to/redroid-work/a17-init-first-stage}
ROOT=$W/rootfs

sudo rm -rf "$W"
sudo mkdir -p "$ROOT" "$ROOT/vendor"

echo "extract system..."
sudo tar --xattrs --numeric-owner -xzf "$SYS" -C "$ROOT"
echo "extract vendor..."
sudo tar --xattrs --numeric-owner -xzf "$VEN" -C "$ROOT/vendor"
sudo chmod -R u+w "$ROOT"
test -e "$ROOT/system/bin/init"
test -e "$ROOT/vendor/build.prop"

# AOSP 17 splits init: /system/bin/init is the second-stage binary and the
# first-stage init (ramdisk /init) is built as init_first_stage.  A container
# has no ramdisk, so /init must be the first-stage binary.  Newer
# system-cur.tgz already ships it; older ones only have the symlink.
if [ -L "$ROOT/init" ]; then
  test -e "$INIT_FIRST"
  sudo rm -f "$ROOT/init"
  sudo install -m 755 -o 0 -g 2000 "$INIT_FIRST" "$ROOT/init"
else
  test -x "$ROOT/init"
  echo "using first-stage /init from system tar"
fi

echo "inject mali userspace..."
sudo tar --xattrs --numeric-owner -xzf "$MALI" -C "$ROOT/vendor"

# AOSP 17 libbase no longer exports the old Basename(std::string const&)
# symbol referenced by the A13 libbacktrace/libutilscallstack/libunwindstack.
# Replace the vendor unwind stack with A17's own system copies.
for f in libunwindstack.so libutilscallstack.so; do
  if [ -f "$ROOT/system/lib64/$f" ]; then
    sudo cp -f "$ROOT/system/lib64/$f" "$ROOT/vendor/lib64/$f"
    sudo chmod 755 "$ROOT/vendor/lib64/$f"
  fi
done
sudo rm -f "$ROOT/vendor/lib64/libbacktrace.so"

# Test-host /path/to/fnos-volume is Btrfs with trimacl: extracting the Mali tar over the
# vendor skeleton (whose dirs are 0:2000) re-owns the merged dirs to 1000:1001,
# and trimacl rewrites drwxr-xr-x to drwx---r-x (0705).  The radio uid 1001
# then matches the `---` group bits and cannot open /vendor/lib64/libcutils.so,
# so rild crash-loops in the linker with "libcutils.so not found".  Normalize
# vendor directory modes after all injections.
sudo find "$ROOT/vendor" -type d -exec chmod 755 {} +

# AOSP 17 SystemServer validates FEATURE_BLUETOOTH against installed/enabled
# Bluetooth services.  bt-disable.sh disables com.android.bluetooth at
# sys.boot_completed=1, so on the next boot BluetoothService aborts with
# "Conflicting system configuration detected".  Drop the vendor feature flag so
# SystemServer skips Bluetooth entirely ("No Bluetooth Service").
sudo sed -i '/android\.hardware\.bluetooth"/d' \
  "$ROOT/vendor/etc/permissions/handheld_core_hardware.xml"

# Use A17's own liblzma for the vendor namespace (A13 libunwindstack needs it).
sudo mkdir -p "$ROOT/vendor/lib" "$ROOT/vendor/lib64"
sudo cp -f "$ROOT/system/lib64/liblzma.so" "$ROOT/vendor/lib64/liblzma.so"
sudo cp -f "$ROOT/system/lib/liblzma.so" "$ROOT/vendor/lib/liblzma.so"

# ro.board.platform is empty in the device_redroid build; mapper@4.0-impl-bifrost
# calls get_rk_board_platform() and needs rk3588.
sudo sed -i 's/^ro\.board\.platform=.*/ro.board.platform=rk3588/' "$ROOT/vendor/build.prop"

# guest mode: use rk3588 Vulkan ICD instead of SwiftShader pastel.
sudo sed -i 's/setprop ro\.hardware\.vulkan pastel/setprop ro.hardware.vulkan rk3588/' \
  "$ROOT/vendor/bin/gpu_config.sh"

# VINTF: AIDL allocator V1 fragment + mapper @4.0 in the vendor manifest.
sudo tee "$ROOT/vendor/etc/vintf/manifest/manifest_allocator.xml" >/dev/null <<'XML'
<manifest version="1.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.allocator</name>
        <version>1</version>
        <fqname>IAllocator/default</fqname>
    </hal>
</manifest>
XML

python3 - "$ROOT/vendor/etc/vintf/manifest.xml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
if '@4.0::IMapper/default' not in s:
    old = '        <fqname>@2.1::IMapper/default</fqname>\n'
    assert s.count(old) == 1, "mapper @2.1 fragment not found"
    s = s.replace(old, old + '        <fqname>@4.0::IMapper/default</fqname>\n')
    open(p, "w").write(s)
    print("patched mapper @4.0 into vendor manifest.xml")
else:
    print("mapper @4.0 already present")
PY

sudo chmod 755 "$ROOT/vendor/bin/"* "$ROOT/vendor/bin/hw/"* \
  "$ROOT/system/bin/"* "$ROOT/system/xbin/"* 2>/dev/null || true

test -e "$ROOT/vendor/lib64/egl/libGLES_mali.so"
test -e "$ROOT/vendor/lib64/hw/vulkan.rk3588.so"
test -e "$ROOT/vendor/bin/hw/android.hardware.graphics.allocator-V1-service"
test -e "$ROOT/vendor/etc/init/mali.rc"
test -e "$ROOT/vendor/bin/bt-disable.sh"

# Container safety on a shared-kernel redroid host:
#  - Android init writes "i" to /proc/sysrq-trigger when a reboot_on_failure
#    service fails (or on shutdown).  /proc is not namespaced for sysrq, so
#    this kills every process on the host.  Repoint the embedded path to
#    /dev/null (same string length, NUL padded).
#  - Drop reboot_on_failure from system/vendor rc files so failed container
#    services don't trigger a shutdown at all.
echo "safety patch init sysrq path..."
sudo python3 - "$ROOT" <<'PY'
import sys
from pathlib import Path
root = Path(sys.argv[1])
old = b"/proc/sysrq-trigger"
new = b"/dev/null" + b"\0" * (len(old) - len(b"/dev/null"))
for rel in ("init", "system/bin/init"):
    p = root / rel
    if not p.exists():
        continue
    b = p.read_bytes()
    n = b.count(old)
    if n:
        p.write_bytes(b.replace(old, new))
    print(f"  {rel}: patched {n} sysrq path(s)")
n_files = 0
for base in ("system/etc/init", "vendor/etc/init"):
    d = root / base
    if not d.exists():
        continue
    for p in d.rglob("*.rc"):
        lines = p.read_text(errors="replace").splitlines(keepends=True)
        keep = [ln for ln in lines if "reboot_on_failure" not in ln]
        if len(keep) != len(lines):
            p.write_text("".join(keep))
            n_files += 1
print(f"  removed reboot_on_failure from {n_files} rc file(s)")
PY

echo "docker import -> $TAG ..."
sudo tar --xattrs --numeric-owner -C "$ROOT" -cf - . | sudo docker import \
  --platform linux/arm64 \
  -c 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' \
  -c 'CMD ["androidboot.hardware=redroid","androidboot.redroid_gpu_mode=guest","androidboot.use_memfd=false","ro.adb.secure=0"]' \
  - "$TAG"
sudo docker image inspect "$TAG" --format '{{.Id}} {{.Size}}'

sudo rm -rf "$W"
echo "IMPORTED $TAG"
