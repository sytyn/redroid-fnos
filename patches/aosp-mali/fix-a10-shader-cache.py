#!/usr/bin/env python3
"""Disable the on-disk GL shader/program-binary cache in Android 10 (ANGLE/Mali).

Background
----------
On the A10 ANGLE image (`redroid/redroid:10.0.0-angle`, ANGLE 2.1.0 over
Vulkan 1.1 on Mali-G610) the first boot of a fresh /data renders correctly,
but every later boot with the same /data loses the SystemUI status bar and
the whole Launcher layer (only the wallpaper stays visible).  Deleting
/data/user_de/0/*/code_cache/* (or injecting those files into a good data
dir) reproduces / cures the failure deterministically:

    com.android.opengl.shaders_cache   <- libEGL egl_cache (EGL_ANDROID_blob_cache)
    com.android.skia.shaders_cache     <- hwui skiapipeline::ShaderCache

Both files are caches of ANGLE compiled program binaries
(glGetProgramBinary / glProgramBinary).  ANGLE 2.1.0 on this Mali driver
serializes programs fine but a reloaded program links successfully and
then draws nothing, so any app that restarts after its cache was written
renders with broken shaders.

Java side (`ActivityThread.setupGraphicsSupport`):

    HardwareRenderer.setupDiskCache(codeCacheDir)   // for every non-"android" process
        -> native HardwareRenderer.setupShadersDiskCache(openglPath, skiaPath)
            -> android::egl_set_cache_filename(openglPath)
            -> android::uirenderer::skiapipeline::ShaderCache::get().setFilename(skiaPath)

If the JNI wrapper returns immediately, neither filename is ever set, so
libEGL's blob cache and hwui's ShaderCache stay disabled and apps always
compile their shaders fresh (in-memory cache still works).

This script patches the JNI wrapper `setupShadersDiskCache` in the already
built binaries (64-bit and 32-bit copies are both shipped):

    AArch64 (lib64/libandroid_runtime.so, offset 0x11e8a4):
      stp x22, x21, [sp, #-0x30]!   (f6 57 bd a9)  -> ret (c0 03 5f d6)
    ARM/Thumb-2 (lib/libandroid_runtime.so, offset 0xbf3b2):
      push {r4, r5, r6, r7, lr}     (f0 b5)        -> bx lr (70 47)

The function is located by scanning the JNINativeMethod table for the
"setupShadersDiskCache" string instead of trusting a hard-coded offset, and
the original instruction bytes are verified before patching.

Usage:
    python3 fix-a10-shader-cache.py /path/to/lib64/libandroid_runtime.so \
                                     /path/to/lib/libandroid_runtime.so
    python3 fix-a10-shader-cache.py --check /path/to/lib64/libandroid_runtime.so
"""

import struct
import sys
from pathlib import Path

AARCH64_RET = bytes.fromhex("c0035fd6")  # ret
THUMB_BX_LR = bytes.fromhex("7047")      # bx lr

MACHINE_AARCH64 = 0xB7
MACHINE_ARM = 0x28


def parse_sections64(data: bytes):
    e_shoff = struct.unpack_from("<Q", data, 0x28)[0]
    e_shentsize = struct.unpack_from("<H", data, 0x3A)[0]
    e_shnum = struct.unpack_from("<H", data, 0x3C)[0]
    e_shstrndx = struct.unpack_from("<H", data, 0x3E)[0]
    secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        name, typ, flags, addr, offset, size, link, info, align, entsize = \
            struct.unpack_from("<IIQQQQIIQQ", data, off)
        secs.append(dict(name=name, typ=typ, addr=addr, off=offset,
                         size=size, link=link))
    return secs, e_shstrndx


def parse_sections32(data: bytes):
    e_shoff = struct.unpack_from("<I", data, 0x20)[0]
    e_shentsize = struct.unpack_from("<H", data, 0x2E)[0]
    e_shnum = struct.unpack_from("<H", data, 0x30)[0]
    e_shstrndx = struct.unpack_from("<H", data, 0x32)[0]
    secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        name, typ, flags, addr, offset, size, link, info, align, entsize = \
            struct.unpack_from("<IIIIIIIIII", data, off)
        secs.append(dict(name=name, typ=typ, addr=addr, off=offset,
                         size=size, link=link))
    return secs, e_shstrndx


