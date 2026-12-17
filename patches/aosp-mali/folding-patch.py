#!/usr/bin/env python3
"""Fold the fnOS runtime patches back into the AOSP source tree.

Makes a clean `m` build produce an image that boots on fnOS/Redroid with
Mali without any post-import tar surgery:
  - device/redroid/manifest.xml: mapper 2.1+4.0; manifest 5.0
  - device/redroid/manifest_allocator.xml: AIDL allocator fragment, wired
    through DEVICE_MANIFEST_FILE with a TOP-RELATIVE path ($(LOCAL_PATH) is
    NOT expanded by the product-config parser there)
  - redroid_arm64/BoardConfig.mk: TARGET_BOARD_PLATFORM=rk3588, ELF copy opt-out
  - mali overlay: libgpudataproducer + dlopen'd platform libs + libdrm_stack
    (SONAME libdrm.so.2, aliased to libdrm.so/.so.2 by mali.rc symlinks)
  - redroid.prop: ro.board.platform=rk3588
  - vendor.mk: close the dangling PRODUCT_COPY_FILES continuation

Run AFTER apply-mali.sh has copied the overlay into the tree.
"""
import os
import shutil
import sys
import xml.etree.ElementTree as ET

SRC = sys.argv[1] if len(sys.argv) > 1 else "/path/to/aosp"


def write(path, text):
    open(path, "w").write(text)


ALLOC_FRAG = """<manifest version="1.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.allocator</name>
        <version>1</version>
        <fqname>IAllocator/default</fqname>
    </hal>
</manifest>
"""


def manifest_xml():
    # mapper 2.1 + 4.0 in the monolithic device manifest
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
    mapper24 = ("""    <hal format="hidl">
        <name>android.hardware.graphics.mapper</name>
        <transport arch="32+64">passthrough</transport>
        <version>2.1</version>
        <version>4.0</version>
        <interface>
            <name>IMapper</name>
            <instance>default</instance>
        </interface>
    </hal>
""")
    if "<version>4.0</version>" not in s:
        assert old21 in s, "mapper 2.1 block not found"
        s = s.replace(old21, mapper24, 1)
    s = s.replace('<manifest version="1.0"', '<manifest version="5.0"', 1)
    write(p, s)
    ET.parse(p)

    # AIDL allocator as a SEPARATE fragment: the monolithic device manifest
    # is split (fqname stripped) when merged into the vendor manifest.
    write(f"{SRC}/device/redroid/manifest_allocator.xml", ALLOC_FRAG)

    mk = f"{SRC}/device/redroid/redroid.mk"
    m = open(mk).read()
    if "manifest_allocator.xml" not in m:
        m += ("\n# AIDL allocator HAL (prebuilt Mali gralloc-v1 service)."
              " Path must be top-relative:$(LOCAL_PATH) is not expanded here.\n"
              "DEVICE_MANIFEST_FILE += device/redroid/manifest_allocator.xml\n")
        write(mk, m)
    print("manifest ok")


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

    # dlopen'd platform/VNDK deps + libdrm with the SONAME the blobs link.
    if "MALI_DEPS" not in s:
        s += """
# Platform/VNDK libs the prebuilt stack dlopen at runtime; a stripped
# redroid vendor image must carry its own copies (built in-tree => ABI-safe).
MALI_DEPS := \\
    android.hardware.graphics.common@1.2.so \\
    android.hardware.graphics.mapper@4.0.so \\
    arm.graphics-V3-ndk.so \\
    libbacktrace.so \\
    libdmabufheap.so \\
    libgpudataproducer.so \\
    libgralloctypes.so \\
    libutilscallstack.so

PRODUCT_COPY_FILES += \\
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \\
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f))

# libdrm built with SONAME libdrm.so.2 (what libGLES_mali/bifrost link);
# AOSP's external/libdrm installs a plain "libdrm.so" which collides as a
# ninja target, hence the neutral file name + mali.rc symlinks at boot.
PRODUCT_COPY_FILES += \\
    vendor/redroid/mali/lib64/libdrm_stack.so:$(TARGET_COPY_OUT_VENDOR)/lib64/libdrm_stack.so \\
    vendor/redroid/mali/lib/libdrm_stack.so:$(TARGET_COPY_OUT_VENDOR)/lib/libdrm_stack.so
"""
    write(p, s)
    print("mali.mk ok")


def mali_rc():
    p = f"{SRC}/vendor/redroid/mali/mali.rc"
    s = open(p).read()
    orig = s
    if "libdrm.so" not in s:
        s = s.replace("on early-init\n",
                      "on early-init\n"
                      "    # linker SONAME aliases for the stack-matching libdrm\n"
                      "    symlink /vendor/lib64/libdrm_stack.so /vendor/lib64/libdrm.so\n"
                      "    symlink /vendor/lib64/libdrm_stack.so /vendor/lib64/libdrm.so.2\n"
                      "    symlink /vendor/lib/libdrm_stack.so /vendor/lib/libdrm.so\n"
                      "    symlink /vendor/lib/libdrm_stack.so /vendor/lib/libdrm.so.2\n", 1)
    # The prebuilt Mali allocator opens dma-heap nodes read-write; ueventd's
    # 0444/0600 permissions make HWUI abort with EGL_BAD_ACCESS on fresh data.
    heap_nodes = ("system", "cma", "cma-uncached", "system-uncached",
                  "system-dma32", "system-uncached-dma32")
    for node in heap_nodes:
        s = s.replace(f"chmod 0444 /dev/dma_heap/{node}", f"chmod 0666 /dev/dma_heap/{node}")
    missing = "".join(
        f"    chmod 0666 /dev/dma_heap/{node}\n    chown system system /dev/dma_heap/{node}\n"
        for node in heap_nodes if f"/dev/dma_heap/{node}\n" not in s)
    if missing:
        anchor = "    chmod 0755 /vendor/bin/hw/"
        if anchor in s:
            s = s.replace(anchor, missing + anchor, 1)
        else:
            s = s.replace("on early-init\n", "on early-init\n" + missing, 1)
    if s != orig:
        write(p, s)
    print("mali.rc ok")


def props():
    p = f"{SRC}/device/redroid/redroid.prop"
    s = open(p).read()
    if "ro.board.platform" not in s:
        s += "ro.board.platform=rk3588\n"
        write(p, s)
    print("redroid.prop ok")


def vendor_mk():
    p = f"{SRC}/vendor/redroid/vendor.mk"
    s = open(p).read()
    if "    #\n$(call inherit-product, vendor/redroid/mali/mali.mk)" not in s:
        s = s.replace("\n$(call inherit-product, vendor/redroid/mali/mali.mk)",
                      "\n    #\n$(call inherit-product, vendor/redroid/mali/mali.mk)")
        write(p, s)
    print("vendor.mk ok")


if __name__ == "__main__":
    manifest_xml()
    board_config()
    mali_mk()
    mali_rc()
    props()
    vendor_mk()
    print("ALL PATCHED (rebuild with `m` to get a self-contained image)")
