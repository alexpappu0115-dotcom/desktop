#!/usr/bin/env python3
"""Assemble the public download site.

usage: build-site.py --downloads DIR --site SRC --out DIST --release LABEL

DIR holds the files from the GENERIC build artifacts (names start with desktop-generic-).
SRC is public-site/. DIST is the finished site (SRC without its README and build script,
plus downloads/ with the five files, SHA256SUMS and version.json).
It fails if a file is missing, an unexpected file is present, or a source name is not generic.
"""
import argparse
import datetime
import hashlib
import html
import json
import os
import re
import shutil
import sys

# (source pattern, public name, platform, title, subtitle, button)
FILES = [
    (r"desktop-generic-(?P<v>[\d.]+)-aarch64\.dmg$", "desktop-{v}-macos-apple-silicon.dmg", "mac", "Mac, Apple silicon", "M1 and later - disk image (.dmg)", "Download for Mac"),
    (r"desktop-generic-(?P<v>[\d.]+)-x86_64\.dmg$", "desktop-{v}-macos-intel.dmg", "mac", "Mac, Intel", "Intel processors - disk image (.dmg)", "Download for Mac"),
    (r"desktop-generic-(?P<v>[\d.]+)-x86_64-install\.exe$", "desktop-{v}-windows-x64-setup.exe", "win", "Windows", "Windows 10 and 11, 64-bit - installer (.exe)", "Download installer"),
    (r"desktop-generic-(?P<v>[\d.]+)-x86_64\.msi$", "desktop-{v}-windows-x64.msi", "win", "Windows (MSI)", "For administrators - MSI package", "Download MSI"),
    (r"desktop-generic-(?P<v>[\d.]+)-x86_64\.deb$", "desktop-{v}-linux-amd64.deb", "linux", "Linux", "Ubuntu, Debian and relatives, 64-bit - .deb", "Download .deb"),
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n:.0f} {unit}" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--downloads", required=True)
    ap.add_argument("--site", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--release", default="development build")
    a = ap.parse_args()

    names = sorted(n for n in os.listdir(a.downloads) if os.path.isfile(os.path.join(a.downloads, n)))
    unexpected = [n for n in names if not n.startswith("desktop-generic-")]
    if unexpected:
        sys.exit(f"build-site: not generic build files, refusing: {unexpected}")
    found, version = [], None
    for pat, public, plat, title, sub, btn in FILES:
        m = [n for n in names if re.match(pat, n)]
        if len(m) != 1:
            sys.exit(f"build-site: expected exactly one file for {pat}, found {m}")
        v = re.match(pat, m[0]).group("v")
        if version not in (None, v):
            sys.exit(f"build-site: mixed versions {version} and {v}")
        version = v
        found.append((m[0], public.format(v=v), plat, title, sub, btn))
    used = {f[0] for f in found}
    extra = [n for n in names if n not in used]
    if extra:
        sys.exit(f"build-site: unexpected files in downloads: {extra}")

    if os.path.exists(a.out):
        shutil.rmtree(a.out)
    shutil.copytree(a.site, a.out, ignore=shutil.ignore_patterns("README.md", "build-site.py", "__pycache__"))
    dl = os.path.join(a.out, "downloads")
    os.makedirs(dl, exist_ok=True)

    cards, rows, sums, meta = [], [], [], []
    for src, public, plat, title, sub, btn in found:
        dst = os.path.join(dl, public)
        shutil.copyfile(os.path.join(a.downloads, src), dst)
        digest, size = sha256(dst), os.path.getsize(dst)
        sums.append(f"{digest}  {public}")
        meta.append({"file": public, "platform": plat, "bytes": size, "sha256": digest})
        e = html.escape
        cards.append(
            f'<div class="card"><h3>{e(title)}</h3><p class="sub">{e(sub)}</p>'
            f'<a class="btn" href="downloads/{e(public)}">{e(btn)}</a><span class="size">{human(size)}</span>'
            f'<div class="sha">SHA256 {digest}</div></div>'
        )
        rows.append(f'<tr><td>{e(public)}</td><td>{human(size)}</td><td class="mono">{digest}</td></tr>')

    with open(os.path.join(dl, "SHA256SUMS"), "w", newline="\n") as f:
        f.write("\n".join(sums) + "\n")
    built = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    with open(os.path.join(dl, "version.json"), "w") as f:
        json.dump({"name": "desktop", "version": version, "release": a.release, "built": built, "files": meta}, f, indent=2)
        f.write("\n")

    p = os.path.join(a.out, "index.html")
    text = open(p, encoding="utf-8").read()
    for k, v in {"@@VERSION@@": version, "@@RELEASE@@": html.escape(a.release), "@@BUILT@@": built,
                 "@@CARDS@@": "\n".join(cards), "@@ROWS@@": "\n".join(rows)}.items():
        text = text.replace(k, v)
    if "@@" in text:
        sys.exit("build-site: unreplaced placeholder in index.html")
    open(p, "w", encoding="utf-8").write(text)
    print(f"site assembled: version {version}, {len(found)} files")
    for m in meta:
        print(f"  {m['file']}  {m['bytes']} bytes  {m['sha256']}")


if __name__ == "__main__":
    main()
