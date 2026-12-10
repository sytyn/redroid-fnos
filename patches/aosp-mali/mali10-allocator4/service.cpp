#include <android/hardware/graphics/allocator/4.0/IAllocator.h>
#include <hidl/LegacySupport.h>

using android::hardware::defaultPassthroughServiceImplementation;
using android::hardware::graphics::allocator::V4_0::IAllocator;

int main() {
    // Loads android.hardware.graphics.allocator@4.0-impl-bifrost.so via the
    // passthrough loader and registers IAllocator/default.
    return defaultPassthroughServiceImplementation<IAllocator>();
}
