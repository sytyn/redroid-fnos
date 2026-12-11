/*
 * Android 10 software gatekeeper HIDL service.
 *
 * Android 10's gatekeeper@1.0-service passthrough fetches a legacy
 * "gatekeeper.default" hardware module that does not exist in the redroid
 * tree and aborts in HIDL_FETCH_IGatekeeper.  Register the software
 * implementation directly instead.
 */
#define LOG_TAG "android.hardware.gatekeeper@1.0-service.software"

#include <android/hardware/gatekeeper/1.0/IGatekeeper.h>
#include <hidl/HidlTransportSupport.h>
#include <log/log.h>

#include "HidlGatekeeper.h"

using android::hardware::configureRpcThreadpool;
using android::hardware::joinRpcThreadpool;
using android::hardware::gatekeeper::V1_0::IGatekeeper;

int main() {
    configureRpcThreadpool(1, true /* willJoinThreadpool */);

    android::sp<IGatekeeper> gatekeeper = new android::HidlGatekeeper();
    android::status_t status = gatekeeper->registerAsService();
    if (status != android::OK) {
        ALOGE("Could not register software gatekeeper service: %d", status);
        return 1;
    }

    joinRpcThreadpool();
    return 0;
}
