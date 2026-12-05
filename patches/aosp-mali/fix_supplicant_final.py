import re

# 1) regen script: dlsym AServiceManager_addService (platform variant with allowIsolated)
p = "/tmp/gen_supplicant.py"
s = open(p).read()
start = s.index("int main() {")
end = s.index("}", s.index("return 0;", start)) + 1
new_main = """typedef binder_exception_t (*AddService2Fn)(AIBinder*, const char*, bool, bool);

int main() {
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
  const char* name = "android.hardware.wifi.supplicant.ISupplicant/default";
  AddService2Fn fn2 = reinterpret_cast<AddService2Fn>(
      dlsym(RTLD_DEFAULT, "AServiceManager_addService"));
  binder_exception_t err;
  if (fn2) {
    // platform libbinder export takes (binder, name, allowIsolated, isLazy)
    err = fn2(svc->asBinder().get(), name, true, false);
  } else {
    err = AServiceManager_addService(svc->asBinder().get(), name);
  }
  if (err != EX_NONE) {
    ALOGE("wifisupp-stub: add_service failed (%d)", err);
    return 1;
  }
  ALOGI("wifisupp-stub: registered");
  ABinderProcess_startThreadPool();
  for (;;) pause();
  return 0;
}"""
s = s[:start] + new_main + s[end:]
s = s.replace("#include <android/binder_manager.h>",
              "#include <android/binder_manager.h>\n#include <dlfcn.h>")
open(p, "w").write(s)
print("main v6 dlsym")

# 2) Android.bp: keep libbinder, link as vendor variant? we added it earlier; ensure present
p2 = "/path/to/aosp/vendor/redroid/mali/supplicant/Android.bp"
s2 = open(p2).read()
if '"libbinder",' not in s2:
    s2 = s2.replace('"libbinder_ndk",', '"libbinder_ndk",\n        "libbinder",')
    open(p2, "w").write(s2)
print("bp ok")

# 3) rc: class hal, on property trigger
p3 = "/path/to/aosp/vendor/redroid/mali/supplicant/wifisupp-stub.rc"
open(p3, "w").write("""service wifisupp-stub /vendor/bin/hw/wifisupp-stub
    class hal
    user root
    group root inet

on property:ro.boot.redroid_fake_wifi=1
    start wifisupp-stub
""")
print("rc updated")
