#!/usr/bin/env python3
"""Re-tag arm64 iOS static libraries so they link into an arm64 iOS Simulator build.

CI only (.github/workflows/desktop-ios.yml, simulator job). The native libraries
(libvpx, aom, libyuv, opus, ...) are built once by vcpkg for arm64 iOS devices.
The simulator on Apple Silicon runs the same arm64 instructions; only the
platform recorded in each object differs. This script rewrites, in every object
of every archive given:

  LC_BUILD_VERSION platform IOS (2)      -> IOSSIMULATOR (7)
  LC_VERSION_MIN_IPHONEOS                -> LC_BUILD_VERSION IOSSIMULATOR

and raises the minimum OS to MIN_OS when it is lower. Archives are rebuilt with
xcrun libtool. Nothing here is used for the device build or the shipped app.

usage: retag_for_simulator.py LIB_DIR [LIB_DIR ...]
"""
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
LC_SYMTAB = 0x2
LC_DYSYMTAB = 0xB
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
LC_NOTE = 0x31
LINKEDIT_DATA = {0x1D, 0x1E, 0x26, 0x29, 0x2B, 0x2E, 0x36, 0x80000033, 0x80000034}
NO_OFFSETS = {0x2D, 0x24, 0x25, 0x2F, 0x30, 0x32, 0x1B, 0x2A}  # linker opt, version mins, build version, uuid, source version
PLATFORM_IOS = 2
PLATFORM_IOSSIM = 7
MIN_OS = 15 << 16  # 15.0.0


class Unsupported(Exception):
    pass


PASS_THROUGH = {"not a thin 64-bit Mach-O object", "no platform load command"}


def u32(b, o):
    return struct.unpack_from("<I", b, o)[0]


def retag_object(data: bytes) -> bytes:
    if len(data) < 32 or u32(data, 0) != MH_MAGIC_64:
        raise Unsupported("not a thin 64-bit Mach-O object")
    buf = bytearray(data)
    ncmds, sizeofcmds = u32(buf, 16), u32(buf, 20)
    cmds = []
    off = 32
    for _ in range(ncmds):
        cmd, size = u32(buf, off), u32(buf, off + 4)
        cmds.append((cmd, off, size))
        off += size
    end_cmds = 32 + sizeofcmds

    vmin = [c for c in cmds if c[0] == LC_VERSION_MIN_IPHONEOS]
    bver = [c for c in cmds if c[0] == LC_BUILD_VERSION]
    if not vmin and not bver:
        raise Unsupported("no platform load command")

    for cmd, o, size in bver:
        platform, minos = u32(buf, o + 8), u32(buf, o + 12)
        if platform not in (PLATFORM_IOS, PLATFORM_IOSSIM):
            raise Unsupported(f"platform {platform} is not iOS")
        struct.pack_into("<II", buf, o + 8, PLATFORM_IOSSIM, max(minos, MIN_OS))
    if not vmin:
        return bytes(buf)
    if len(vmin) != 1 or bver:
        raise Unsupported("unexpected mix of platform load commands")

    # LC_VERSION_MIN_IPHONEOS (16 bytes) -> LC_BUILD_VERSION (24 bytes, no tools).
    _, vo, vsize = vmin[0]
    version, sdk = u32(buf, vo + 8), u32(buf, vo + 12)
    newcmd = struct.pack("<IIIIII", LC_BUILD_VERSION, 24, PLATFORM_IOSSIM, max(version, MIN_OS), max(sdk, MIN_OS), 0)
    grow = 24 - vsize

    # Lowest file offset of any data after the load commands.
    offsets = []
    for cmd, o, size in cmds:
        if cmd == LC_SEGMENT_64:
            nsects = u32(buf, o + 64)
            for i in range(nsects):
                so = o + 72 + 80 * i
                flags = u32(buf, so + 64)
                stype = flags & 0xFF
                if u32(buf, so + 48) and stype not in (0x1, 0x0C, 0x12):  # zerofill types have no file data
                    offsets.append(u32(buf, so + 48))
                if u32(buf, so + 56):
                    offsets.append(u32(buf, so + 56))
        elif cmd == LC_SYMTAB:
            offsets += [x for x in (u32(buf, o + 8), u32(buf, o + 16)) if x]
        elif cmd == LC_DYSYMTAB:
            offsets += [x for x in (u32(buf, o + k) for k in (32, 40, 48, 56, 64, 72)) if x]
        elif cmd in LINKEDIT_DATA:
            if u32(buf, o + 8):
                offsets.append(u32(buf, o + 8))
        elif cmd == LC_NOTE:
            offsets.append(struct.unpack_from("<Q", buf, o + 24)[0])
        elif cmd not in NO_OFFSETS:
            raise Unsupported(f"load command 0x{cmd:x} not handled")
    first_data = min([x for x in offsets if x] or [len(buf)])

    shift = 0
    if end_cmds + grow > first_data:
        shift = 16  # keeps 16-byte alignment of everything after the load commands
        if grow > shift:
            raise Unsupported("internal: grow larger than shift")

        def bump32(o):
            v = u32(buf, o)
            if v:
                struct.pack_into("<I", buf, o, v + shift)

        for cmd, o, size in cmds:
            if cmd == LC_SEGMENT_64:
                fo = struct.unpack_from("<Q", buf, o + 40)[0]
                fs = struct.unpack_from("<Q", buf, o + 48)[0]
                if fs:
                    struct.pack_into("<Q", buf, o + 40, fo + shift)
                for i in range(u32(buf, o + 64)):
                    so = o + 72 + 80 * i
                    stype = u32(buf, so + 64) & 0xFF
                    if stype not in (0x1, 0x0C, 0x12):
                        bump32(so + 48)
                    bump32(so + 56)
            elif cmd == LC_SYMTAB:
                bump32(o + 8)
                bump32(o + 16)
            elif cmd == LC_DYSYMTAB:
                for k in (32, 40, 48, 56, 64, 72):
                    bump32(o + k)
            elif cmd in LINKEDIT_DATA:
                bump32(o + 8)
            elif cmd == LC_NOTE:
                v = struct.unpack_from("<Q", buf, o + 24)[0]
                struct.pack_into("<Q", buf, o + 24, v + shift)
        tail = bytes(buf[end_cmds:])
        buf = buf[:end_cmds] + bytes(shift) + tail

    # Replace the command in place and slide the following commands up by grow bytes.
    head = bytes(buf[:vo])
    rest_cmds = bytes(buf[vo + vsize:end_cmds])
    after = bytes(buf[end_cmds + grow:])  # the grow bytes are padding (zero) by construction
    pad_region = bytes(buf[end_cmds:end_cmds + grow])
    if any(pad_region):
        raise Unsupported("no free space after load commands")
    out = bytearray(head + newcmd + rest_cmds + after)
    struct.pack_into("<I", out, 20, sizeofcmds + grow)
    return bytes(out)


