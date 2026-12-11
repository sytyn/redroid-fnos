// Native Android 11 mapper@4.0 passthrough implementation for Android 10
// redroid gralloc handles.  The g13p0 Mali driver asks mapper4 for gralloc4
// metadata; A10's redroid gralloc now stores width/height/format/usage/stride
// in its private_handle_t, and this shim encodes that metadata in the
// StandardMetadataType byte stream.

#define LOG_TAG "mapper4.redroid"

#include <android/hardware/graphics/common/1.2/types.h>
#include <android/hardware/graphics/mapper/4.0/IMapper.h>
#include <hidl/Status.h>
#include <log/log.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include <map>
#include <mutex>
#include <string>
#include <vector>

#include "gralloc_priv.h"

using android::hardware::hidl_handle;
using android::hardware::hidl_vec;
using android::hardware::Return;
using android::hardware::graphics::mapper::V4_0::Error;
using android::hardware::graphics::mapper::V4_0::IMapper;

namespace {

constexpr const char* kStdMetadataName =
        "android.hardware.graphics.common.StandardMetadataType";
constexpr const char* kComponentName =
        "android.hardware.graphics.common.PlaneLayoutComponentType";
constexpr const char* kArmMetadataName = "arm.graphics.ArmMetadataType";

enum StdType : int64_t {
    BUFFER_ID = 1,
    NAME = 2,
    WIDTH = 3,
    HEIGHT = 4,
    LAYER_COUNT = 5,
    PIXEL_FORMAT_REQUESTED = 6,
    PIXEL_FORMAT_FOURCC = 7,
    PIXEL_FORMAT_MODIFIER = 8,
    USAGE = 9,
    ALLOCATION_SIZE = 10,
    PROTECTED_CONTENT = 11,
    PLANE_LAYOUTS = 15,
    CROP = 16,
    DATASPACE = 17,
};

void put64(std::vector<uint8_t>& out, uint64_t value) {
    for (int i = 0; i < 8; i++) {
        out.push_back(static_cast<uint8_t>((value >> (8 * i)) & 0xff));
    }
}

void put32(std::vector<uint8_t>& out, uint32_t value) {
    for (int i = 0; i < 4; i++) {
        out.push_back(static_cast<uint8_t>((value >> (8 * i)) & 0xff));
    }
}

void putMetaType(std::vector<uint8_t>& out, const char* name, int64_t value) {
    put64(out, strlen(name));
    out.insert(out.end(), name, name + strlen(name));
    put64(out, static_cast<uint64_t>(value));
}

bool handleValid(const void* buffer) {
    const private_handle_t* hnd = static_cast<const private_handle_t*>(buffer);
    return hnd != nullptr && private_handle_t::validate(hnd) == 0;
}

constexpr uint32_t fourcc(char a, char b, char c, char d) {
    return static_cast<uint32_t>(a) | (static_cast<uint32_t>(b) << 8) |
           (static_cast<uint32_t>(c) << 16) | (static_cast<uint32_t>(d) << 24);
}

uint32_t drmFourcc(int format) {
    switch (format) {
        case HAL_PIXEL_FORMAT_RGBA_8888:
            return fourcc('A', 'B', '2', '4');  // DRM_FORMAT_ABGR8888
        case HAL_PIXEL_FORMAT_RGBX_8888:
            return fourcc('X', 'B', '2', '4');  // DRM_FORMAT_XBGR8888
        case HAL_PIXEL_FORMAT_BGRA_8888:
            return fourcc('A', 'R', '2', '4');  // DRM_FORMAT_ARGB8888
        case HAL_PIXEL_FORMAT_RGB_565:
            return fourcc('R', 'G', '1', '6');  // DRM_FORMAT_RGB565
        case HAL_PIXEL_FORMAT_RGB_888:
            return fourcc('B', 'G', 'R', '8');  // DRM_FORMAT_BGR888
        case HAL_PIXEL_FORMAT_RGBA_FP16:
            return fourcc('A', 'B', '4', 'H');  // DRM_FORMAT_ABGR16161616F
        default:
            return fourcc('A', 'B', '2', '4');
    }
}

uint32_t bytesPerPixel(int format) {
    switch (format) {
        case HAL_PIXEL_FORMAT_RGBA_FP16:
            return 8;
        case HAL_PIXEL_FORMAT_RGBA_8888:
        case HAL_PIXEL_FORMAT_RGBX_8888:
        case HAL_PIXEL_FORMAT_BGRA_8888:
        case HAL_PIXEL_FORMAT_IMPLEMENTATION_DEFINED:
            return 4;
        case HAL_PIXEL_FORMAT_RGB_888:
            return 3;
        default:
            return 2;
    }
}

void encodeMetadataFromFields(int width, int height, int format, int usage, int stride,
                              int size, int64_t type, std::vector<uint8_t>& out) {
    switch (type) {
        case BUFFER_ID:
            putMetaType(out, kStdMetadataName, type);
            put64(out, 0);
            break;
        case NAME:
            putMetaType(out, kStdMetadataName, type);
            put64(out, 0);
            break;
        case WIDTH:
            putMetaType(out, kStdMetadataName, type);
            put64(out, static_cast<uint64_t>(width));
            break;
        case HEIGHT:
            putMetaType(out, kStdMetadataName, type);
            put64(out, static_cast<uint64_t>(height));
            break;
        case LAYER_COUNT:
            putMetaType(out, kStdMetadataName, type);
            put64(out, 1);
            break;
        case PIXEL_FORMAT_REQUESTED:
            putMetaType(out, kStdMetadataName, type);
            put32(out, static_cast<uint32_t>(format));
            break;
        case PIXEL_FORMAT_FOURCC:
            putMetaType(out, kStdMetadataName, type);
            put32(out, drmFourcc(format));
            break;
        case PIXEL_FORMAT_MODIFIER:
            putMetaType(out, kStdMetadataName, type);
            put64(out, 0);
            break;
        case USAGE:
            putMetaType(out, kStdMetadataName, type);
            put64(out, static_cast<uint64_t>(static_cast<uint32_t>(usage)));
            break;
        case ALLOCATION_SIZE:
            putMetaType(out, kStdMetadataName, type);
            put64(out, static_cast<uint64_t>(size));
            break;
        case PROTECTED_CONTENT:
            putMetaType(out, kStdMetadataName, type);
            put64(out, (usage & GRALLOC_USAGE_PROTECTED) ? 1 : 0);
            break;
        case PLANE_LAYOUTS: {
            putMetaType(out, kStdMetadataName, type);
            put64(out, 1);  // number of planes
            const int bits = static_cast<int>(bytesPerPixel(format)) * 8;
            if (bits == 32) {
                put64(out, 4);  // components: B, G, R, A
                putMetaType(out, kComponentName, 4 /* B */);
                put64(out, 0);
                put64(out, 8);
                putMetaType(out, kComponentName, 2 /* G */);
                put64(out, 8);
                put64(out, 8);
                putMetaType(out, kComponentName, 1 /* R */);
                put64(out, 16);
                put64(out, 8);
                putMetaType(out, kComponentName, 8 /* A */);
                put64(out, 24);
                put64(out, 8);
            } else {
                put64(out, 1);  // one packed component
                putMetaType(out, kComponentName, 1 /* R */);
                put64(out, 0);
                put64(out, static_cast<uint64_t>(bits));
            }
            put64(out, 0);   // plane offsetInBytes
            put64(out, static_cast<uint64_t>(bits));  // sampleIncrementInBits
            put64(out, static_cast<uint64_t>(stride) * bytesPerPixel(format));
            put64(out, static_cast<uint64_t>(width));
            put64(out, static_cast<uint64_t>(height));
            put64(out, static_cast<uint64_t>(size));
            put64(out, 1);  // horizontalSubsampling
            put64(out, 1);  // verticalSubsampling
            break;
        }
        case CROP:
            putMetaType(out, kStdMetadataName, type);
            put64(out, 1);  // number of rects
            put64(out, 0);  // left
            put64(out, 0);  // top
            put64(out, static_cast<uint64_t>(width));   // right
            put64(out, static_cast<uint64_t>(height));  // bottom
            break;
        case DATASPACE:
            putMetaType(out, kStdMetadataName, type);
            put32(out, 0);  // DATASPACE_UNKNOWN
            break;
        default:
            break;
    }
}

std::mutex gLock;
std::map<void*, std::pair<void*, size_t>> gMappings;

class RedroidMapper : public IMapper {
  public:
    Return<void> createDescriptor(const BufferDescriptorInfo& description,
                                  createDescriptor_cb _hidl_cb) override {
        hidl_vec<uint8_t> descriptor;
        descriptor.resize(8 + 8 + 8 + 4 + 8 + 8);
        size_t off = 0;
        auto put = [&](uint64_t v, int bytes) {
            for (int i = 0; i < bytes; i++) {
                descriptor[off++] = static_cast<uint8_t>((v >> (8 * i)) & 0xff);
            }
        };
        put(description.width, 8);
        put(description.height, 8);
        put(description.layerCount, 8);
        put(static_cast<uint64_t>(description.format), 4);
        put(static_cast<uint64_t>(description.usage), 8);
        put(description.reservedSize, 8);
        _hidl_cb(Error::NONE, descriptor);
        return {};
    }

