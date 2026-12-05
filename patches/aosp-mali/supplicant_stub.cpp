// Minimal ISupplicant AIDL service (redroid fake-wifi).
//
// The container has no real wpa_supplicant and no cfg80211 driver. The AOSP
// redroid product ships the supplicant binder service entry but no daemon,
// so WifiNative hangs at "Failed to connect to supplicant" and the Wi-Fi
// toggle can never reach the enabled state. This daemon answers the handful
// of calls the framework actually exercises during iface setup:
//   addStaInterface -> a no-op iface stub (callback registered, ignored)
//   getStaInterface/listInterfaces/removeInterface -> consistent stub state
//   every other method -> benign defaults.
#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <log/log.h>

#include <aidl/android/hardware/wifi/supplicant/BnSupplicant.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantP2pIface.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantStaIface.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantStaNetwork.h>
#include <aidl/android/hardware/wifi/supplicant/IfaceInfo.h>
#include <aidl/android/hardware/wifi/supplicant/IfaceType.h>

#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace aidl::android::hardware::wifi::supplicant {

namespace {
constexpr char kInstance[] = "default";

class StubStaNetwork : public BnSupplicantStaNetwork {
 public:
  ndk::ScopedAStatus disable() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus enable(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus enableSaePkOnlyMode(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus enableSuiteBEapOpenSslCiphers() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus enableTlsSuiteBEapPhase1Param(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getAuthAlg(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getBssid(std::vector<uint8_t>* o) override { o->assign(6, 0); return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getId(int32_t* o) override { *o = 1; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getKeyMgmtMask(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getMaxBssidNum(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPassword(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPhase2Method(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPhase2SubOptions(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPin(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPrivateKeyPasswd(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getPrivateKeyType(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getProtoMask(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getRequireOrAltSubjectMatch(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSimPin(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSimPin2(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSimPuk(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSimPuk2(std::string* o) override { *o = ""; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSsid(std::vector<uint8_t>* o) override { o->assign(5, 'x'); return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getSuiteBCurve(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getWepTxKeyIdx(int32_t* o) override { *o = 0; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus registerCallback(const std::shared_ptr<ISupplicantStaNetworkCallback>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setAuthAlg(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setBssid(const std::vector<uint8_t>&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setCaCert(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setCaCertSha256Fingerprint(const std::vector<uint8_t>&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setEapMethod(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setHexWepKey(int32_t, const std::vector<uint8_t>&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setIdentity(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPassword(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPhase2Method(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPinning(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPin(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPrivateKey(const std::string&, const std::string&, const std::string&, const std::string&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setProtoMask(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setRequireOrAltSubjectMatch(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setSim(int32_t, const std::string&, const std::string&, const std::string&, const std::string&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setSsid(const std::vector<uint8_t>&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setSuiteBCurve(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setWepTxKeyIdx(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setWepKey(const std::string&, bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setPmk(const std::vector<uint8_t>&) override { return ndk::ScopedAStatus::ok(); }
};

class StubStaIface : public BnSupplicantStaIface {
 public:
  explicit StubStaIface(std::string name) : name_(std::move(name)) {}
  ndk::ScopedAStatus addNetwork(std::shared_ptr<ISupplicantStaNetwork>* o) override {
    *o = ndk::SharedRefBase::make<StubStaNetwork>();
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus disconnect() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus enableAutoReconnect(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getKeyMgmtCapabilities(KeyMgmtMask* o) override {
    *o = static_cast<KeyMgmtMask>(0);
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getMacAddress(std::vector<uint8_t>* o) override {
    o->assign(6, 0);
    (*o)[0] = 0x02;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getName(std::string* o) override { *o = name_; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getNetwork(int32_t, std::shared_ptr<ISupplicantStaNetwork>* o) override {
    *o = ndk::SharedRefBase::make<StubStaNetwork>();
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getType(IfaceType* o) override {
    *o = IfaceType::STA;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getWpaDriverCapabilities(WpaDriverCapabilitiesMask* o) override {
    *o = static_cast<WpaDriverCapabilitiesMask>(0);
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus listNetworks(std::vector<int32_t>*) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus registerCallback(const std::shared_ptr<ISupplicantStaIfaceCallback>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus removeNetwork(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus reconnect() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setDebugParams(const DebugLevel&, bool, bool) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus signalDebugHalt(int32_t, const SupplicantDebug::DebugHaltSignal&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus signalDebugResume(int32_t, const SupplicantDebug::DebugHaltSignal&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus startWps(const WpsParams&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus terminate() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus updateNetwork(const std::shared_ptr<ISupplicantStaNetwork>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus addExtRadioWork(const std::string&, int32_t, int32_t, int32_t* o) override {
    *o = 0;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus removeExtRadioWork(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus addDppPeerUri(const std::string&, int32_t* o) override {
    *o = -1;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus removeDppPeerUri(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus abortDppQrCodeScannerConfig() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus startDppQrCodeGeneratorConfig(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus stopDppConfig() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus addRxFilter(RxFilterType) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus cancelWps() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus generateSelfDppConfiguration(const std::string&, const std::vector<uint8_t>&,
                                                 std::string* o) override {
    *o = "";
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getConnectionCapabilities(ConnectionCapabilities* o) override {
    *o = ConnectionCapabilities{};
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus initiateTdlsDiscover(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus initiateTdlsSetup(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus initiateTdlsTeardown(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus filsHlpAddRequest(const std::vector<uint8_t>&, const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus filsHlpFlushRequest() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus initiateHs20IconQuery(const std::vector<uint8_t>&, const std::string&,
                                           std::vector<uint8_t>* o) override {
    *o = {};
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus initiateVenueUrlAnqpQuery(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setMloLinkMode(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setQosPolicyFeatureEnabled(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus removeAllQosPolicies() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus removeQosPolicy(int32_t) override { return ndk::ScopedAStatus::ok(); }

 private:
  std::string name_;
};

class StubP2pIface : public BnSupplicantP2pIface {
 public:
  explicit StubP2pIface(std::string name) : name_(std::move(name)) {}
  ndk::ScopedAStatus getName(std::string* o) override { *o = name_; return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus getType(IfaceType* o) override {
    *o = IfaceType::P2P;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus registerCallback(const std::shared_ptr<ISupplicantP2pIfaceCallback>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus terminate() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus addGroup(bool, int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus removeGroup(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus addNetwork(std::shared_ptr<ISupplicantP2pNetwork>* o) override {
    *o = nullptr;
    return ndk::ScopedAStatus::fromExceptionCode(EX_SERVICE_SPECIFIC);
  }
  ndk::ScopedAStatus removeNetwork(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus addBonjourService(const std::vector<uint8_t>&, const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus addUpnpService(int32_t, const std::string&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus removeService(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus cancelConnect() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus configureExtListen(int32_t, int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus disconnect() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus removeExtListenTimers() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setGroupIdleTimeout(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setMloLinkMode(int32_t) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus startListen(bool) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus stopListen() override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus signalDebugHalt(const SupplicantDebug::DebugHaltSignal&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus signalDebugResume(const SupplicantDebug::DebugHaltSignal&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setDebugParams(const DebugLevel&, bool, bool) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus addRxFilter(RxFilterType) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus removeRxFilter(RxFilterType) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setP2pDriverState(const std::vector<P2pResponse>&, const std::vector<P2pDevice>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus startWps(const WpsParams&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus cancelWps(const std::string&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus createNfcHandoverRequest(std::vector<uint8_t>* o) override {
    *o = {};
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus createNfcHandoverSelect(const std::vector<uint8_t>&, std::vector<uint8_t>* o) override {
    *o = {};
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus reportNfcHandoverReceived(const std::vector<uint8_t>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setVendorElements(const std::vector<VendorElement>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setWifiConfigRequest(const WifiConfigRequest&) override {
    return ndk::ScopedAStatus::ok();
  }

 private:
  std::string name_;
};

class StubSupplicant : public BnSupplicant {
 public:
  StubSupplicant() {
    // pre-register the fake STA iface "wlan0" so both add and get succeed
    sta_ = ndk::SharedRefBase::make<StubStaIface>("wlan0");
  }
  ndk::ScopedAStatus addStaInterface(const std::string& ifName,
                                     std::shared_ptr<ISupplicantStaIface>* o) override {
    *o = ndk::SharedRefBase::make<StubStaIface>(ifName);
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus addP2pInterface(const std::string& ifName,
                                     std::shared_ptr<ISupplicantP2pIface>* o) override {
    *o = ndk::SharedRefBase::make<StubP2pIface>(ifName);
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getStaInterface(const std::string& ifName,
                                     std::shared_ptr<ISupplicantStaIface>* o) override {
    *o = sta_;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getP2pInterface(const std::string&, std::shared_ptr<ISupplicantP2pIface>* o) override {
    *o = nullptr;
    return ndk::ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
  }
  ndk::ScopedAStatus listInterfaces(std::vector<IfaceInfo>* o) override {
    IfaceInfo info;
    info.name = "wlan0";
    info.type = IfaceType::STA;
    o->push_back(info);
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus removeInterface(const IfaceInfo&) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus registerCallback(const std::shared_ptr<ISupplicantCallback>&) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus setConcurrencyPriority(IfaceType) override { return ndk::ScopedAStatus::ok(); }
  ndk::ScopedAStatus setDebugParams(const DebugLevel&, bool, bool) override {
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus getDebugLevel(DebugLevel* o) override {
    *o = DebugLevel::DEBUG;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus isDebugShowKeysEnabled(bool* o) override {
    *o = false;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus isDebugShowTimestampEnabled(bool* o) override {
    *o = false;
    return ndk::ScopedAStatus::ok();
  }
  ndk::ScopedAStatus terminate() override { return ndk::ScopedAStatus::ok(); }

 private:
  std::shared_ptr<StubStaIface> sta_;
};

}  // namespace
}  // namespace aidl::android::hardware::wifi::supplicant

int main() {
  using aidl::android::hardware::wifi::supplicant::StubSupplicant;
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
  binder_state* bs = binder_open("/dev/binderfs/binder", 128 * 1024);
  if (!bs) bs = binder_open("/dev/binder", 128 * 1024);
  if (!bs) {
    ALOGE("wifishim-supplicant: cannot open binder");
    return 1;
  }
  binder_state* ctx = bs;
  (void)ctx;
  binder_module* mod = binder_add_service_name(
      ndk::SpAIBinder(svc->asBinder()).get(),
      "android.hardware.wifi.supplicant.ISupplicant/default", 0);
  if (!mod) {
    ALOGE("wifishim-supplicant: cannot register service");
    return 1;
  }
  ALOGI("wifishim-supplicant: registered");
  ABinderProcess_startThreadPool();
  for (;;) pause();
  return 0;
}
