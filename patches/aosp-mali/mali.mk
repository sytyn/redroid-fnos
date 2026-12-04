# Mali-G610 (RK3588) GPU userspace stack, prebuilt from Android 13 (VNDK 33).
# Used by the custom redroid Android 13 image with hardware rendering.

MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-redroid.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-default.so \
    lib64/hw/android.hardware.graphics.allocator-V1-bifrost.so \
    lib64/hw/android.hardware.graphics.allocator-V1-redroid.so \
    lib64/hw/android.hardware.graphics.allocator-V1-arm.so \
    lib64/hw/vulkan.rk3588.so \
    lib64/libgralloc_priv.so \
    lib64/libgralloc_priv_omx.so \
    lib64/libgpudataproducer.so \
    lib/egl/libGLES_mali.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-redroid.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-default.so \
    lib/hw/android.hardware.graphics.allocator-V1-bifrost.so \
    lib/hw/android.hardware.graphics.allocator-V1-redroid.so \
    lib/hw/android.hardware.graphics.allocator-V1-arm.so \
    lib/hw/vulkan.rk3588.so \
    lib/libgralloc_priv.so \
    lib/libgralloc_priv_omx.so \
    lib/libgpudataproducer.so

PRODUCT_COPY_FILES += $(foreach f,$(MALI_FILES),vendor/redroid/mali/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f))

PRODUCT_COPY_FILES += \
    vendor/redroid/mali/bin/hw/android.hardware.graphics.allocator-V1-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/android.hardware.graphics.allocator-V1-service \
    vendor/redroid/mali/etc/init/android.hardware.graphics.allocator-V1-service.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/android.hardware.graphics.allocator-V1-service.rc \
    vendor/redroid/mali/mali.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali.rc

# Platform/VNDK libs the prebuilt stack dlopen at runtime; a stripped
# redroid vendor image must carry its own copies (same r33 ABI as the blobs).
MALI_DEPS := \
    android.hardware.bluetooth.audio-impl.so \
    android.hardware.graphics.common@1.2.so \
    android.hardware.graphics.mapper@4.0.so \
    arm.graphics-V3-ndk.so \
    libbacktrace.so \
    libdmabufheap.so \
    libgralloctypes.so \
    libutilscallstack.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f))

# libdrm with SONAME libdrm.so.2 (what libGLES_mali / bifrost libs link).
# AOSP's external/libdrm installs plain "libdrm.so"; a PRODUCT_COPY_FILES
# entry of that name collides as a ninja target, so ship under a neutral
# name and let mali.rc symlink libdrm.so / libdrm.so.2 at boot.
PRODUCT_COPY_FILES += \
    vendor/redroid/mali/lib64/libdrm_stack.so:$(TARGET_COPY_OUT_VENDOR)/lib64/libdrm_stack.so \
    vendor/redroid/mali/lib/libdrm_stack.so:$(TARGET_COPY_OUT_VENDOR)/lib/libdrm_stack.so
