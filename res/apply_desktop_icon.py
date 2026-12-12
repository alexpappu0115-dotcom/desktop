#!/usr/bin/env python3
"""Replace every desktop icon and logo from brand/desktop-icon-1024.png.

Fails if that file is missing. Never falls back to a RustDesk icon.
"""
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "brand" / "desktop-icon-1024.png"


def load_square() -> Image.Image:
    if not SOURCE.is_file():
        sys.exit(
            "missing brand/desktop-icon-1024.png — refusing to build with any other icon"
        )
    im = Image.open(SOURCE).convert("RGBA")
    if im.size != (1024, 1024):
        im = im.resize((1024, 1024), Image.Resampling.LANCZOS)
    return im


def save_png(im: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im.resize((size, size), Image.Resampling.LANCZOS).save(path, format="PNG")


def save_ico(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    im.save(path, format="ICO", sizes=sizes)


def save_icns(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    base = im.resize((1024, 1024), Image.Resampling.LANCZOS)
    sizes = [16, 32, 64, 128, 256, 512]
    extras = [base.resize((size, size), Image.Resampling.LANCZOS) for size in sizes]
    base.save(path, format="ICNS", append_images=extras)


def save_logo_svg(path: Path) -> None:
    # Raster logo is the source of truth. This SVG only exists so a leftover
    # vector reference cannot still be the RustDesk mark.
    path.write_text(
        """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <image href="icon.png" width="1024" height="1024"/>
</svg>
""",
        encoding="utf-8",
    )


def main() -> None:
    im = load_square()
    pngs = {
        ROOT / "res" / "icon.png": 1024,
        ROOT / "res" / "mac-icon.png": 1024,
        ROOT / "res" / "32x32.png": 32,
        ROOT / "res" / "64x64.png": 64,
        ROOT / "res" / "128x128.png": 128,
        ROOT / "res" / "128x128@2x.png": 256,
        ROOT / "flutter" / "assets" / "icon.png": 256,
        ROOT / "flutter" / "assets" / "logo.png": 512,
        ROOT / "flutter" / "assets" / "logo_light.png": 512,
        ROOT / "flutter" / "assets" / "logo_dark.png": 512,
        ROOT / "fastlane" / "metadata" / "android" / "en-US" / "images" / "icon.png": 512,
    }
    for path, size in pngs.items():
        save_png(im, path, size)
    for path in (
        ROOT / "res" / "icon.ico",
        ROOT / "res" / "tray-icon.ico",
        ROOT / "flutter" / "windows" / "runner" / "resources" / "app_icon.ico",
    ):
        save_ico(im, path)
    for path in (
        ROOT / "flutter" / "assets" / "icon.svg",
        ROOT / "res" / "logo.svg",
        ROOT / "res" / "logo-header.svg",
        ROOT / "res" / "scalable.svg",
    ):
        save_logo_svg(path)
    save_icns(im, ROOT / "flutter" / "macos" / "Runner" / "AppIcon.icns")
    print(f"applied {SOURCE}")


if __name__ == "__main__":
    main()
