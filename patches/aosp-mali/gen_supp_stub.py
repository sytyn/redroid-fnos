import re, os
base="/path/to/aosp/hardware/interfaces/wifi/supplicant/aidl/android/hardware/wifi/supplicant"

def methods(fname):
    txt=open(os.path.join(base,fname)).read()
    txt=re.sub(r"/\*.*?\*/", "", txt, flags=re.S)
    out=[]
    for m in re.finditer(r"^\s*(oneway\s+)?([A-Za-z_][A-Za-z0-9_]*(?:\[\])?)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)\s*(?:=\s*\d+)?;", txt, re.M):
        ret, name = m.group(2), m.group(3)
        args=[]
        for a in filter(None, (x.strip() for x in m.group(4).split(","))):
            d="in"
            m2=re.match(r"^(in|out|inout)\s+", a)
            if m2: d=m2.group(1); a=a[m2.end():]
            mm=re.match(r"([A-Za-z_][A-Za-z0-9_\[\]]*)\s+([A-Za-z_][A-Za-z0-9_]*)$", a)
            if mm: args.append((d, mm.group(1), mm.group(2)))
        out.append((ret,name,args))
    return out

def ct(t):
    b={"byte[]":"std::vector<uint8_t>","String":"std::string","boolean":"bool","int":"int32_t","long":"int64_t"}
    if t in b: return b[t]
    if t.endswith("[]"): return "std::vector<"+ct(t[:-2])+">"
    return t

def dflt(t):
    if t=="boolean": return "false"
    if t in ("int","long"): return "0"
    if t=="String": return '"stub"'
    if t.endswith("[]"): return "{}"
    if t.startswith("ISupplicant"): return "nullptr"
    return "{}"

files=[("ISupplicant.aidl","StubSupplicant"),
       ("ISupplicantStaIface.aidl","StubStaIface"),
       ("ISupplicantP2pIface.aidl","StubP2pIface"),
       ("ISupplicantStaNetwork.aidl","StubStaNetwork"),
       ("ISupplicantP2pNetwork.aidl","StubP2pNetwork")]

hdr=[]; src=[]
for f,cls in files:
    ms=methods(f)
    iface=cls.replace("Stub","")
    hdr.append("class %s : public aidl::android::hardware::wifi::supplicant::%s {" % (cls, iface))
    hdr.append(" public:")
    hdr.append("  %s() = default;" % cls)
    hdr.append("  ~%s() override = default;" % cls)
    seen=set()
    for ret,name,args in ms:
        if name in seen: continue
        seen.add(name)
        ins=[]
        for d,t,n in args:
            if d in ("in","inout"): ins.append("const %s& %s" % (ct(t), n))
            else: ins.append("%s* %s" % (ct(t), n))
        if ret!="void": ins.append("%s* _aidl_return" % ct(ret))
        hdr.append("  ndk::ScopedAStatus %s(%s) override;" % (name, ", ".join(ins)))
    hdr.append("};"); hdr.append("")
    for ret,name,args in ms:
        if ("impl",name) in seen: pass
        ins=[]
        for d,t,n in args:
            if d in ("in","inout"): ins.append("const %s& %s" % (ct(t), n))
            else: ins.append("%s* %s" % (ct(t), n))
        if ret!="void": ins.append("%s* _aidl_return" % ct(ret))
        body="ndk::ScopedAStatus %s::%s(%s) {" % (cls, name, ", ".join(ins))
        body+="\n"
        if ret!="void": body+="  *_aidl_return = %s;\n" % dflt(ret)
        body+="  return ndk::ScopedAStatus::ok();\n}\n"
        src.append(body)

print("===HEADER===")
print("\n".join(hdr))
print("===SRC===")
print("\n".join(src))
