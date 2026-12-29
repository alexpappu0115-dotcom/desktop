#!/usr/bin/env python3
"""Embed the desktop recording enrollment key into a keyless setup.exe.
Usage: embed-enroll-key.py KEYLESS_EXE KEY_FILE OUTPUT_EXE
Never prints the key. The output must stay private.
"""
import hashlib, os, re, sys
from pathlib import Path

MARKER = b"DESKTOP_ENROLL_KEY_" + b"_" * 29

def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: embed-enroll-key.py KEYLESS_EXE KEY_FILE OUTPUT_EXE")
    src, keyfile, dst = map(Path, sys.argv[1:])
    key = keyfile.read_bytes().strip()
    if not re.fullmatch(rb"[0-9a-f]{48}", key):
        raise SystemExit("enrollment key must be 48 lowercase hex characters")
    data = src.read_bytes()
    if len(MARKER) != 48 or data.count(MARKER) != 1:
        raise SystemExit("expected exactly one enrollment key placeholder")
    out = data.replace(MARKER, key, 1)
    if dst.exists():
        raise SystemExit("output already exists; refusing to overwrite")
    fd = os.open(str(dst), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(out)
    print(hashlib.sha256(out).hexdigest() + "  " + str(dst))

if __name__ == "__main__":
    main()
