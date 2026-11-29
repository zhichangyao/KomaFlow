#!/usr/bin/env python3
"""Generates the macOS and iOS app icons from the logo artwork.

    python3 tool/make_icons.py assets/icon/komaflow_logo.jpg

The artwork is a rounded square on a white background. The white corners are
filled with the neighbouring background colour to get a full-bleed square:

- iOS wants full-bleed squares without transparency (the system rounds them).
- macOS wants the rounded shape drawn by the app, inset on a transparent
  canvas with a soft shadow (824 x 824 body on a 1024 canvas, the standard
  macOS icon grid).

Needs Pillow (pip install pillow).
"""

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
MACOS_SET = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
IOS_SET = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
MASTER = ROOT / "assets/icon/komaflow_icon_1024.png"

# macOS icon grid (1024 canvas).
MAC_BODY = 824
MAC_RADIUS = 185.4
MAC_SHADOW_OFFSET = 10
MAC_SHADOW_BLUR = 12
MAC_SHADOW_ALPHA = 0.3


SAMPLE = 160  # source pixels sampled per row for the corner colour


def _median(colors):
    return tuple(sorted(c[i] for c in colors)[len(colors) // 2] for i in range(3))


def full_bleed(src: Image.Image) -> Image.Image:
    """Replaces the white area outside the rounded square with the colour of
    the nearest pixel inside it on the same row (the background is a vertical
    gradient, so this continues it)."""
    im = src.convert("RGB")
    w, h = im.size
    # Near-white pixels connected to a corner are outside the shape.
    light = im.convert("L").point(lambda v: 255 if v > 200 else 0)
    for corner in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if light.getpixel(corner) == 255:
            ImageDraw.floodfill(light, corner, 128)
    outside = light.point(lambda v: 255 if v == 128 else 0)
    # Also cover the anti-aliased fringe.
    outside = outside.filter(ImageFilter.MaxFilter(9))
    # Colours are sampled further in: where the edge is nearly horizontal the
    # fringe runs a long way along a row.
    far = outside.filter(ImageFilter.MaxFilter(25))

    px = im.load()
    out, fa = outside.load(), far.load()
    for y in range(h):
        inside = [x for x in range(w) if out[x, y] == 0]
        if not inside:
            continue
        left, right = inside[0], inside[-1]
        clean = [x for x in range(left, right + 1) if fa[x, y] == 0]
        ls, rs = (clean[0], clean[-1]) if clean else (left, right)
        # Median over a stretch of the row: near the top and bottom edges the
        # shape's border runs just outside the image and lightens a few dozen
        # pixels next to the corner.
        lc = _median([px[x, y] for x in range(ls, min(ls + SAMPLE, rs + 1))])
        rc = _median([px[x, y] for x in range(max(rs - SAMPLE, ls), rs + 1)])
        for x in range(left):
            px[x, y] = lc
        for x in range(right + 1, w):
            px[x, y] = rc
    return im


def rounded_mask(size: int, radius: float, scale: int = 4) -> Image.Image:
    big = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle(
        (0, 0, size * scale - 1, size * scale - 1), radius=radius * scale, fill=255
    )
    return big.resize((size, size), Image.LANCZOS)


def macos_icon(master: Image.Image) -> Image.Image:
    canvas = 1024
    inset = (canvas - MAC_BODY) // 2
    body = master.resize((MAC_BODY, MAC_BODY), Image.LANCZOS).convert("RGBA")
    mask = rounded_mask(MAC_BODY, MAC_RADIUS)
    body.putalpha(mask)

    shadow_alpha = Image.new("L", (canvas, canvas), 0)
    shadow_alpha.paste(mask, (inset, inset + MAC_SHADOW_OFFSET))
    shadow_alpha = shadow_alpha.filter(ImageFilter.GaussianBlur(MAC_SHADOW_BLUR))
    shadow_alpha = shadow_alpha.point(lambda v: int(v * MAC_SHADOW_ALPHA))
    icon = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    icon.putalpha(shadow_alpha)
    icon.alpha_composite(body, (inset, inset))
    return icon


def write_set(folder: Path, icon: Image.Image, rgb: bool) -> None:
    images = json.loads((folder / "Contents.json").read_text())["images"]
    done = set()
    for entry in images:
        name = entry["filename"]
        if name in done:
            continue
        done.add(name)
        points = float(entry["size"].split("x")[0])
        pixels = round(points * int(entry["scale"].rstrip("x")))
        out = icon.resize((pixels, pixels), Image.LANCZOS)
        if rgb:
            out = out.convert("RGB")  # App icons on iOS must not have alpha.
        out.save(folder / name, optimize=True)
        print(f"{folder.relative_to(ROOT)}/{name}: {pixels}px")


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = Image.open(sys.argv[1])
    master = full_bleed(source).resize((1024, 1024), Image.LANCZOS)
    MASTER.parent.mkdir(parents=True, exist_ok=True)
    master.save(MASTER, optimize=True)
    print(f"{MASTER.relative_to(ROOT)}: 1024px full-bleed master")
    write_set(IOS_SET, master, rgb=True)
    write_set(MACOS_SET, macos_icon(master), rgb=False)


if __name__ == "__main__":
    main()
