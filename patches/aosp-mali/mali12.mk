# Mali-G610 (RK3588) userspace from the Android 12 image
# (iceblacktea/redroid-arm64:12.0.0-250116, g13p0).
#
# Android 12 uses the HIDL gralloc mapper/allocator 2.0/4.0 stack (not the
# AIDL allocator used by Android 13), so this overlay intentionally differs
# from ../mali.mk.

MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib/egl/libGLES_mali.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.allocator@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.allocator@4.0-impl-bifrost.so \
    lib64/hw/vulkan.rk3588.so \
    lib/hw/vulkan.rk3588.so \
    lib64/libgralloc_priv.so \
    lib/libgralloc_priv.so \
    lib64/libgralloc_priv_omx.so \
    lib/libgralloc_priv_omx.so \
    lib64/libgpudataproducer.so \
    lib/libgpudataproducer.so

# Libraries the prebuilt Mali/gralloc stack links or dlopens.  Android 12's
# arm graphics NDK is named ...-ndk_platform.so, unlike Android 13.
MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali12/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali12/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali12/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali12/mali12.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali12.rc

# Android 12 has no in-tree allocator 4.0 service; use the one from the
# Android 12 vendor image.  The 2.0 service is already built by redroid.
PRODUCT_COPY_FILES += \
    vendor/redroid/mali12/bin/hw/android.hardware.graphics.allocator@4.0-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/android.hardware.graphics.allocator@4.0-service \
    vendor/redroid/mali12/etc/init/android.hardware.graphics.allocator@4.0-service.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/android.hardware.graphics.allocator@4.0-service.rc

# The g13p0 Mali EGL returns EGL_BAD_ACCESS from eglSetDamageRegionKHR(), and
# hwui treats that as fatal (launcher/SystemUI crash loop with "Failed to set
# damage region").  Disable buffer-age partial updates so hwui uses the
# discard swap behavior instead.
PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
