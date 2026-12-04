# Platform/VNDK libraries that the prebuilt Mali gralloc/allocator stack
# dlopen at runtime. The redroid vendor image is stripped of them, so the
# r33-compiled Mali binaries need matching copies. All of these build from
# this very source tree, guaranteeing ABI parity with android-13.0.0_r82
# (32-bit variants come automatically via TARGET_2ND_ARCH).
PRODUCT_PACKAGES += \
    android.hardware.graphics.mapper@4.0 \
    android.hardware.graphics.common@1.2 \
    android.hardware.graphics.common-V3-ndk \
    libdmabufheap \
    libgralloctypes \
    libutilscallstack \
    libbacktrace