    Return<void> importBuffer(const hidl_handle& rawHandle, importBuffer_cb _hidl_cb) override {
        native_handle_t* clone = native_handle_clone(rawHandle.getNativeHandle());
        if (clone == nullptr) {
            _hidl_cb(Error::NO_RESOURCES, nullptr);
        } else {
            private_handle_t* hnd = reinterpret_cast<private_handle_t*>(clone);
            if (hnd->share_attr_fd >= 0 && hnd->attr_size > 0) {
                void* attr = mmap(nullptr, hnd->attr_size, PROT_READ | PROT_WRITE,
                                  MAP_SHARED, hnd->share_attr_fd, 0);
                if (attr != MAP_FAILED) {
                    hnd->attr_base = attr;
                }
            }
            if (hnd->share_fd >= 0 && hnd->size > 0) {
                void* base = mmap(nullptr, hnd->size, PROT_READ | PROT_WRITE,
                                  MAP_SHARED, hnd->share_fd, 0);
                if (base != MAP_FAILED) {
                    hnd->base = base;
                }
            }
            _hidl_cb(Error::NONE, clone);
        }
        return {};
    }

    Return<Error> freeBuffer(void* buffer) override {
        if (!handleValid(buffer)) {
            return Error::BAD_BUFFER;
        }
        private_handle_t* hnd = reinterpret_cast<private_handle_t*>(buffer);
        if (hnd->attr_base != MAP_FAILED && hnd->attr_size > 0) {
            munmap(hnd->attr_base, hnd->attr_size);
            hnd->attr_base = MAP_FAILED;
        }
        if (hnd->base != nullptr && hnd->base != MAP_FAILED && hnd->size > 0) {
            munmap(hnd->base, hnd->size);
            hnd->base = nullptr;
        }
        native_handle_t* h = reinterpret_cast<native_handle_t*>(buffer);
        native_handle_close(h);
        native_handle_delete(h);
        return Error::NONE;
    }