def sec_names(data: bytes, secs, shstrndx):
    base = secs[shstrndx]["off"]
    for s in secs:
        end = data.index(b"\0", base + s["name"])
        s["sname"] = data[base + s["name"]:end].decode(errors="replace")


def vaddr_to_off(secs, vaddr):
    for s in secs:
        if s["typ"] != 8 and s["size"] > 0 and s["addr"] <= vaddr < s["addr"] + s["size"]:
            return s["off"] + (vaddr - s["addr"])
    return None


def find_wrapper(data: bytes, bits: int):
    """Return (file_off, orig_bytes) of the setupShadersDiskCache JNI wrapper."""
    if bits == 64:
        secs, shstrndx = parse_sections64(data)
    else:
        secs, shstrndx = parse_sections32(data)
    sec_names(data, secs, shstrndx)

    name_off = data.find(b"setupShadersDiskCache\0")
    if name_off < 0:
        raise RuntimeError("string 'setupShadersDiskCache' not found")
    name_vaddr = None
    for s in secs:
        if s["typ"] != 8 and s["size"] > 0 and s["off"] <= name_off < s["off"] + s["size"]:
            name_vaddr = s["addr"] + (name_off - s["off"])
            break
    if name_vaddr is None:
        raise RuntimeError("cannot map string to vaddr")

    ptr = struct.pack("<Q" if bits == 64 else "<I", name_vaddr)
    idx = 0
    while True:
        i = data.find(ptr, idx)
        if i < 0:
            raise RuntimeError("JNINativeMethod entry for setupShadersDiskCache not found")
        idx = i + 1
        # entry layout: { const char* name; const char* signature; void* fnPtr; }
        if bits == 64:
            fn = struct.unpack_from("<Q", data, i + 16)[0]
        else:
            fn = struct.unpack_from("<I", data, i + 8)[0]
        fn_off = vaddr_to_off(secs, fn & ~1 if bits == 32 else fn)
        if fn_off is None:
            continue
        return fn_off, fn


def patch_file(path: Path, check_only: bool) -> bool:
    data = bytearray(path.read_bytes())
    if len(data) < 64 or data[:4] != b"\x7fELF":
        print(f"{path}: not an ELF file", file=sys.stderr)
        return False
    machine = struct.unpack_from("<H", data, 0x12)[0]
    if machine == MACHINE_AARCH64:
        bits, patched = 64, AARCH64_RET
    elif machine == MACHINE_ARM:
        bits, patched = 32, THUMB_BX_LR
    else:
        print(f"{path}: unsupported ELF machine 0x{machine:x}", file=sys.stderr)
        return False

    fn_off, fn = find_wrapper(data, bits)
    cur = bytes(data[fn_off:fn_off + len(patched)])
    if cur == patched:
        print(f"{path}: already patched (wrapper @ 0x{fn_off:x})")
        return True
    if check_only:
        print(f"{path}: NOT patched (wrapper @ 0x{fn_off:x}, fn 0x{fn:x}, "
              f"first bytes {cur.hex()})")
        return False
    if bits == 64 and not cur.startswith(bytes.fromhex("f657bda9")):
        print(f"{path}: unexpected prologue {cur.hex()} at 0x{fn_off:x}", file=sys.stderr)
        return False
    if bits == 32 and cur != bytes.fromhex("f0b5"):
        print(f"{path}: unexpected prologue {cur.hex()} at 0x{fn_off:x}", file=sys.stderr)
        return False
    data[fn_off:fn_off + len(patched)] = patched
    path.write_bytes(bytes(data))
    print(f"{path}: patched wrapper @ 0x{fn_off:x} (fn 0x{fn:x}): "
          f"{cur.hex()} -> {patched.hex()}")
    return True


def main(argv):
    check_only = False
    args = argv[1:]
    if args and args[0] == "--check":
        check_only = True
        args = args[1:]
    if not args:
        print(__doc__)
        return 2
    ok = True
    for a in args:
        try:
            ok = patch_file(Path(a), check_only) and ok
        except Exception as e:  # noqa: BLE001
            print(f"{a}: {e}", file=sys.stderr)
            ok = False
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
