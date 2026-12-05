p = "/tmp/gen_supplicant.py"
s = open(p).read()
# current main has the crash-prone interface_cast version; replace whole main body conv lines
old = """  AIBinder* raw = svc->asBinder().get();
  AIBinder_incStrong(raw);  // hand this extra ref to the sp<> below
  android::sp<android::IBinder> binder{reinterpret_cast<android::IBinder*>(raw)};"""
assert old in s, "conv block not found"
start = s.index(old)
# replace with ndk::SpAIBinder->cpp via ABpBinder-style helper: use AIBinder_localGetMinSchedulerPolicy? no.
new = """  android::sp<android::IBinder> binder = ndk::SpAIBinder(svc->asBinder().get()).asNative<android::IBinder>();"""
s = s[:start] + new + s[start + len(old):]
open(p, "w").write(s)
print("uses SpAIBinder::asNative")