    Return<Error> validateBufferSize(void* buffer, const BufferDescriptorInfo& description,
                                     uint32_t stride) override {
        (void)description;
        (void)stride;
        return handleValid(buffer) ? Error::NONE : Error::BAD_BUFFER;
    }

    Return<void> getTransportSize(void* buffer, getTransportSize_cb _hidl_cb) override {
        if (!handleValid(buffer)) {
            _hidl_cb(Error::BAD_BUFFER, 0, 0);
            return {};
        }
        const native_handle_t* h = static_cast<const native_handle_t*>(buffer);
        _hidl_cb(Error::NONE, static_cast<uint32_t>(h->numFds),
                 static_cast<uint32_t>(h->numInts));
        return {};
    }

    Return<void> lock(void* buffer, uint64_t cpuUsage, const Rect& accessRegion,
                      const hidl_handle& acquireFence, lock_cb _hidl_cb) override {
        (void)cpuUsage;
        (void)accessRegion;
        (void)acquireFence;
        if (!handleValid(buffer)) {
            _hidl_cb(Error::BAD_BUFFER, nullptr);
            return {};
        }
        const private_handle_t* hnd = static_cast<const private_handle_t*>(buffer);
        std::lock_guard<std::mutex> guard(gLock);
        auto it = gMappings.find(buffer);
        if (it != gMappings.end()) {
            _hidl_cb(Error::NONE, it->second.first);
            return {};
        }
        void* addr = mmap(nullptr, hnd->size, PROT_READ | PROT_WRITE, MAP_SHARED, hnd->share_fd, 0);
        if (addr == MAP_FAILED) {
            _hidl_cb(Error::BAD_BUFFER, nullptr);
            return {};
        }
        gMappings[buffer] = {addr, hnd->size};
        _hidl_cb(Error::NONE, addr);
        return {};
    }

    Return<void> unlock(void* buffer, unlock_cb _hidl_cb) override {
        std::lock_guard<std::mutex> guard(gLock);
        auto it = gMappings.find(buffer);
        if (it != gMappings.end()) {
            munmap(it->second.first, it->second.second);
            gMappings.erase(it);
        }
        _hidl_cb(Error::NONE, hidl_handle());
        return {};
    }

    Return<void> flushLockedBuffer(void* buffer, flushLockedBuffer_cb _hidl_cb) override {
        (void)buffer;
        _hidl_cb(Error::NONE, hidl_handle());
        return {};
    }

