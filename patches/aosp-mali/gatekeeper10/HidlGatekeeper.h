/*
 * Android 10 HIDL wrapper around the A10 software gatekeeper implementation.
 *
 * A10's system/core/gatekeeperd/SoftGateKeeperDevice exposes the legacy
 * raw-pointer API; the HIDL 1.0 IGatekeeper interface uses callbacks carrying
 * a GatekeeperResponse.
 */
#ifndef REDROID_HIDL_GATEKEEPER_H_
#define REDROID_HIDL_GATEKEEPER_H_

#include <android/hardware/gatekeeper/1.0/IGatekeeper.h>

#include "SoftGateKeeperDevice.h"

namespace android {

class HidlGatekeeper : public hardware::gatekeeper::V1_0::IGatekeeper {
  public:
    HidlGatekeeper() = default;

    hardware::Return<void> enroll(
            uint32_t uid,
            const hardware::hidl_vec<uint8_t>& currentPasswordHandle,
            const hardware::hidl_vec<uint8_t>& currentPassword,
            const hardware::hidl_vec<uint8_t>& desiredPassword,
            enroll_cb _hidl_cb) override;

    hardware::Return<void> verify(
            uint32_t uid, uint64_t challenge,
            const hardware::hidl_vec<uint8_t>& enrolledPasswordHandle,
            const hardware::hidl_vec<uint8_t>& providedPassword,
            verify_cb _hidl_cb) override;

    hardware::Return<void> deleteUser(uint32_t uid, deleteUser_cb _hidl_cb) override;

    hardware::Return<void> deleteAllUsers(deleteAllUsers_cb _hidl_cb) override;

  private:
    SoftGateKeeperDevice impl_;
};

}  // namespace android

#endif  // REDROID_HIDL_GATEKEEPER_H_
