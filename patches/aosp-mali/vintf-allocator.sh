#!/bin/bash
# Register the AIDL allocator in the VINTF manifest *fragment* directory
# (device manifest fragments are copied as-is; the main device manifest
# cannot host AIDL entries added via PRODUCT_COPY_FILES, so use /manifest/).
set -e
SRC=${1:-/path/to/aosp}
mkdir -p "$SRC/vendor/redroid/mali/vintf"
cat > "$SRC/vendor/redroid/mali/vintf/manifest_allocator.xml" <<'XML'
<manifest version="1.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.allocator</name>
        <version>1</version>
        <fqname>IAllocator/default</fqname>
    </hal>
</manifest>
XML
MK="$SRC/vendor/redroid/mali/mali.mk"
grep -q "manifest_allocator.xml" "$MK" || cat >> "$MK" <<'EOF'

# AIDL allocator registration (the prebuilt service binary cannot declare
# vintf_fragments itself).
PRODUCT_COPY_FILES += \
    vendor/redroid/mali/vintf/manifest_allocator.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_allocator.xml
EOF
echo "vintf fragment wired"