    Return<Error> rereadLockedBuffer(void* buffer) override {
        return handleValid(buffer) ? Error::NONE : Error::BAD_BUFFER;
    }

    Return<void> isSupported(const BufferDescriptorInfo& description,
                             isSupported_cb _hidl_cb) override {
        bool supported = description.width > 0 && description.height > 0 &&
                         description.layerCount == 1 && description.format != static_cast<android::hardware::graphics::common::V1_2::PixelFormat>(0);
        _hidl_cb(Error::NONE, supported);
        return {};
    }

    Return<void> get(void* buffer, const MetadataType& metadataType,
                     get_cb _hidl_cb) override {
        if (!handleValid(buffer)) {
            _hidl_cb(Error::BAD_BUFFER, {});
            return {};
        }
        const private_handle_t* hnd = static_cast<const private_handle_t*>(buffer);
        if (std::string(metadataType.name.c_str()) == kArmMetadataName &&
            metadataType.value == 1 /* PLANE_FDS */) {
            std::vector<uint8_t> fds;
            put64(fds, 1);
            put64(fds, static_cast<uint64_t>(static_cast<uint32_t>(hnd->share_fd)));
            _hidl_cb(Error::NONE, hidl_vec<uint8_t>(fds));
            return {};
        }
        if (std::string(metadataType.name.c_str()) != kStdMetadataName) {
            _hidl_cb(Error::UNSUPPORTED, {});
            return {};
        }
        std::vector<uint8_t> out;
        encodeMetadataFromFields(hnd->width, hnd->height, hnd->req_format,
                                 static_cast<int>(hnd->producer_usage | hnd->consumer_usage),
                                 hnd->stride, hnd->size, metadataType.value, out);
        if (out.empty()) {
            _hidl_cb(Error::UNSUPPORTED, {});
        } else {
            _hidl_cb(Error::NONE, hidl_vec<uint8_t>(out));
        }
        return {};
    }

    Return<Error> set(void* buffer, const MetadataType& metadataType,
                      const hidl_vec<uint8_t>& metadata) override {
        (void)buffer;
        (void)metadataType;
        (void)metadata;
        return Error::UNSUPPORTED;
    }

    Return<void> getFromBufferDescriptorInfo(const BufferDescriptorInfo& description,
                                             const MetadataType& metadataType,
                                             getFromBufferDescriptorInfo_cb _hidl_cb) override {
        if (std::string(metadataType.name.c_str()) != kStdMetadataName) {
            _hidl_cb(Error::UNSUPPORTED, {});
            return {};
        }
        std::vector<uint8_t> out;
        encodeMetadataFromFields(static_cast<int>(description.width),
                                 static_cast<int>(description.height),
                                 static_cast<int>(description.format),
                                 static_cast<int>(description.usage), 0, 0,
                                 metadataType.value, out);
        if (out.empty()) {
            _hidl_cb(Error::UNSUPPORTED, {});
        } else {
            _hidl_cb(Error::NONE, hidl_vec<uint8_t>(out));
        }
        return {};
    }

    Return<void> listSupportedMetadataTypes(listSupportedMetadataTypes_cb _hidl_cb) override {
        std::vector<MetadataTypeDescription> descriptions;
        for (int64_t type : {BUFFER_ID, NAME, WIDTH, HEIGHT, LAYER_COUNT, PIXEL_FORMAT_REQUESTED,
                             PIXEL_FORMAT_FOURCC, PIXEL_FORMAT_MODIFIER, USAGE, ALLOCATION_SIZE,
                             PROTECTED_CONTENT, PLANE_LAYOUTS, CROP, DATASPACE}) {
            MetadataTypeDescription d;
            d.metadataType.name = kStdMetadataName;
            d.metadataType.value = type;
            d.description = "";
            d.isGettable = true;
            d.isSettable = false;
            descriptions.push_back(d);
        }
        _hidl_cb(Error::NONE, descriptions);
        return {};
    }

    Return<void> dumpBuffer(void* buffer, dumpBuffer_cb _hidl_cb) override {
        (void)buffer;
        _hidl_cb(Error::NONE, BufferDump());
        return {};
    }

    Return<void> dumpBuffers(dumpBuffers_cb _hidl_cb) override {
        _hidl_cb(Error::NONE, {});
        return {};
    }

    Return<void> getReservedRegion(void* buffer, getReservedRegion_cb _hidl_cb) override {
        (void)buffer;
        _hidl_cb(Error::NONE, nullptr, 0);
        return {};
    }
};

}  // namespace

extern "C" IMapper* HIDL_FETCH_IMapper(const char* /* name */) {
    return new RedroidMapper();
}
