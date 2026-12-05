p = "/path/to/aosp/vendor/redroid/mali/supplicant/service_gen.cpp"
s = open(p).read()
start = s.index("int main()")
head_main = """int main() {
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
"""
body = """  android::status_t ret = android::defaultServiceManager()->addService(
      android::String16("android.hardware.wifi.supplicant.ISupplicant/default"),
      android::IBinder::fromRaw(svc->asBinder().get()), 0, 0);
  if (ret != android::OK) {
    ALOGE("wifisupp-stub: add_service failed (%d)", ret);
    return 1;
  }
  ALOGI("wifisupp-stub: registered");
  ABinderProcess_startThreadPool();
  for (;;) pause();
  return 0;
}
"""
s = s[:start] + head_main + body
s = s.replace(
    "#include <android/binder_manager.h>",
    "#include <android/binder_manager.h>\n#include <binder/IBinder.h>\n#include <binder/IServiceManager.h>",
)
open(p, "w").write(s)
print("main rewritten")
