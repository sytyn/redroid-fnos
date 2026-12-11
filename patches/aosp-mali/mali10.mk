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
    lib64/egl/libEGL_angle.so \
    lib/egl/libEGL_angle.so \
    lib64/egl/libGLESv1_CM_angle.so \
    lib/egl/libGLESv1_CM_angle.so \
    lib64/egl/libGLESv2_angle.so \
    lib/egl/libGLESv2_angle.so \
    lib/egl/libGLES_mali.so \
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
    lib/android.hardware.graphics.mapper@4.0.so
MALI_RUNTIME := \
    lib64/libc++_a11.so \
    lib/libc++_a11.so \
    lib64/libbase_a11.so \
    lib/libbase_a11.so \
    lib64/libhidlbase_a11.so \
    lib/libhidlbase_a11.so \
    lib64/libutils_a11.so \
    lib/libutils_a11.so \
    lib64/libcutils_a11.so \
    lib/libcutils_a11.so \
    lib64/libvndksupport_a11.so \
    lib/libvndksupport_a11.so \
    lib64/libprocessgroup_a11.so \
    lib/libprocessgroup_a11.so \
    lib64/libcgrouprc_a11.so \
    lib/libcgrouprc_a11.so \
    lib64/libdl_android_a11.so \
    lib/libdl_android_a11.so \
    lib64/libbinder_a11.so \
    lib/libbinder_a11.so \
    lib64/libbinderthreadstate_a11.so \
    lib/libbinderthreadstate_a11.so \
    lib64/libbinder_ndk_a11.so \
    lib/libbinder_ndk_a11.so \
    lib64/libandroid_runtime_lazy_a11.so \
    lib/libandroid_runtime_lazy_a11.so \
    lib64/liblog_a11.so \
    lib/liblog_a11.so

MALI_DEPS := \
    arm.graphics-V3-ndk_platform.so

PRODUCT_COPY_FILES += \
    $(foreach f,$(MALI_FILES),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_RUNTIME),vendor/redroid/mali10/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f)) \
    $(foreach f,$(MALI_DEPS),vendor/redroid/mali10/lib/$(f):$(TARGET_COPY_OUT_VENDOR)/lib/$(f)) \
    vendor/redroid/mali10/mali10.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali10.rc

PRODUCT_PACKAGES += \
    libmali_unwind_shim \
    libmali_unwind_shim_unversioned \
    android.hardware.graphics.mapper@4.0-impl \
    android.hardware.graphics.mapper@4.0-impl-bifrost

PRODUCT_PROPERTY_OVERRIDES += \
    debug.hwui.use_partial_updates=0 \
    debug.hwui.use_buffer_age=0
