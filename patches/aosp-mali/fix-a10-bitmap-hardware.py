#!/usr/bin/env python3
"""Force software bitmap decoding in Android 10 (disable HARDWARE bitmaps).

Background
----------
On the A10 ANGLE image (`redroid/redroid:10.0.0-angle`, ANGLE 2.1.0 over
Vulkan 1.1 on Mali-G610) Launcher3 icon cache entries decoded through
`BitmapFactory.decodeByteArray(..., inPreferredConfig = Bitmap.Config.HARDWARE)`
come back as valid 111x111 HARDWARE bitmaps whose pixels are all zero
(`copy(ARGB_8888)` yields nonzero=0, alphaSum=0).  The same blob decoded as
ARGB_8888 is correct, and hardware bitmaps created via
`Bitmap.createBitmap(Picture)` read back fine.  The failure is therefore in
the decode-to-hardware-bitmap upload path (CPU lock/upload into the
GraphicBuffer is not visible to the GPU on this stack), not in the display
or GPU readback path.

Launcher3 (`BaseIconCache`) sets
`mDecodeOptions.inPreferredConfig = Bitmap.Config.HARDWARE` whenever
`BitmapRenderer.USE_HARDWARE_BITMAP` is true (API >= 28), so every icon read
from `app_icons.db` after the first launch is affected -> desktop shows text
labels / search bar but no app icons or dock icons.

Java side (`BitmapFactory`):

    GraphicsJNI::isHardwareConfig(JNIEnv*, jobject config)   // config == HARDWARE(7)
        -> true  -> doDecode() calls Bitmap::allocateHardwareBitmap(decodingBitmap)
        -> false -> doDecode() keeps the software decoding bitmap

`android::bitmap::createBitmap` then wraps whatever doDecode returns.  If
`GraphicsJNI::isHardwareConfig` always returns false, doDecode rewrites
`options.inPreferredConfig` to the legacy software config and every
BitmapFactory decode (including Launcher3 icon cache reads and any
ImageDecoder path that consults the same helper) produces a normal
ARGB_8888 software bitmap.

This script patches the entry of `GraphicsJNI::isHardwareConfig` in the
already built binaries (64-bit and 32-bit copies are both shipped):

    AArch64 (lib64/libandroid_runtime.so, symbol value 0x15a110):
      cbz x1, ... ; stp x29, x30, [sp, #-0x10]!
        (81 01 00 b4 fd 7b bf a9)  ->  mov w0, wzr ; ret (00 00 80 52 c0 03 5f d6)
    ARM/Thumb-2 (lib/libandroid_runtime.so, symbol value 0xe8f31):
      cmp r1, #0 ; itt eq ; moveq r0, #0 ; bxeq lr
        (00 29 04 bf)              ->  movs r0, #0 ; bx lr (00 20 70 47)

The function is located through the `.dynsym` entry
`_ZN11GraphicsJNI16isHardwareConfigEP7_JNIEnvP8_jobject` instead of a
hard-coded offset, and the original instruction bytes are verified before
patching.

Usage:
    python3 fix-a10-bitmap-hardware.py /path/to/lib64/libandroid_runtime.so \
                                       /path/to/lib/libandroid_runtime.so
    python3 fix-a10-bitmap-hardware.py --check /path/to/lib64/libandroid_runtime.so
"""

import struct
import sys
from pathlib import Path

SYMBOL = "_ZN11GraphicsJNI16isHardwareConfigEP7_JNIEnvP8_jobject"

AARCH64_ORIG = bytes.fromhex("810100b4fd7bbfa9")   # cbz x1,...; stp x29,x30,[sp,#-0x10]!
AARCH64_PATCH = bytes.fromhex("00008052c0035fd6")  # mov w0, wzr; ret
THUMB_ORIG = bytes.fromhex("002904bf")             # cmp r1,#0; itt eq
THUMB_PATCH = bytes.fromhex("00207047")            # movs r0,#0; bx lr