def read_archive(data: bytes):
    if not data.startswith(b"!<arch>\n"):
        raise Unsupported("not an ar archive")
    pos = 8
    members = []
    gnu_names = b""
    while pos + 60 <= len(data):
        hdr = data[pos:pos + 60]
        name = hdr[0:16].decode("ascii", "replace").rstrip()
        size = int(hdr[48:58].decode().strip())
        body = data[pos + 60:pos + 60 + size]
        pos += 60 + size + (size & 1)
        if name.startswith("#1/"):
            n = int(name[3:])
            name, body = body[:n].rstrip(b"\0").decode("utf-8", "replace"), body[n:]
        elif name == "//":
            gnu_names = body
            continue
        elif name.startswith("/") and name[1:].isdigit():
            start = int(name[1:])
            name = gnu_names[start:gnu_names.index(b"/\n", start)].decode()
        name = name.rstrip("/")
        if name.startswith("__.SYMDEF") or name in ("", "/"):
            continue
        members.append((name, body))
    return members


def retag_archive(path: Path) -> int:
    members = read_archive(path.read_bytes())
    passthrough = set()
    with tempfile.TemporaryDirectory() as tmp:
        files = []
        for i, (name, body) in enumerate(members):
            out = Path(tmp) / f"{i:05d}_{os.path.basename(name)}"
            try:
                out.write_bytes(retag_object(body))
            except Unsupported as e:
                if str(e) not in PASS_THROUGH:
                    raise Unsupported(f"{name}: {e}")
                # Not code for a platform (no Mach-O, or no platform command): keep as is.
                out.write_bytes(body)
                passthrough.add(name)
            files.append(str(out))
        if not files:
            return 0
        new = path.with_suffix(".retag.a")
        listfile = Path(tmp) / "files.txt"
        listfile.write_text("\n".join(files) + "\n")
        subprocess.run(["xcrun", "libtool", "-static", "-no_warning_for_no_symbols", "-o", str(new), "-filelist", str(listfile)], check=True)
        new.replace(path)
    # Self-check: every object now says iOS Simulator.
    for name, body in read_archive(path.read_bytes()):
        if name in passthrough or name.split("_", 1)[-1] in passthrough:
            continue
        b = body
        if len(b) < 32 or u32(b, 0) != MH_MAGIC_64:
            continue
        ncmds = u32(b, 16)
        o, ok = 32, False
        for _ in range(ncmds):
            cmd, size = u32(b, o), u32(b, o + 4)
            if cmd == LC_VERSION_MIN_IPHONEOS:
                raise Unsupported(f"{path.name}:{name} still has LC_VERSION_MIN_IPHONEOS")
            if cmd == LC_BUILD_VERSION and u32(b, o + 8) == PLATFORM_IOSSIM:
                ok = True
            o += size
        if not ok:
            raise Unsupported(f"{path.name}:{name} is not tagged iOS Simulator")
    return len(files)


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    total = 0
    for d in argv[1:]:
        for lib in sorted(Path(d).rglob("*.a")):
            try:
                n = retag_archive(lib)
            except Unsupported as e:
                print(f"::error::{lib}: {e}")
                return 1
            print(f"{lib}: {n} objects re-tagged for the iOS Simulator")
            total += n
    print(f"done: {total} objects")
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
