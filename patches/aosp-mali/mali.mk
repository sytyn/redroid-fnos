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
    lib/egl/libGLES_mali.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-redroid.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-default.so \
    lib/hw/android.hardware.graphics.allocator-V1-bifrost.so \
    lib/hw/android.hardware.graphics.allocator-V1-redroid.so \
    lib/hw/android.hardware.graphics.allocator-V1-arm.so \
    lib/hw/vulkan.rk3588.so \
    lib/libgralloc_priv.so \
    lib/libgralloc_priv_omx.so

PRODUCT_COPY_FILES += $(foreach f,$(MALI_FILES),vendor/redroid/mali/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f))

PRODUCT_COPY_FILES += \
    vendor/redroid/mali/bin/hw/android.hardware.graphics.allocator-V1-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/android.hardware.graphics.allocator-V1-service \
    vendor/redroid/mali/etc/init/android.hardware.graphics.allocator-V1-service.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/android.hardware.graphics.allocator-V1-service.rc \
    vendor/redroid/mali/mali.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali.rc

# NOTE: AOSP forbids ELF files in PRODUCT_COPY_FILES (check-elf-prebuilt-
# product-copy-files). The BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES opt-out
# must be set in BoardConfig.mk (see apply-mali.sh) — product makefiles are
# imported as node data and cannot set it.
