p = "/tmp/gen_supplicant.py"
s = open(p).read()
old = """  if (AServiceManager_addService(svc->asBinder().get(),
                                 "android.hardware.wifi.supplicant.ISupplicant/default") !=
      EX_NONE) {
    ALOGE("wifisupp-stub: add_service failed");
    return 1;
  }"""
new = """  if (AServiceManager_addServiceWithFlags(svc->asBinder().get(),
        "android.hardware.wifi.supplicant.ISupplicant/default",
        false, true) != EX_NONE) {
    ALOGE("wifisupp-stub: add_service failed");
    return 1;
  }"""
assert old in s, "main add block not found"
s = s.replace(old, new)
open(p, "w").write(s)
print("addservice_with_flags")