MACHINE_AARCH64 = 0xB7
MACHINE_ARM = 0x28


def parse_sections(data: bytes, bits: int):
    if bits == 64:
        e_shoff = struct.unpack_from("<Q", data, 0x28)[0]
        e_shentsize = struct.unpack_from("<H", data, 0x3A)[0]
        e_shnum = struct.unpack_from("<H", data, 0x3C)[0]
        e_shstrndx = struct.unpack_from("<H", data, 0x3E)[0]
        fmt = "<IIQQQQIIQQ"
    else:
        e_shoff = struct.unpack_from("<I", data, 0x20)[0]
        e_shentsize = struct.unpack_from("<H", data, 0x2E)[0]
        e_shnum = struct.unpack_from("<H", data, 0x30)[0]
        e_shstrndx = struct.unpack_from("<H", data, 0x32)[0]
        fmt = "<IIIIIIIIII"
    secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        name, typ, flags, addr, offset, size, link, info, align, entsize = \
            struct.unpack_from(fmt, data, off)
        secs.append(dict(name=name, typ=typ, flags=flags, addr=addr, off=offset,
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


def find_symbol(data: bytes, bits: int):
    """Return (file_off, st_value) of GraphicsJNI::isHardwareConfig."""
    secs, shstrndx = parse_sections(data, bits)
    sec_names(data, secs, shstrndx)
    dynsym = next(s for s in secs if s["sname"] == ".dynsym")
    dynstr = secs[dynsym["link"]]
    entsize = 24 if bits == 64 else 16
    for k in range(dynsym["size"] // entsize):
        off = dynsym["off"] + k * entsize
        if bits == 64:
            st_name, st_info, st_other, st_shndx, st_value, st_size = \
                struct.unpack_from("<IBBHQQ", data, off)
        else:
            st_name, st_value, st_size, st_info, st_other, st_shndx = \
                struct.unpack_from("<IIIBBH", data, off)
        if st_shndx == 0 or st_value == 0:
            continue
        end = data.index(b"\0", dynstr["off"] + st_name)
        name = data[dynstr["off"] + st_name:end].decode(errors="replace")
        if name == SYMBOL:
            va = st_value & ~1 if bits == 32 else st_value
            fn_off = vaddr_to_off(secs, va)
            if fn_off is None:
                raise RuntimeError(f"cannot map symbol vaddr 0x{st_value:x} to file offset")
            return fn_off, st_value
    raise RuntimeError(f"symbol {SYMBOL} not found in .dynsym")


def patch_file(path: Path, check_only: bool) -> bool:
    data = bytearray(path.read_bytes())
    if len(data) < 64 or data[:4] != b"\x7fELF":
        print(f"{path}: not an ELF file", file=sys.stderr)
        return False
    machine = struct.unpack_from("<H", data, 0x12)[0]
    if machine == MACHINE_AARCH64:
        bits, orig, patched = 64, AARCH64_ORIG, AARCH64_PATCH
    elif machine == MACHINE_ARM:
        bits, orig, patched = 32, THUMB_ORIG, THUMB_PATCH
    else:
        print(f"{path}: unsupported ELF machine 0x{machine:x}", file=sys.stderr)
        return False

    fn_off, fn = find_symbol(data, bits)
    cur = bytes(data[fn_off:fn_off + len(patched)])
    if cur == patched:
        print(f"{path}: already patched (isHardwareConfig @ 0x{fn_off:x})")
        return True
    if check_only:
        print(f"{path}: NOT patched (isHardwareConfig @ 0x{fn_off:x}, symbol 0x{fn:x}, "
              f"first bytes {cur.hex()})")
        return False
    if cur != orig:
        print(f"{path}: unexpected prologue {cur.hex()} at 0x{fn_off:x}", file=sys.stderr)
        return False
    data[fn_off:fn_off + len(patched)] = patched
    path.write_bytes(bytes(data))
    print(f"{path}: patched isHardwareConfig @ 0x{fn_off:x} (symbol 0x{fn:x}): "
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
