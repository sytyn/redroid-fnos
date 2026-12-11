# Mali-G610 (RK3588) userspace for Android 10, using a parallel A11 runtime.
#
# Android 10's framework stays on Gralloc 3 / redroid gralloc.  The Android 11
# g13p0 GPU stack (libGLES_mali + the bifrost gralloc4 HALs) is shipped
# unmodified under /vendor, together with its own A11 runtime in
# /vendor/lib[64]/a11.  Only the sphal namespace (used for SP-HALs such as
# libEGL_mali) searches that directory, so A10 vendor services keep using the
# A10 system runtime while the GPU stack uses A11 libc++/libhidlbase.
MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib/egl/libGLES_mali.so \
    lib64/hw/gralloc.bifrost.so \
    lib/hw/gralloc.bifrost.so \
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
    lib64/android.hardware.common-V1-ndk_platform.so \
    lib/android.hardware.common-V1-ndk_platform.so \
    lib64/android.hardware.graphics.allocator@4.0.so \
    lib/android.hardware.graphics.allocator@4.0.so \
    lib64/android.hardware.graphics.mapper@4.0.so \
    lib/android.hardware.graphics.mapper@4.0.so
MALI_RUNTIME := \
    lib64/a11/libc++.so \
    lib/a11/libc++.so \
    lib64/a11/libbase.so \
    lib/a11/libbase.so \
    lib64/a11/libhidlbase.so \
    lib/a11/libhidlbase.so \
    lib64/a11/libutils.so \
    lib/a11/libutils.so \
    lib64/a11/libcutils.so \
    lib/a11/libcutils.so \
    lib64/a11/libvndksupport.so \
    lib/a11/libvndksupport.so \
    lib64/a11/libprocessgroup.so \
    lib/a11/libprocessgroup.so \
    lib64/a11/libcgrouprc.so \
    lib/a11/libcgrouprc.so \
    lib64/a11/libdl_android.so \
    lib/a11/libdl_android.so \
    lib64/a11/libbinder.so \
    lib/a11/libbinder.so \
    lib64/a11/libbinderthreadstate.so \
    lib/a11/libbinderthreadstate.so \
    lib64/a11/libbinder_ndk.so \
    lib/a11/libbinder_ndk.so \
    lib64/a11/libandroid_runtime_lazy.so \
    lib/a11/libandroid_runtime_lazy.so \
    lib64/a11/liblog.so \
    lib/a11/liblog.so

MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_RUNTIME),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali10/mali10.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali10.rc

PRODUCT_PACKAGES += \
    libmali_unwind_shim

PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
