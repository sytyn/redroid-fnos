# Mali-G610 (RK3588) userspace for Android 10, using a parallel A11 runtime.
#
# Android 10's framework stays on Gralloc 3 / redroid gralloc.  The Android 11
# g13p0 GPU stack (libGLES_mali + mapper@4.0-impl-bifrost) is shipped with its
# own libc++/libhidlbase/binder runtime under /vendor; the sphal namespace is
# extended to see /system/lib64 so libnativewindow/libui (A10, with the
# AHardwareBuffer_getId backport) can be used by the GPU stack.
MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib/egl/libGLES_mali.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so \
    lib64/hw/android.hardware.graphics.mapper@4.0-impl.so \
    lib/hw/android.hardware.graphics.mapper@4.0-impl.so \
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
    lib64/android.hardware.graphics.mapper@4.0.so \
    lib/android.hardware.graphics.mapper@4.0.so \
    lib64/libc++.so \
    lib/libc++.so \
    lib64/libbase.so \
    lib/libbase.so \
    lib64/libhidlbase.so \
    lib/libhidlbase.so \
    lib64/libutils.so \
    lib/libutils.so \
    lib64/libcutils.so \
    lib/libcutils.so \
    lib64/libvndksupport.so \
    lib/libvndksupport.so \
    lib64/libprocessgroup.so \
    lib/libprocessgroup.so \
    lib64/libcgrouprc.so \
    lib/libcgrouprc.so \
    lib64/libdl_android.so \
    lib/libdl_android.so \
    lib64/libbinder.so \
    lib/libbinder.so \
    lib64/libbinderthreadstate.so \
    lib/libbinderthreadstate.so \
    lib64/libbinder_ndk.so \
    lib/libbinder_ndk.so \
    lib64/libandroid_runtime_lazy.so \
    lib/libandroid_runtime_lazy.so

MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali10/mali10.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali10.rc

PRODUCT_PACKAGES += \
    libmali_unwind_shim

PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
