#!/usr/bin/env python3
"""Prepare the source tree for the GENERIC variant (no server preset, no personal names).

Run by the build workflow (variant: generic) before anything is compiled. It only touches
files in the CI checkout. The Rust side is switched by the DESKTOP_GENERIC environment
variable (see libs/hbb_common/build.rs); this script changes the text files that carry the
bundle identifier and the privacy-policy site name.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
OLD_ID = "com.alexfromfl.desktop"
NEW_ID = "com.platinumtechsolutions.desktop"

BUNDLE_FILES = [
    "flutter/macos/Runner/Configs/AppInfo.xcconfig",
    "flutter/macos/Runner/Info.plist",
    "flutter/macos/Runner.xcodeproj/project.pbxproj",
    "flutter/linux/CMakeLists.txt",
]


def sub(path, old, new, required=True):
    p = ROOT / path
    text = p.read_text(encoding="utf-8", errors="surrogateescape")
    if old not in text:
        if required:
            sys.exit(f"make-generic: {old!r} not found in {path}")
        return
    p.write_text(text.replace(old, new), encoding="utf-8", errors="surrogateescape")
    print(f"make-generic: patched {path}")


for f in BUNDLE_FILES:
    sub(f, OLD_ID, NEW_ID)

# The MSI license text names the console website; the generic build has no such site.
sub("res/msi/Package/License.rtf", "the website desktop.alexfromfl.com", "the desktop website")
print("make-generic: done")
