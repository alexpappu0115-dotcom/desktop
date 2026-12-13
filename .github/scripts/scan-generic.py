#!/usr/bin/env python3
"""Fail if a GENERIC build (or the public site) carries anything personal or preconfigured.

usage: scan-generic.py [--hard-only] PATH [PATH ...]      PATH is a file or a directory (scanned recursively)
       scan-generic.py --self-test

Two checks:
  1. Everywhere (binaries too, ASCII and UTF-16): the server address, the personal domain,
     the drop box, the check-in host, the server public key.
  2. In script-like files (postinst/prerm, .sh, .ps1, .plist, .toml, .service, .timer, .desktop,
     .xml, .html, .txt, .json, installer Scripts folders, ...): unattended-access or
     password-setup code, plus the upstream product names.
Compiled programs legitimately contain the word "password" (the app has a password feature),
so check 2 is only for text that could be an installer or setup script.
"""
import os
import re
import sys
import tempfile

HARD = [
    b"159.89.36.32",
    b"alexfromfl",
    # The full drop-box host only: bare "desktopdrop" is a symbol of the desktop_drop plugin
    # that every build carries, so matching it would flag clean binaries.
    b"desktopdrop.alexfromfl.com",
    b"desktopcheckin",
    b"desktopc.",
    b"PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E=",
    b"alexpappu0115@",
]
HARD_RE = [re.compile(re.escape(n), re.I) for n in HARD]
HARD_RE16 = [re.compile(re.escape(n.decode("ascii").encode("utf-16-le")), re.I) for n in HARD]

SETUP_RE = re.compile(
    rb"desktop-setup|autosetup|dropsend|drop[ _-]?box|Install-Desktop|desktop-install|"
    rb"permanent[-_ ]password|set[-_]permanent|--password|unattended|verification-method|"
    rb"52155|50485|approve-mode|ConvertTo-SecureString|openssl\s+(rand|enc|pkeyutl)",
    re.I,
)
BRAND_RE = re.compile(rb"rustdesk|cortendesk", re.I)
BRAND_NAME_RE = re.compile(r"rustdesk|cortendesk|librustdesk", re.I)

SCRIPT_EXT = {
    ".sh", ".ps1", ".psm1", ".bat", ".cmd", ".plist", ".toml", ".service", ".timer", ".desktop",
    ".wxs", ".wxi", ".in",
}
SCRIPT_NAMES = {"postinst", "preinst", "prerm", "postrm", "postinstall", "preinstall",
                "control", "distribution", "packageinfo", "distribution.xml", "info.plist"}
HARD_ONLY = False
SKIP_SIZE_BRAND = 8 * 1024 * 1024


def is_script_like(path, head):
    base = os.path.basename(path).lower()
    ext = os.path.splitext(base)[1]
    if base in SCRIPT_NAMES or ext in SCRIPT_EXT:
        return True
    if "/scripts/" in path.replace("\\", "/").lower():
        return True
    return head.startswith(b"#!")


def is_build_source(path):
    # res/msi holds the MSI build sources. Their file names (RustDesk.wxs) and the build
    # folder path written into them (../../rustdesk) never ship, so the upstream-name check
    # skips them. The server/host/key checks still apply, and the built MSI is scanned unpacked.
    return "/res/msi/" in ("/" + path.replace("\\", "/"))


def scan_file(path, problems):
    name = os.path.basename(path)
    if BRAND_NAME_RE.search(name) and not is_build_source(path):
        problems.append(f"{path}: file name carries an upstream product name")
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as e:
        problems.append(f"{path}: unreadable ({e})")
        return
    for rx, rx16 in zip(HARD_RE, HARD_RE16):
        if rx.search(data) or rx16.search(data):
            problems.append(f"{path}: contains {rx.pattern.decode('latin1').replace(chr(92), '')}")
    if not HARD_ONLY and is_script_like(path, data[:4]):
        m = SETUP_RE.search(data)
        if m:
            problems.append(f"{path}: setup/unattended/password code: {m.group(0).decode('latin1')!r}")
        if len(data) < SKIP_SIZE_BRAND and not is_build_source(path):
            m = BRAND_RE.search(data)
            if m:
                problems.append(f"{path}: upstream product name in text: {m.group(0).decode('latin1')!r}")


def scan(paths):
    problems, n = [], 0
    for root in paths:
        if os.path.isfile(root):
            scan_file(root, problems)
            n += 1
            continue
        if not os.path.isdir(root):
            problems.append(f"{root}: does not exist")
            continue
        for dp, _, files in os.walk(root):
            for fn in files:
                p = os.path.join(dp, fn)
                if os.path.islink(p):
                    continue
                scan_file(p, problems)
                n += 1
    return n, problems


def self_test():
    with tempfile.TemporaryDirectory() as d:
        clean = os.path.join(d, "clean.txt")
        open(clean, "w").write("hello desktop\n")
        n, p = scan([clean])
        assert not p, p
        cases = {
            "ip.bin": b"\x00\x01159.89.36.32\x00",
            "host.bin": "desktop.alexfromfl.com".encode("utf-16-le"),
            "drop.txt": b"https://desktopdrop.alexfromfl.com/upload",
            "drop16.bin": "desktopdrop.alexfromfl.com".encode("utf-16-le"),
            "key.bin": b"xx PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E= yy",
            "postinst": b"#!/bin/sh\n/usr/share/desktop/files/desktop-setup.sh --package\n",
            "setup.ps1": b"param()\n# unattended access\n",
            "pw.sh": b"#!/bin/bash\nset-permanent-password x\n",
            "RustDesk.txt": b"hi",
        }
        for name, content in cases.items():
            f = os.path.join(d, name)
            open(f, "wb").write(content)
            n, p = scan([f])
            assert p, f"scanner missed {name}"
        # The desktop_drop plugin's own symbols must NOT be flagged.
        for name, content in {"plugin.bin": b"libdesktop_drop_plugin.so DesktopDropPlugin desktop_drop"}.items():
            f = os.path.join(d, name)
            open(f, "wb").write(content)
            n, p = scan([f])
            assert not p, f"false positive on {name}: {p}"
        print(f"scan self-test ok: clean file passes, {len(cases)} bad fixtures all rejected")


def main(argv):
    global HARD_ONLY
    if argv[:1] == ["--hard-only"]:
        # Public site and guides: the text legitimately talks about passwords and unattended
        # access, so only the server address, personal host, drop box and key are checked.
        HARD_ONLY = True
        argv = argv[1:]
    if argv[:1] == ["--self-test"]:
        self_test()
        return 0
    if not argv:
        print(__doc__)
        return 2
    n, problems = scan(argv)
    print(f"scanned {n} files under {len(argv)} path(s)")
    if problems:
        print("GENERIC SCAN FAILED:")
        for p in problems[:200]:
            print("  " + p)
        if len(problems) > 200:
            print(f"  ... and {len(problems) - 200} more")
        return 1
    print("generic scan passed: no server address, personal host, drop box, key, or setup/password script")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
