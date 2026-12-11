// Android 10 gnarly gralloc bridge to the Rockchip/Arm "bifrost" gralloc4
// stack used by the g13p0 Mali driver.
//
// Android 10's framework and system_server still speak gralloc0/gralloc3
// through allocator@2.0 / mapper@2.0-impl-2.1.  The g13p0 Mali userspace,
// however, requires gralloc4 metadata (the bifrost mapper@4.0 decodes it).
// This module keeps the A10 HAL entry points but backs them with the
// bifrost allocator/mapper HIDL passthrough implementations:
//
//   alloc              -> IMapper4::createDescriptor + IAllocator4::allocate
//   free               -> IMapper4::freeBuffer
//   register/unregister-> bifrost mali_gralloc_reference_retain/release
//   lock/unlock/ycbcr  -> bifrost mali_gralloc_lock/unlock/lock_ycbcr
//
// The buffers it returns therefore carry gralloc4 metadata, so
// eglCreateImageKHR in libGLES_mali no longer dereferences an invalid
// descriptor.

#define LOG_TAG "gralloc.bifrost"

#include <android/hardware/graphics/allocator/4.0/IAllocator.h>
#include <android/hardware/graphics/common/1.2/types.h>
#include <android/hardware/graphics/mapper/4.0/IMapper.h>
#include <hidl/ServiceManagement.h>

#include <dlfcn.h>
#include <errno.h>
#include <hardware/gralloc.h>
#include <hardware/hardware.h>
#include <log/log.h>
#include <string.h>
#include <system/graphics.h>

#include <mutex>

using android::hardware::hidl_handle;
using android::hardware::hidl_vec;
using android::hardware::Return;
using android::hardware::graphics::allocator::V4_0::IAllocator;
using android::hardware::graphics::common::V1_2::PixelFormat;
using android::hardware::graphics::mapper::V4_0::BufferDescriptor;
using android::hardware::graphics::mapper::V4_0::Error;
using android::hardware::graphics::mapper::V4_0::IMapper;

