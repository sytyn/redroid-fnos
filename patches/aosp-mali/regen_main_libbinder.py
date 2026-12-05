import re

# regen script on build host
p = "/tmp/gen_supplicant.py"
s = open(p).read()
old_main = '''int main() {
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
  if (AServiceManager_addService(svc->asBinder().get(),
                                 "android.hardware.wifi.supplicant.ISupplicant/default") !=
      EX_NONE) {
    ALOGE("wifisupp-stub: add_service failed");
    return 1;
  }
  ALOGI("wifisupp-stub: registered");
  ABinderProcess_startThreadPool();
  for (;;) pause();
  return 0;
}'''
new_main = '''int main() {
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
  android::status_t ret = android::defaultServiceManager()->addService(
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
}'''
assert old_main in s, "main block not found in gen script"
s = s.replace(old_main, new_main)
s = s.replace(
    "#include <android/binder_manager.h>",
    "#include <android/binder_manager.h>\n#include <binder/IBinder.h>\n#include <binder/IServiceManager.h>",
)
open(p, "w").write(s)
print("gen script updated")

# Android.bp: add libbinder
p2 = "/path/to/aosp/vendor/redroid/mali/supplicant/Android.bp"
s2 = open(p2).read()
if "libbinder\"" not in s2 and '"libbinder",' not in s2:
    s2 = s2.replace('"libbinder_ndk",', '"libbinder_ndk",\n        "libbinder",')
    open(p2, "w").write(s2)
print("bp updated:", '"libbinder",' in open(p2).read())
