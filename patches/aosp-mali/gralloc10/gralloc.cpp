/*
 * Copyright (C) 2008 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include <cutils/ashmem.h>
#include <cutils/atomic.h>
#include <log/log.h>

#include <hardware/gralloc.h>
#include <hardware/hardware.h>

#include "gralloc_priv.h"
#include "gr.h"

/* Linux dma-heap UAPI.  A10's bionic headers predate dma-heap.h. */
#ifndef DMA_HEAP_IOCTL_ALLOC
struct dma_heap_allocation_data {
    uint64_t len;
    uint32_t fd;
    uint32_t fd_flags;
    uint64_t heap_flags;
};
#define DMA_HEAP_IOCTL_ALLOC _IOWR('H', 0x0, struct dma_heap_allocation_data)
#endif

static int alloc_dma_buf(size_t size) {
    int heap = open("/dev/dma_heap/system", O_RDWR | O_CLOEXEC);
    if (heap < 0) {
        heap = open("/dev/dma_heap/system-uncached", O_RDWR | O_CLOEXEC);
    }
    if (heap < 0) {
        return -1;
    }
    struct dma_heap_allocation_data data = {};
    data.len = size;
    data.fd_flags = O_RDWR | O_CLOEXEC;
    int fd = -1;
    if (ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &data) == 0) {
        fd = static_cast<int>(data.fd);
    }
    close(heap);
    return fd;
}

/*****************************************************************************/

struct gralloc_context_t {
    alloc_device_t  device;
    /* our private data here */
};

static int gralloc_alloc_buffer(alloc_device_t* dev,
        size_t size, int usage, buffer_handle_t* pHandle);

/*****************************************************************************/

int fb_device_open(const hw_module_t* module, const char* name,
        hw_device_t** device);

static int gralloc_device_open(const hw_module_t* module, const char* name,
        hw_device_t** device);

extern int gralloc_lock(gralloc_module_t const* module,
        buffer_handle_t handle, int usage,
        int l, int t, int w, int h,
        void** vaddr);

extern int gralloc_unlock(gralloc_module_t const* module, 
        buffer_handle_t handle);

extern int gralloc_register_buffer(gralloc_module_t const* module,
        buffer_handle_t handle);

extern int gralloc_unregister_buffer(gralloc_module_t const* module,
        buffer_handle_t handle);

/*****************************************************************************/

static struct hw_module_methods_t gralloc_module_methods = {
        .open = gralloc_device_open
};

struct private_module_t HAL_MODULE_INFO_SYM = {
    .base = {
        .common = {
            .tag = HARDWARE_MODULE_TAG,
            .version_major = 1,
            .version_minor = 0,
            .id = GRALLOC_HARDWARE_MODULE_ID,
            .name = "Graphics Memory Allocator Module",
            .author = "The Android Open Source Project",
            .methods = &gralloc_module_methods
        },
        .registerBuffer = gralloc_register_buffer,
        .unregisterBuffer = gralloc_unregister_buffer,
        .lock = gralloc_lock,
        .unlock = gralloc_unlock,
    },
    .framebuffer = 0,
    .flags = 0,
    .numBuffers = 0,
    .bufferMask = 0,
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .currentBuffer = 0,
};

/*****************************************************************************/

static int gralloc_alloc_buffer(alloc_device_t* dev,
        size_t size, int /*usage*/, buffer_handle_t* pHandle)
{
    int err = 0;
    int fd = -1;

    size = roundUpToPageSize(size);

    fd = alloc_dma_buf(size);
    if (fd < 0) {
        // Fall back to ashmem if the container has no dma-heap node.
        fd = ashmem_create_region("gralloc-buffer", size);
    }
    if (fd < 0) {
        ALOGE("couldn't allocate gralloc buffer (%s)", strerror(-errno));
        err = -errno;
    }

    if (err == 0) {
        int attr_fd = ashmem_create_region("gralloc-meta", 4096);
        if (attr_fd >= 0) {
            void* attr = mmap(nullptr, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, attr_fd, 0);
            if (attr != MAP_FAILED) {
                memset(attr, 0, 4096);
                const char* name = "redroid";
                uint32_t name_len = static_cast<uint32_t>(strlen(name));
                memcpy(static_cast<char*>(attr) + 2160, &name_len, sizeof(name_len));
                memcpy(static_cast<char*>(attr) + 2164, name, name_len);
                munmap(attr, 4096);
            }
        }
        private_handle_t* hnd = new private_handle_t(
                fd, attr_fd, size, private_handle_t::PRIV_FLAGS_USES_DBH);
        hnd->attr_size = 4096;
        hnd->imapper_version = 400;
        gralloc_module_t* module = reinterpret_cast<gralloc_module_t*>(
                dev->common.module);
        err = mapBuffer(module, hnd);
        if (err == 0) {
            *pHandle = hnd;
        }
    }
    
    ALOGE_IF(err, "gralloc failed err=%s", strerror(-err));
    
    return err;
}

/*****************************************************************************/

inline size_t align(size_t value, size_t alignment)
{
    return ((value + alignment - 1) / alignment) * alignment;
}

