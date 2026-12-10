# Mali-G610 (RK3588) userspace for Android 10.
#
# Android 10's libui only knows gralloc 2/3.  We backport a minimal Gralloc4
# wrapper (see gralloc4-a10/) and reuse the Android 11 g13p0 stack:
#   - mapper/allocator 4.0 interface libs are built from the 4.0 HAL sources
#     copied into the A10 tree (system side) and shipped to vendor here so the
#     prebuilt impl/service can resolve them through the vendor namespace;
#   - libgralloctypes / libdmabufheap / the AIDL graphics common NDK lib are
#     taken from the Android 11 build;
#   - the allocator 4.0 service is the prebuilt Android 12 vendor binary.

MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib/egl/libGLES_mali.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl.so \
    lib64/hw/android.hardware.graphics.allocator@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.allocator@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.allocator@4.0-impl.so \
    lib/hw/android.hardware.graphics.allocator@4.0-impl.so \
    lib64/hw/vulkan.rk3588.so \
    lib/hw/vulkan.rk3588.so \
    lib64/libgralloc_priv.so \
    lib/libgralloc_priv.so \
    lib64/libgralloc_priv_omx.so \
    lib/libgralloc_priv_omx.so \
    lib64/libgpudataproducer.so \
    lib/libgpudataproducer.so \
    lib64/libdmabufheap.so \
    lib/libdmabufheap.so \
    lib64/libgralloctypes.so \
    lib/libgralloctypes.so \
    lib64/android.hardware.graphics.common-V1-ndk_platform.so \
    lib/android.hardware.graphics.common-V1-ndk_platform.so \
    lib64/android.hardware.graphics.mapper@4.0.so \
    lib/android.hardware.graphics.mapper@4.0.so \
    lib64/android.hardware.graphics.allocator@4.0.so \
    lib/android.hardware.graphics.allocator@4.0.so

MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali10/mali10.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali10.rc

PRODUCT_COPY_FILES += \
    vendor/redroid/mali10/bin/hw/android.hardware.graphics.allocator@4.0-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/android.hardware.graphics.allocator@4.0-service \
    vendor/redroid/mali10/etc/init/android.hardware.graphics.allocator@4.0-service.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/android.hardware.graphics.allocator@4.0-service.rc

# g13p0's eglSetDamageRegionKHR() returns EGL_BAD_ACCESS and hwui treats that
# as fatal; disable buffer-age partial updates.
PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
