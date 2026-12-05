# Find the root cause of broken `docker import` from on-DISK tars on the Fnos box.
# Run as:  python3 /tmp/impdiag.py
import os, subprocess, tarfile, hashlib, shutil, json

W = "/path/to/redroid-work"
REF = f"{W}/v3tree"

# rebuild v3 tree
subprocess.run("rm -rf %s && mkdir -p %s" % (REF, REF), shell=True)
img = subprocess.check_output("docker images -q dyt/redroid:13.0.0-arm64-fake-wifi", shell=True, text=True).strip()
cid = subprocess.check_output(f"docker create {img} true", shell=True, text=True).strip()
with subprocess.Popen(["docker", "export", cid], stdout=subprocess.PIPE) as p:
    subprocess.run(["tar", "-C", REF, "-xf", "-"], stdin=p.stdout)
subprocess.run(["docker", "rm", cid], stdout=subprocess.DEVNULL)

targets = ["init", "bin", "etc", "lib64", "system/bin", "system/etc", "system/lib64",
           "system/bin/sh", "system/etc/passwd", "lib64/libart.so"]
print("== source tree ==")
for t in targets:
    p = os.path.join(REF, t)
    if os.path.islink(p):
        print(f"{t}: LINK -> {os.readlink(p)}")
    elif os.path.isdir(p):
        n = len(os.listdir(p))
        print(f"{t}: DIR ({n} entries)")
    elif os.path.isfile(p):
        print(f"{t}: FILE {os.path.getsize(p)}")
    else:
        print(f"{t}: MISSING")

# make the tar (like our pipeline)
tarpath = f"{W}/diagtest.tar"
subprocess.run(f"rm -f {tarpath}; tar -C {REF} -cf {tarpath} .", shell=True)
print("tar size:", os.path.getsize(tarpath))

# list tar members (names + types) for top-level entries
tf = tarfile.open(tarpath)
top = {}
for m in tf.getmembers():
    name = m.name.removeprefix("./")
    if "/" not in name:
        top[name] = ("L" if m.issym() else ("d" if m.isdir() else "f")) + (f" -> {m.linkname}" if m.issym() else f" {m.size}")
print("tar top entries:")
for k in sorted(top): print("  ", k, top[k])

# import & inspect
subprocess.run("docker rmi dyt:redroid-rootfs-13 >/dev/null 2>&1 || true", shell=True)
subprocess.run(f"docker import --platform linux/arm64 {tarpath} dyt:redroid-rootfs-13", shell=True)
subprocess.run("rm -rf /tmp/ex; mkdir /tmp/ex; CID=$(docker create dyt:redroid-rootfs-13 true); docker export $CID | tar -C /tmp/ex -xf -; docker rm $CID >/dev/null", shell=True, executable="/bin/bash")
print("== exported image ==")
for t in targets:
    p = os.path.join("/tmp/ex", t)
    if os.path.islink(p):
        print(f"{t}: LINK -> {os.readlink(p)}")
    elif os.path.isdir(p):
        print(f"{t}: DIR ({len(os.listdir(p))})")
    elif os.path.isfile(p):
        print(f"{t}: FILE {os.path.getsize(p)}")
    else:
        print(f"{t}: MISSING")
print("sha compare system/bin/sh:", hashlib.md5(open(os.path.join(REF,"system/bin/sh"),'rb').read()).hexdigest())
try:
    print("sha export system/bin/sh:", hashlib.md5(open("/tmp/ex/system/bin/sh",'rb').read()).hexdigest())
except Exception as e:
    print("export sha:", e)
subprocess.run(f"rm -rf {REF} {tarpath} /tmp/ex", shell=True)
