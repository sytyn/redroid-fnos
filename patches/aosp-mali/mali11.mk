# Mali-G610 (RK3588) userspace for Android 11.
#
# The binaries are the Android 12 (g13p0, iceblacktea/redroid-arm64) stack.
# Android 11 already ships the gralloc4 stack (libui's Gralloc4Mapper /
# Gralloc4Allocator, hardware/interfaces/graphics/mapper@4.0 and
# allocator@4.0), so the Android 12 bifrost HALs are ABI-compatible here.
#
# Android 11 does NOT build the allocator 4.0 *service* (only the interface),
# so the prebuilt service from the Android 12 vendor image is used.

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
    lib/libgpudataproducer.so

# Libraries the prebuilt Mali/gralloc stack links or dlopens.  Android 11's
# arm graphics NDK prebuilt is named ...-ndk_platform.so (same as 12).
# Android 11 has no system/memory/libdmabufheap (it still ships libion), so
# the VNDK copy from the Android 12 image is bundled here.  It only depends on
# liblog/libc++, both present in 11.
MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so \
    libdmabufheap.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali11/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali11/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali11/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali11/mali11.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali11.rc

# The gralloc4 interface libraries are built from the Android 11 source tree;
# list them so the vendor variants are installed for the prebuilt HAL/service.
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator@4.0 \
    android.hardware.graphics.mapper@4.0

# Android 11 has no in-tree allocator 4.0 service; use the one from the
# Android 12 vendor image.  The 2.0 service is already built by redroid and
# keeps serving clients that ask for 2.0, but libui prefers 4.0.
PRODUCT_COPY_FILES += \
    vendor/redroid/mali11/bin/hw/android.hardware.graphics.allocator@4.0-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/android.hardware.graphics.allocator@4.0-service \
    vendor/redroid/mali11/etc/init/android.hardware.graphics.allocator@4.0-service.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/android.hardware.graphics.allocator@4.0-service.rc

# g13p0's eglSetDamageRegionKHR() returns EGL_BAD_ACCESS and hwui treats that
# as fatal (launcher/SystemUI crash loop with "Failed to set damage region").
# Disable buffer-age partial updates so hwui uses discard swap behavior.
PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