static int gralloc_alloc(alloc_device_t* dev,
        int width, int height, int format, int usage,
        buffer_handle_t* pHandle, int* pStride)
{
    if (!pHandle || !pStride)
        return -EINVAL;

    int bytesPerPixel = 0;
    switch (format) {
        case HAL_PIXEL_FORMAT_RGBA_FP16:
            bytesPerPixel = 8;
            break;
        case HAL_PIXEL_FORMAT_RGBA_8888:
        case HAL_PIXEL_FORMAT_RGBX_8888:
        case HAL_PIXEL_FORMAT_BGRA_8888:
        case HAL_PIXEL_FORMAT_IMPLEMENTATION_DEFINED:
            bytesPerPixel = 4;
            break;
        case HAL_PIXEL_FORMAT_YCbCr_420_888:
        case HAL_PIXEL_FORMAT_YCrCb_420_SP:
            bytesPerPixel = 2;
            break;
        case HAL_PIXEL_FORMAT_RGB_888:
            bytesPerPixel = 3;
            break;
        case HAL_PIXEL_FORMAT_RGB_565:
        case HAL_PIXEL_FORMAT_RAW16:
        case HAL_PIXEL_FORMAT_YV12:
            bytesPerPixel = 2;
            break;
        default:
            return -EINVAL;
    }

    // Mali GPU + ANGLE's Vulkan backend require a 64-byte aligned row stride.
    // Aligning width to only 2 pixels leaves 1080xRGBA8888 at 4320 bytes
    // (4320 % 64 == 32); rendering/composition then fails silently and every
    // buffer stays zero (black screen).  Pick the smallest pixel alignment
    // whose byte stride is a multiple of 64.
    const size_t strideAlignBytes = 64;
    size_t alignPixels = strideAlignBytes / bytesPerPixel;
    if (strideAlignBytes % bytesPerPixel != 0) {
        alignPixels = strideAlignBytes;
    }
    const size_t tileWidth = alignPixels;
    const size_t tileHeight = 2;

    size_t stride = align(width, tileWidth);
    size_t size = align(height, tileHeight) * stride * bytesPerPixel + 4;

    int err = gralloc_alloc_buffer(dev, size, usage, pHandle);
    if (err < 0) {
        return err;
    }

    private_handle_t* hnd = reinterpret_cast<private_handle_t*>(
            const_cast<native_handle_t*>(*pHandle));
    hnd->width = width;
    hnd->height = height;
    hnd->req_format = format;
    hnd->producer_usage = static_cast<uint32_t>(usage);
    hnd->consumer_usage = static_cast<uint32_t>(usage);
    hnd->stride = static_cast<int>(stride);
    hnd->layer_count = 1;
    hnd->alloc_format = (format == HAL_PIXEL_FORMAT_IMPLEMENTATION_DEFINED)
            ? HAL_PIXEL_FORMAT_RGBA_8888 : format;
    hnd->backing_store_size = hnd->size;
    hnd->plane_info[0].offset = 0;
    hnd->plane_info[0].byte_stride = stride * bytesPerPixel;
    hnd->plane_info[0].alloc_width = width;
    hnd->plane_info[0].alloc_height = height;

    *pStride = stride;
    return 0;
}

static int gralloc_free(alloc_device_t* dev,
        buffer_handle_t handle)
{
    if (private_handle_t::validate(handle) < 0)
        return -EINVAL;

    private_handle_t const* hnd = reinterpret_cast<private_handle_t const*>(handle);
    if (hnd->flags & private_handle_t::PRIV_FLAGS_FRAMEBUFFER) {
        // free this buffer
        private_module_t* m = reinterpret_cast<private_module_t*>(
                dev->common.module);
        const size_t bufferSize = m->finfo.line_length * m->info.yres;
        int index = (reinterpret_cast<uintptr_t>(hnd->base) -
                reinterpret_cast<uintptr_t>(m->framebuffer->base)) / bufferSize;
        m->bufferMask &= ~(1<<index); 
    } else { 
        gralloc_module_t* module = reinterpret_cast<gralloc_module_t*>(
                dev->common.module);
        terminateBuffer(module, const_cast<private_handle_t*>(hnd));
    }

    close(hnd->share_fd);
    if (hnd->share_attr_fd >= 0) close(hnd->share_attr_fd);
    delete hnd;
    return 0;
}

/*****************************************************************************/

static int gralloc_close(struct hw_device_t *dev)
{
    gralloc_context_t* ctx = reinterpret_cast<gralloc_context_t*>(dev);
    if (ctx) {
        /* TODO: keep a list of all buffer_handle_t created, and free them
         * all here.
         */
        free(ctx);
    }
    return 0;
}

int gralloc_device_open(const hw_module_t* module, const char* name,
        hw_device_t** device)
{
    int status = -EINVAL;
    if (!strcmp(name, GRALLOC_HARDWARE_GPU0)) {
        gralloc_context_t *dev;
        dev = (gralloc_context_t*)malloc(sizeof(*dev));

        /* initialize our state here */
        memset(dev, 0, sizeof(*dev));

        /* initialize the procs */
        dev->device.common.tag = HARDWARE_DEVICE_TAG;
        dev->device.common.version = 0;
        dev->device.common.module = const_cast<hw_module_t*>(module);
        dev->device.common.close = gralloc_close;

        dev->device.alloc   = gralloc_alloc;
        dev->device.free    = gralloc_free;

        *device = &dev->device.common;
        status = 0;
    } else {
        status = fb_device_open(module, name, device);
    }
    return status;
}
