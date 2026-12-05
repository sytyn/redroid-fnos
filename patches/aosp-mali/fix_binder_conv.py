p = "/tmp/gen_supplicant.py"
s = open(p).read()
start = s.index("int main() {")
end = s.index("}", s.index("return 0;", start)) + 1
new_main = """int main() {
  ABinderProcess_setThreadPoolMaxThreadCount(2);
  std::shared_ptr<StubSupplicant> svc = ndk::SharedRefBase::make<StubSupplicant>();
  AIBinder* raw = svc->asBinder().get();
  AIBinder_incStrong(raw);  // hand this extra ref to the sp<> below
  android::sp<android::IBinder> binder{reinterpret_cast<android::IBinder*>(raw)};
  android::status_t ret = android::defaultServiceManager()->addService(
      android::String16("android.hardware.wifi.supplicant.ISupplicant/default"), binder, 0, 0);
  if (ret != android::OK) {
    ALOGE("wifisupp-stub: add_service failed (%%d)", ret);
    return 1;
  }
  ALOGI("wifisupp-stub: registered");
  ABinderProcess_startThreadPool();
  for (;;) pause();
  return 0;
}"""
s = s[:start] + new_main + s[end:]
open(p, "w").write(s)
print("main v3")