namespace {

constexpr const char* kBifrostMapperPath =
        "/vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so";
constexpr const char* kBifrostMapperPath32 =
        "/vendor/lib/hw/android.hardware.graphics.mapper@4.0-impl-bifrost.so";

struct BifrostMapper {
    void* dso = nullptr;
    int (*lock)(const native_handle_t*, unsigned long, int, int, int, int, void**) = nullptr;
    int (*unlock)(const native_handle_t*) = nullptr;
    int (*lock_ycbcr)(const native_handle_t*, unsigned long, int, int, int, int,
                      struct android_ycbcr*) = nullptr;
    int (*retain)(const native_handle_t*) = nullptr;
    int (*release)(const native_handle_t*) = nullptr;
};

std::mutex gLock;
android::sp<IMapper> gMapper;
android::sp<IAllocator> gAllocator;
BifrostMapper gBifrost;

void* openBifrostMapper() {
    const char* path = sizeof(void*) == 8 ? kBifrostMapperPath : kBifrostMapperPath32;
    void* dso = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (dso == nullptr) {
        ALOGE("cannot load %s: %s", path, dlerror());
    }
    return dso;
}

template <typename T>
void loadSymbol(void* dso, const char* mangled, const char* plain, T* out) {
    void* sym = dlsym(dso, mangled);
    if (sym == nullptr && plain != nullptr) {
        sym = dlsym(dso, plain);
    }
    if (sym == nullptr) {
        ALOGE("missing symbol %s / %s", mangled, plain ? plain : "-");
        return;
    }
    *out = reinterpret_cast<T>(sym);
}

void loadBifrost() {
    if (gBifrost.dso != nullptr) {
        return;
    }
    gBifrost.dso = openBifrostMapper();
    if (gBifrost.dso == nullptr) {
        return;
    }
    loadSymbol(gBifrost.dso, "_Z17mali_gralloc_lockPK13native_handlemiiiiPPv",
               "mali_gralloc_lock", &gBifrost.lock);
    loadSymbol(gBifrost.dso, "_Z19mali_gralloc_unlockPK13native_handle",
               "mali_gralloc_unlock", &gBifrost.unlock);
    loadSymbol(gBifrost.dso, "_Z23mali_gralloc_lock_ycbcrPK13native_handlemiiiiP13android_ycbcr",
               "mali_gralloc_lock_ycbcr", &gBifrost.lock_ycbcr);
    loadSymbol(gBifrost.dso, "_Z29mali_gralloc_reference_retainPK13native_handle",
               "mali_gralloc_reference_retain", &gBifrost.retain);
    loadSymbol(gBifrost.dso, "_Z30mali_gralloc_reference_releasePK13native_handle",
               "mali_gralloc_reference_release", &gBifrost.release);
}

bool ensureServices() {
    std::lock_guard<std::mutex> guard(gLock);
    if (gMapper == nullptr) {
        gMapper = IMapper::getService("default", true /* getStub */);
    }
    if (gAllocator == nullptr) {
        gAllocator = IAllocator::getService("default", true /* getStub */);
    }
    loadBifrost();
    if (gMapper == nullptr) {
        ALOGE("bifrost mapper@4.0 passthrough unavailable");
    }
    if (gAllocator == nullptr) {
        ALOGE("bifrost allocator@4.0 passthrough unavailable");
    }
    return gMapper != nullptr && gAllocator != nullptr;
}

int bifrostAlloc(alloc_device_t* /* dev */, int w, int h, int format, int usage,
                 buffer_handle_t* handle, int* stride) {
    if (handle == nullptr || stride == nullptr || w <= 0 || h <= 0) {
        return -EINVAL;
    }
    if (!ensureServices()) {
        return -ENODEV;
    }

    IMapper::BufferDescriptorInfo info;
    info.name = "redroid-bifrost";
    info.width = static_cast<uint32_t>(w);
    info.height = static_cast<uint32_t>(h);
    info.layerCount = 1;
    info.format = static_cast<PixelFormat>(format);
    // Drop Android 10's GRALLOC_USAGE_PRIVATE_{0..3} bits (28..31); the
    // gralloc4 BufferUsage space reserves them and the bifrost validator
    // rejects unknown bits.
    info.usage = static_cast<uint64_t>(static_cast<uint32_t>(usage)) & ~0xF0000000ULL;
    info.reservedSize = 0;

    Error descriptorError = Error::BAD_VALUE;
    BufferDescriptor descriptor;
    Return<void> descriptorRet = gMapper->createDescriptor(
            info, [&](Error error, const BufferDescriptor& outDescriptor) {
                descriptorError = error;
                descriptor = outDescriptor;
            });
    if (!descriptorRet.isOk() || descriptorError != Error::NONE) {
        ALOGE("createDescriptor(%dx%d fmt=0x%x usage=0x%x) failed: %d", w, h, format, usage,
              static_cast<int>(descriptorError));
        return -EINVAL;
    }

    Error allocError = Error::NO_RESOURCES;
    uint32_t outStride = 0;
    hidl_vec<hidl_handle> buffers;
    Return<void> allocRet = gAllocator->allocate(
            descriptor, 1,
            [&](Error error, uint32_t tmpStride, const hidl_vec<hidl_handle>& tmpBuffers) {
                allocError = error;
                outStride = tmpStride;
                buffers = tmpBuffers;
            });
    if (!allocRet.isOk() || allocError != Error::NONE || buffers.size() != 1) {
        ALOGE("allocate(%dx%d fmt=0x%x usage=0x%x) failed: %d buffers=%zu", w, h, format,
              usage, static_cast<int>(allocError), buffers.size());
        return -ENOMEM;
    }

    const native_handle_t* rawHandle = buffers[0].getNativeHandle();
    if (rawHandle == nullptr) {
        ALOGE("allocate returned a null handle");
        return -ENOMEM;
    }

    // Match what Gralloc4Allocator does: import the raw handle so the mapper
    // keeps its own reference-counted, process-local handle.
    Error importError = Error::NO_RESOURCES;
    native_handle_t* importedHandle = nullptr;
    Return<void> importRet = gMapper->importBuffer(
            buffers[0], [&](Error error, void* buffer) {
                importError = error;
                importedHandle = static_cast<native_handle_t*>(buffer);
            });
    if (!importRet.isOk() || importError != Error::NONE || importedHandle == nullptr) {
        ALOGE("importBuffer failed: %d", static_cast<int>(importError));
        return -ENOMEM;
    }

    *handle = importedHandle;
    *stride = static_cast<int>(outStride);
    return 0;
}

int bifrostFree(alloc_device_t* /* dev */, buffer_handle_t handle) {
    if (handle == nullptr) {
        return 0;
    }
    if (!ensureServices()) {
        return -ENODEV;
    }
    Return<Error> ret = gMapper->freeBuffer(const_cast<native_handle_t*>(handle));
    Error error = ret.isOk() ? static_cast<Error>(ret) : Error::NO_RESOURCES;
    if (error != Error::NONE) {
        ALOGE("freeBuffer(%p) failed: %d", handle, static_cast<int>(error));
        return -EINVAL;
    }
    return 0;
}

int bifrostRegister(gralloc_module_t const* /* module */, buffer_handle_t handle) {
    if (handle == nullptr) {
        return -EINVAL;
    }
    std::lock_guard<std::mutex> guard(gLock);
    loadBifrost();
    if (gBifrost.retain == nullptr) {
        return -ENODEV;
    }
    return gBifrost.retain(handle) == 0 ? 0 : -EINVAL;
}

int bifrostUnregister(gralloc_module_t const* /* module */, buffer_handle_t handle) {
    if (handle == nullptr) {
        return -EINVAL;
    }
    std::lock_guard<std::mutex> guard(gLock);
    loadBifrost();
    if (gBifrost.release == nullptr) {
        return -ENODEV;
    }
    return gBifrost.release(handle) == 0 ? 0 : -EINVAL;
}

int bifrostLock(gralloc_module_t const* /* module */, buffer_handle_t handle, int usage, int l,
                int t, int w, int h, void** vaddr) {
    if (handle == nullptr || vaddr == nullptr) {
        return -EINVAL;
    }
    std::lock_guard<std::mutex> guard(gLock);
    loadBifrost();
    if (gBifrost.lock == nullptr) {
        return -ENODEV;
    }
    return gBifrost.lock(handle, static_cast<unsigned long>(usage), l, t, w, h, vaddr) == 0
                   ? 0
                   : -EINVAL;
}

int bifrostUnlock(gralloc_module_t const* /* module */, buffer_handle_t handle) {
    if (handle == nullptr) {
        return -EINVAL;
    }
    std::lock_guard<std::mutex> guard(gLock);
    loadBifrost();
    if (gBifrost.unlock == nullptr) {
        return -ENODEV;
    }
    return gBifrost.unlock(handle) == 0 ? 0 : -EINVAL;
}

int bifrostLockYCbCr(gralloc_module_t const* /* module */, buffer_handle_t handle, int usage,
                     int l, int t, int w, int h, struct android_ycbcr* ycbcr) {
    if (handle == nullptr || ycbcr == nullptr) {
        return -EINVAL;
    }
    std::lock_guard<std::mutex> guard(gLock);
    loadBifrost();
    if (gBifrost.lock_ycbcr == nullptr) {
        return -ENODEV;
    }
    return gBifrost.lock_ycbcr(handle, static_cast<unsigned long>(usage), l, t, w, h, ycbcr) == 0
                   ? 0
                   : -EINVAL;
}

int bifrostDeviceClose(hw_device_t* device) {
    free(device);
    return 0;
}

int bifrostDeviceOpen(const hw_module_t* module, const char* name, hw_device_t** device) {
    if (name == nullptr || strcmp(name, GRALLOC_HARDWARE_GPU0) != 0) {
        return -EINVAL;
    }

    alloc_device_t* dev = static_cast<alloc_device_t*>(calloc(1, sizeof(*dev)));
    if (dev == nullptr) {
        return -ENOMEM;
    }

    dev->common.tag = HARDWARE_DEVICE_TAG;
    dev->common.version = 0;
    dev->common.module = const_cast<hw_module_t*>(module);
    dev->common.close = bifrostDeviceClose;
    dev->alloc = bifrostAlloc;
    dev->free = bifrostFree;

    *device = &dev->common;
    return 0;
}

hw_module_methods_t gMethods = {
        bifrostDeviceOpen,
};

}  // namespace

extern "C" gralloc_module_t HAL_MODULE_INFO_SYM = {
        /* common */
        {
                HARDWARE_MODULE_TAG,
                GRALLOC_MODULE_API_VERSION_0_2,
                HARDWARE_HAL_API_VERSION,
                GRALLOC_HARDWARE_MODULE_ID,
                "redroid bifrost gralloc",
                "redroid",
                &gMethods,
                nullptr,
                {0},
        },
        bifrostRegister,
        bifrostUnregister,
        bifrostLock,
        bifrostUnlock,
        nullptr,  // perform
        bifrostLockYCbCr,
        nullptr,  // lockAsync
        nullptr,  // unlockAsync
        nullptr,  // lockAsync_ycbcr
};
