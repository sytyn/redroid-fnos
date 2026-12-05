p = "/tmp/gen_supplicant.py"
s = open(p).read()
s = s.replace('''  AddService2Fn fn2 = reinterpret_cast<AddService2Fn>(
      dlsym(RTLD_DEFAULT, "AServiceManager_addService"));''',
'''  void* hlib = dlopen("libbinder.so", RTLD_NOW | RTLD_GLOBAL);
  if (!hlib) hlib = dlopen("/system/lib64/libbinder.so", RTLD_NOW | RTLD_GLOBAL);
  AddService2Fn fn2 = hlib ? reinterpret_cast<AddService2Fn>(
      dlsym(hlib, "AServiceManager_addService")) : nullptr;''')
open(p, "w").write(s)
print("dlopen libbinder")
