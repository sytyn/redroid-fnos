#!/usr/bin/env python3
"""Fold the fnOS runtime patches back into the AOSP source tree.

Makes a clean `m` build produce an image that boots on fnOS/Redroid with
Mali without any post-import tar surgery:
  - device/redroid/manifest.xml: mapper 2.1+4.0, AIDL allocator, manifest 5.0
  - redroid_arm64/BoardConfig.mk: TARGET_BOARD_PLATFORM=rk3588, ELF copy opt-out
  - mali overlay: libgpudataproducer + the dlopen'd platform libs + vintf xml
  - vendor.mk: close the dangling PRODUCT_COPY_FILES continuation
"""
import sys
import xml.etree.ElementTree as ET

SRC = sys.argv[1] if len(sys.argv) > 1 else "/path/to/aosp"


def write(path, text):
    open(path, "w").write(text)


def manifest_xml():
    p = f"{SRC}/device/redroid/manifest.xml"
    s = open(p).read()
    old21 = ("""    <hal format="hidl">
        <name>android.hardware.graphics.mapper</name>
        <transport arch="32+64">passthrough</transport>
        <version>2.1</version>
        <interface>
            <name>IMapper</name>
            <instance>default</instance>
        </interface>
    </hal>
""")
    new = ("""    <hal format="hidl">
        <name>android.hardware.graphics.mapper</name>
        <transport arch="32+64">passthrough</transport>
        <version>2.1</version>
        <version>4.0</version>
        <interface>
            <name>IMapper</name>
            <instance>default</instance>
        </interface>
    </hal>
    <hal format="aidl">
        <name>android.hardware.graphics.allocator</name>
        <version>1</version>
        <fqname>IAllocator/default</fqname>
    </hal>
""")
    if "<version>4.0</version>" not in s:
        assert old21 in s, "mapper 2.1 block not found"
        s = s.replace(old21, new, 1)
    s = s.replace('<manifest version="1.0"', '<manifest version="5.0"', 1)
    write(p, s)
    ET.parse(p)
    print("manifest.xml ok")


def board_config():
    p = f"{SRC}/device/redroid/redroid_arm64/BoardConfig.mk"
    s = open(p).read()
    if "TARGET_BOARD_PLATFORM" not in s:
        s += "\n# rk3588 bifrost gralloc asserts on this\nTARGET_BOARD_PLATFORM := rk3588\n"
    if "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES" not in s:
        s += ("\n# the prebuilt Mali stack is copied via PRODUCT_COPY_FILES\n"
              "BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true\n")
    write(p, s)
    print("BoardConfig.mk ok")


def mali_mk():
    p = f"{SRC}/vendor/redroid/mali/mali.mk"
    s = open(p).read()
    if "libgpudataproducer" not in s:
        s = s.replace("    lib64/libgralloc_priv_omx.so \\",
                      "    lib64/libgralloc_priv_omx.so \\\n    lib64/libgpudataproducer.so \\")
        s = s.replace("    lib/libgralloc_priv_omx.so",
                      "    lib/libgralloc_priv_omx.so \\\n    lib/libgpudataproducer.so")
    if "libbacktrace" not in s:
        s += """
# Libraries the prebuilt Mali gralloc/allocator stack dlopen at runtime.
# On a full Android these are platform/VNDK libs; a redroid vendor image is
# stripped of them, so ship copies under /vendor (same versions as the stack).
MALI_DEPS := \\
    lib64/libbacktrace.so \\
    lib64/libutilscallstack.so \\
    lib64/libdmabufheap.so \\
    lib64/libgralloctypes.so \\
    lib64/android.hardware.graphics.mapper@4.0.so \\
    lib64/android.hardware.graphics.common@1.2.so \\
    lib64/arm.graphics-V3-ndk.so \\
    lib/android.hardware.graphics.mapper@4.0.so \\
    lib/android.hardware.graphics.common@1.2.so \\
    lib/arm.graphics-V3-ndk.so

PRODUCT_COPY_FILES += $(foreach f,$(MALI_DEPS),vendor/redroid/mali/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f))
"""
    write(p, s)
    print("mali.mk ok")


def vintf_frag():
    p = f"{SRC}/vendor/redroid/mali/vintf/manifest_allocator.xml"
    import os
    os.makedirs(os.path.dirname(p), exist_ok=True)
    write(p, """<manifest version="1.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.allocator</name>
        <version>1</version>
        <fqname>IAllocator/default</fqname>
    </hal>
</manifest>
""")
    mk = f"{SRC}/vendor/redroid/mali/mali.mk"
    s = open(mk).read()
    if "manifest_allocator.xml" not in s:
        s += ("\nPRODUCT_COPY_FILES += \\\n"
              "    vendor/redroid/mali/vintf/manifest_allocator.xml:"
              "$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_allocator.xml\n")
        write(mk, s)
    print("vintf frag ok")


def vendor_mk():
    p = f"{SRC}/vendor/redroid/vendor.mk"
    s = open(p).read()
    if "    #\n$(call inherit-product, vendor/redroid/mali/mali.mk)" not in s:
        s = s.replace("\n$(call inherit-product, vendor/redroid/mali/mali.mk)",
                      "\n    #\n$(call inherit-product, vendor/redroid/mali/mali.mk)")
        write(p, s)
    print("vendor.mk ok")


def build_prop():
    p = f"{SRC}/device/redroid/redroid.prop"
    s = open(p).read()
    if "ro.board.platform" not in s:
        s += "ro.board.platform=rk3588\n"
        write(p, s)
    print("redroid.prop ok")


if __name__ == "__main__":
    manifest_xml()
    board_config()
    mali_mk()
    vintf_frag()
    vendor_mk()
    build_prop()
    print("ALL PATCHED (rebuild with `m` to get a self-contained image)")
