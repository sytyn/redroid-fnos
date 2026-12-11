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

#ifndef GRALLOC_PRIV_H_
#define GRALLOC_PRIV_H_

#include <stdint.h>
#include <limits.h>
#include <sys/cdefs.h>
#include <hardware/gralloc.h>
#include <pthread.h>
#include <errno.h>
#include <unistd.h>
#include <sys/mman.h>

#include <cutils/native_handle.h>

#include <linux/fb.h>

#include <array>
#include <atomic>

/*****************************************************************************/

struct private_module_t;
struct private_handle_t;

struct private_module_t {
    gralloc_module_t base;

    private_handle_t* framebuffer;
    uint32_t flags;
    uint32_t numBuffers;
    uint32_t bufferMask;
    pthread_mutex_t lock;
    buffer_handle_t currentBuffer;
    int pmem_master;
    void* pmem_master_base;

    struct fb_var_screeninfo info;
    struct fb_fix_screeninfo finfo;
    float xdpi;
    float ydpi;
    float fps;
};

/*****************************************************************************/

#ifdef __cplusplus
struct private_handle_t : public native_handle {
    enum {
        PRIV_FLAGS_FRAMEBUFFER = 0x00000001,
        PRIV_FLAGS_USES_ION_DMA_HEAP = 1 << 3,
        PRIV_FLAGS_USES_DBH = 1 << 6
    };

    // This layout intentionally matches Arm/Rockchip's bifrost
    // private_handle_t.  The g13p0 Mali userspace casts the native_handle
    // directly to its own private_handle_t.
    int share_fd{-1};
    int share_attr_fd{-1};

    int magic;
    int flags;

    int width{};
    int height{};
    int req_format{};
    uint64_t producer_usage{};
    uint64_t consumer_usage{};

    int stride{};

    uint64_t alloc_format{};

    struct plane_info_t {
        uint32_t offset{};
        uint32_t byte_stride{};
        uint32_t alloc_width{};
        uint32_t alloc_height{};
    };
    std::array<plane_info_t, 3> plane_info{};

    int size{};
    int layer_count{};

    union {
        void* base;
        uint64_t base_padding;
    };

    uint64_t backing_store_id{};
    int backing_store_size{};
    std::atomic<int> lock_count{};
    int cpu_write{};
    int allocating_pid{};
    int remote_pid{-1};

    union {
        void* attr_base;
        uint64_t attr_base_padding;
    };

    int yuv_info{};
    uint64_t attr_size{};
    uint64_t reserved_region_size{};
    uint64_t imapper_version{};

    static inline int sNumInts() {
        return (((sizeof(private_handle_t) - sizeof(native_handle_t)) / sizeof(int)) - sNumFds);
    }
    static const int sNumFds = 2;
    static const int sMagic = 0x3141592;

    private_handle_t(int fd, int attr_fd, int in_size, int in_flags)
        : magic(sMagic),
          flags(in_flags),
          size(in_size),
          base(nullptr),
          allocating_pid(getpid()) {
        share_fd = fd;
        share_attr_fd = attr_fd;
        layer_count = 1;
        backing_store_size = in_size;
        attr_base = MAP_FAILED;
        version = sizeof(native_handle);
        numFds = sNumFds;
        numInts = sNumInts();
    }

    ~private_handle_t() {
        magic = 0;
    }

    static int validate(const native_handle* h) {
        const private_handle_t* hnd = (const private_handle_t*)h;
        if (!h || h->version != sizeof(native_handle) ||
                h->numFds != sNumFds || h->numInts != sNumInts() ||
                hnd->magic != sMagic) {
            ALOGE("invalid gralloc handle (at %p)", h);
            return -EINVAL;
        }
        return 0;
    }
};
#else
struct private_handle_t {
    struct native_handle nativeHandle;
    int share_fd;
    int share_attr_fd;
    int magic;
    int flags;
    int width;
    int height;
    int req_format;
    uint64_t producer_usage;
    uint64_t consumer_usage;
    int stride;
    uint64_t alloc_format;
    int size;
    int layer_count;
    uint64_t base;
    int allocating_pid;
};
#endif

#endif /* GRALLOC_PRIV_H_ */
