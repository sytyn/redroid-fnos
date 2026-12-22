#!/usr/bin/env python3
"""Fix the A10 gralloc.redroid.so stride alignment (2 px -> 64-byte rows).

Background
----------
Android 10's redroid gralloc aligned the stride to 2 pixels:

    stride = (width + 1) & ~1          // 1080 -> 1080 px = 4320 bytes

Mali GPU + ANGLE's Vulkan backend require the row stride in bytes to be a
multiple of 64 bytes (16 pixels for RGBA_8888).  1080x1920 therefore renders
into all-zero buffers and screenshots/streams are black.  Widths that are
multiples of 16 (720, 736, 1088, 544, ...) work.

The same function also computes the allocation size as

    size = (aligned_height * stride * bpp + 4 + 4095) & ~0xfff

i.e. it already rounds UP to a 4096-byte page; the trailing `& ~0xfff` is not
a floor operation and does not under-allocate.

This script patches the two instructions in the already-built A10 binaries
(both 64-bit and 32-bit copies are shipped in /vendor/lib*/hw):

    AArch64:
      0x2a2c  add x9, x9, #1              -> add x9, x9, #15
      0x2a34  and x11, x9, #~1            -> and x11, x9, #~15
    ARM/Thumb-2:
      0x17e6  add.w r1, sl, #1            -> add.w r1, sl, #15
      0x17ec  bic r1, r1, #1              -> bic r1, r1, #15

The matching source fix lives on the angle-matrix branch in
patches/aosp-mali/gralloc10/gralloc.cpp.

Usage:
    python3 fix-a10-gralloc-stride.py /path/to/gralloc64.so /path/to/gralloc32.so
    python3 fix-a10-gralloc-stride.py --check /path/to/gralloc64.so
"""

import hashlib
import struct
import sys
from pathlib import Path

ORIG_SHA256 = {
    0xB7: "a2fe31d9a5f03ddc0f85d07ff92f9c85d8716b3f10702c16ab996096dcd9f078",  # AArch64
    0x28: "b14804ac3517b9528795654d4e9387f8c3aee8f89199d3911db0b62386205185",  # ARM
}

# machine -> [(file offset, original bytes, patched bytes, description)]
PATCHES = {
    0xB7: [
        (0x2A2C, bytes.fromhex("29050091"), bytes.fromhex("293D0091"),
         "add x9, x9, #1 -> #15"),
        (0x2A34, bytes.fromhex("2BF97F92"), bytes.fromhex("2BED7C92"),
         "and x11, x9, #~1 -> #~15"),
    ],
    0x28: [
        (0x17E6, bytes.fromhex("0AF10101"), bytes.fromhex("0AF10F01"),
         "add.w r1, sl, #1 -> #15"),
        (0x17EC, bytes.fromhex("21F00101"), bytes.fromhex("21F00F01"),
         "bic r1, r1, #1 -> #15"),
    ],
}


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def patch_file(path: Path, check_only: bool) -> bool:
    data = bytearray(path.read_bytes())
    if len(data) < 64 or data[:4] != b"\x7fELF":
        print(f"{path}: not an ELF file", file=sys.stderr)
        return False
    machine = struct.unpack_from("<H", data, 0x12)[0]
    patches = PATCHES.get(machine)
    if patches is None:
        print(f"{path}: unsupported ELF machine 0x{machine:x}", file=sys.stderr)
        return False

    orig_hash = ORIG_SHA256[machine]
    cur_hash = sha256(bytes(data))
    if cur_hash == orig_hash:
        state = "original"
    else:
        # Allow re-running on an already patched binary, but only if every
        # patch site is in the expected patched state.
        already = all(bytes(data[off:off + len(new)]) == new
                      for off, _old, new, _desc in patches)
        if not already:
            print(f"{path}: unrecognised binary (sha256={cur_hash})", file=sys.stderr)
            return False
        state = "already-patched"

    if check_only:
        print(f"{path}: {state}")
        return True

    if state == "original":
        for off, old, new, desc in patches:
            if bytes(data[off:off + len(old)]) != old:
                print(f"{path}: unexpected bytes at 0x{off:x}", file=sys.stderr)
                return False
            data[off:off + len(new)] = new
            print(f"{path}: 0x{off:x} {desc}")
        path.write_bytes(bytes(data))
        print(f"{path}: patched sha256={sha256(bytes(data))}")
    else:
        print(f"{path}: already patched, nothing to do")
    return True


def main() -> int:
    args = sys.argv[1:]
    check_only = False
    if args and args[0] == "--check":
        check_only = True
        args = args[1:]
    if not args:
        print(__doc__.strip().splitlines()[-2].strip(), file=sys.stderr)
        return 2
    ok = True
    for name in args:
        if not patch_file(Path(name), check_only):
            ok = False
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
