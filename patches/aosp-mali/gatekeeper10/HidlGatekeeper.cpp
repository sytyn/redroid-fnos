/*
 * Android 10 HIDL wrapper around the A10 software gatekeeper implementation.
 */
#define LOG_TAG "android.hardware.gatekeeper@1.0-service.software"

#include "HidlGatekeeper.h"

#include <log/log.h>

namespace android {

using hardware::gatekeeper::V1_0::GatekeeperResponse;
using hardware::gatekeeper::V1_0::GatekeeperStatusCode;

namespace {

GatekeeperResponse makeError(GatekeeperStatusCode code) {
    GatekeeperResponse response;
    response.code = code;
    response.timeout = 0;
    return response;
}

GatekeeperResponse makeRetry(uint32_t timeoutMs) {
    GatekeeperResponse response;
    response.code = GatekeeperStatusCode::ERROR_RETRY_TIMEOUT;
    response.timeout = timeoutMs;
    return response;
}

// A10's SoftGateKeeperDevice returns 0 on success, a positive retry timeout
// for ERROR_RETRY, and a negative errno otherwise.
GatekeeperResponse fromLegacyResult(int ret, const uint8_t* data, uint32_t dataLen,
                                    bool reenroll) {
    if (ret > 0) {
        return makeRetry(static_cast<uint32_t>(ret));
    }
    if (ret < 0) {
        return makeError(GatekeeperStatusCode::ERROR_GENERAL_FAILURE);
    }

    GatekeeperResponse response;
    response.code = reenroll ? GatekeeperStatusCode::STATUS_REENROLL
                             : GatekeeperStatusCode::STATUS_OK;
    response.timeout = 0;
    if (data != nullptr && dataLen != 0) {
        response.data = hardware::hidl_vec<uint8_t>(data, data + dataLen);
    }
    return response;
}

const uint8_t* vecData(const hardware::hidl_vec<uint8_t>& vec) {
    return vec.size() == 0 ? nullptr : vec.data();
}

}  // namespace

hardware::Return<void> HidlGatekeeper::enroll(
        uint32_t uid, const hardware::hidl_vec<uint8_t>& currentPasswordHandle,
        const hardware::hidl_vec<uint8_t>& currentPassword,
        const hardware::hidl_vec<uint8_t>& desiredPassword, enroll_cb _hidl_cb) {
    uint8_t* handle = nullptr;
    uint32_t handleLen = 0;

    int ret = impl_.enroll(uid, vecData(currentPasswordHandle),
                           static_cast<uint32_t>(currentPasswordHandle.size()),
                           vecData(currentPassword),
                           static_cast<uint32_t>(currentPassword.size()),
                           vecData(desiredPassword),
                           static_cast<uint32_t>(desiredPassword.size()), &handle, &handleLen);

    GatekeeperResponse response = fromLegacyResult(ret, handle, handleLen, false);
    delete[] handle;
    _hidl_cb(response);
    return {};
}

hardware::Return<void> HidlGatekeeper::verify(
        uint32_t uid, uint64_t challenge,
        const hardware::hidl_vec<uint8_t>& enrolledPasswordHandle,
        const hardware::hidl_vec<uint8_t>& providedPassword, verify_cb _hidl_cb) {
    uint8_t* token = nullptr;
    uint32_t tokenLen = 0;
    bool requestReenroll = false;

    int ret = impl_.verify(uid, challenge, vecData(enrolledPasswordHandle),
                           static_cast<uint32_t>(enrolledPasswordHandle.size()),
                           vecData(providedPassword),
                           static_cast<uint32_t>(providedPassword.size()), &token, &tokenLen,
                           &requestReenroll);

    GatekeeperResponse response = fromLegacyResult(ret, token, tokenLen, requestReenroll);
    delete[] token;
    _hidl_cb(response);
    return {};
}

hardware::Return<void> HidlGatekeeper::deleteUser(uint32_t /* uid */, deleteUser_cb _hidl_cb) {
    _hidl_cb(makeError(GatekeeperStatusCode::ERROR_NOT_IMPLEMENTED));
    return {};
}

hardware::Return<void> HidlGatekeeper::deleteAllUsers(deleteAllUsers_cb _hidl_cb) {
    _hidl_cb(makeError(GatekeeperStatusCode::ERROR_NOT_IMPLEMENTED));
    return {};
}

}  // namespace android
