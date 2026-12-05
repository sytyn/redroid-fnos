import re

HDR = ("/path/to/aosp/out/soong/.intermediates/hardware/interfaces/wifi/supplicant/aidl/"
       "android.hardware.wifi.supplicant-V1-ndk-source/gen/include/aidl/android/hardware/wifi/supplicant")

FILES = [("ISupplicantStaNetwork.h", "StubStaNetwork", "BnSupplicantStaNetwork"),
         ("ISupplicantStaIface.h", "StubStaIface", "BnSupplicantStaIface"),
         ("ISupplicantP2pIface.h", "StubP2pIface", "BnSupplicantP2pIface"),
         ("ISupplicant.h", "StubSupplicant", "BnSupplicant")]


def clean(t):
    t = re.sub(r"\s+", " ", t.strip())
    return t.replace("::aidl::android::hardware::wifi::supplicant::", "g::")


def split_param(p):
    q = p.strip()
    # split on the LAST space that is not inside <>
    depth = 0
    last = -1
    for i, ch in enumerate(q):
        if ch == "<":
            depth += 1
        elif ch == ">":
            depth -= 1
        elif ch == " " and depth == 0:
            last = i
    if last < 0:
        return q, ""
    return q[:last], q[last + 1:]


def methods(fname):
    txt = open(HDR + "/" + fname).read()
    out = []
    for m in re.finditer(r"virtual ::ndk::ScopedAStatus (\w+)\((.*?)\)\s*=\s*0;", txt, re.S):
        name = m.group(1)
        if name in ("getInterfaceVersion", "getInterfaceHash"):
            continue
        params = [split_param(x) for x in m.group(2).split(",") if x.strip()]
        out.append((name, [(clean(t), n) for t, n in params]))
    return out


def dflt(t):
    t = t.replace("*", "").strip()
    if t == "bool":
        return "false"
    if t == "int32_t":
        return "0"
    if t == "std::string":
        return '""'
    if t.startswith("std::vector"):
        return "{}"
    if t.startswith("std::shared_ptr"):
        return "nullptr"
    if t.startswith("g::"):
        return "static_cast<%s>(0)" % t
    return "{}"


OVERRIDES = {
    ("StubSupplicant", "addStaInterface"):
        "  *_aidl_return = ndk::SharedRefBase::make<StubStaIface>(in_ifName);\n"
        "  return ndk::ScopedAStatus::ok();",
    ("StubSupplicant", "addP2pInterface"):
        "  *_aidl_return = ndk::SharedRefBase::make<StubP2pIface>(in_ifName);\n"
        "  return ndk::ScopedAStatus::ok();",
    ("StubSupplicant", "getStaInterface"):
        "  *_aidl_return = ndk::SharedRefBase::make<StubStaIface>(in_ifName);\n"
        "  return ndk::ScopedAStatus::ok();",
    ("StubSupplicant", "listInterfaces"):
        "  g::IfaceInfo i;\n  i.name = \"wlan0\";\n  i.type = g::IfaceType::STA;\n"
        "  _aidl_return->push_back(i);\n  return ndk::ScopedAStatus::ok();",
    ("StubStaIface", "addNetwork"):
        "  *_aidl_return = ndk::SharedRefBase::make<StubStaNetwork>();\n"
        "  return ndk::ScopedAStatus::ok();",
    ("StubStaIface", "getNetwork"):
        "  *_aidl_return = ndk::SharedRefBase::make<StubStaNetwork>();\n"
        "  return ndk::ScopedAStatus::ok();",
    ("StubStaIface", "getName"):
        "  *_aidl_return = name_;\n  return ndk::ScopedAStatus::ok();",
    ("StubStaIface", "getMacAddress"):
        "  _aidl_return->assign(6, 0); (*_aidl_return)[0] = 0x02;\n"
        "  return ndk::ScopedAStatus::ok();",
}


def make_class(fname, cls, bn):
    decls = []
    bodies = []
    for name, params in methods(fname):
        sig = []
        for t, n in params:
            if n == "_aidl_return":
                sig.append("%s* _aidl_return" % t)
            elif t.startswith("const ") or t.endswith("&") or t.startswith("std::shared_ptr"):
                sig.append("%s %s" % (t, n))
            else:
                sig.append("%s %s" % (t, n))
        decls.append("  ndk::ScopedAStatus %s(%s) override;" % (name, ", ".join(sig)))
        key = (cls, name)
        if key in OVERRIDES:
            body = "ndk::ScopedAStatus %s::%s(%s) {\n%s\n}" % (
                cls, name, ", ".join(sig), OVERRIDES[key].rstrip())
        else:
            rets = [t for t, n in params if n == "_aidl_return"]
            body = "ndk::ScopedAStatus %s::%s(%s) {\n" % (cls, name, ", ".join(sig))
            if rets:
                body += "  *_aidl_return = %s;\n" % dflt(rets[0])
            body += "  return ndk::ScopedAStatus::ok();\n}"
        bodies.append(body)
    ctor = ""
    extra = ""
    if cls == "StubStaIface":
        ctor = "\n  explicit StubStaIface(std::string n) : name_(std::move(n)) { name_ = std::move(n); }"
        ctor = "\n  explicit StubStaIface(std::string n) : name_(std::move(n)) {}"
        extra = "\n\n private:\n  std::string name_;"
    cls_txt = "class %s : public g::%s {\n public:%s%s\n%s%s};" % (
        cls, bn, ctor, "\n" + "\n".join(decls), extra, "\n")
    return cls_txt, "\n\n".join(bodies)


parts_h, parts_c = [], []
for f, cls, bn in FILES:
    h, c = make_class(f, cls, bn)
    parts_h.append(h)
    parts_c.append(c)

out = """// redroid fake-wifi: generated AIDL supplicant stub service.
#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <log/log.h>

#include <memory>
#include <string>
#include <utility>
#include <vector>

#include <aidl/android/hardware/wifi/supplicant/BnSupplicant.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantP2pIface.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantStaIface.h>
#include <aidl/android/hardware/wifi/supplicant/BnSupplicantStaNetwork.h>

namespace g = aidl::android::hardware::wifi::supplicant;

namespace {
%s
}  // namespace

%s

int main() {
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
}
""" % ("\n\n".join(parts_h), "\n\n".join(parts_c))

open("/path/to/aosp/vendor/redroid/mali/supplicant/service_gen.cpp", "w").write(out)
print("generated", len(out))
