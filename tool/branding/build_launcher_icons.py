#!/usr/bin/env python3
"""Builds Billfern's iOS and Android launcher icons from the approved symbol.

Usage (needs Pillow; nothing else, and nothing added to the app):
    python3 tool/branding/build_launcher_icons.py

Source (approved artwork, never modified):
    assets/branding/billfern_icon_foreground.png   the B symbol, transparent

The supplied billfern_app_icon.png shows the intended look, but its dark
tile has pre-rounded corners on a black border, so it can't be a full-bleed
icon. Every icon is therefore composed from the symbol on the approved
background colour, at the app icon's proportions.

Technical clean-up of the symbol only (no change to its shape or colours):
- faint stray pixels around the symbol (alpha at most 2) are cleared;
- semi-transparent edge pixels were matted against white and would show a
  light halo on the dark background, so they take the colour of the nearest
  opaque pixel (alpha unchanged);
- the symbol is centred on its bounding box (the supplied file sits 27 px
  low).

Outputs (committed):
    ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png
        opaque, full-bleed squares; iOS applies its own corner mask
    android/app/src/main/res/mipmap-<density>/
        ic_launcher.png             legacy square (Android 7.x)
        ic_launcher_round.png       legacy round
        ic_launcher_foreground.png  adaptive foreground (108 dp)
        ic_launcher_monochrome.png  themed icon (Android 13+)
    android/app/src/main/res/mipmap-anydpi-v26/ic_launcher(_round).xml and
    android/app/src/main/res/values/ic_launcher_background.xml are written
    by hand and reference these files.
"""

import json
import math
import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets/branding/billfern_icon_foreground.png"
IOS_SET = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
ANDROID_RES = ROOT / "android/app/src/main/res"

BACKGROUND = (0x08, 0x06, 0x1A)

# Symbol width as a share of the iOS icon: the same proportion as the
# symbol inside the tile of the supplied billfern_app_icon.png (590 / 999).
IOS_SYMBOL_WIDTH = 0.59

# Android adaptive icons are 108 dp; launcher masks may show any shape
# within the central 72 dp, and only a 66 dp circle is guaranteed. The
# symbol's farthest point stays inside a 64 dp circle (radius 32 / 108).
ADAPTIVE_RADIUS = 32 / 108
ADAPTIVE_DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
OPAQUE = 250


def clean_symbol() -> Image.Image:
    """The symbol cropped to its bounds, without halo or stray pixels."""
    image = Image.open(SOURCE).convert("RGBA")
    alpha = image.getchannel("A")
    bounds = alpha.point(lambda a: 255 if a > 8 else 0).getbbox()
    symbol = image.crop(bounds)
    pixels = symbol.load()
    width, height = symbol.size

    opaque = [[pixels[x, y][3] >= OPAQUE for x in range(width)] for y in range(height)]
    for y in range(height):
        for x in range(width):
            r, g, b, a = pixels[x, y]
            if a <= 8:
                pixels[x, y] = (0, 0, 0, 0)
            elif a < OPAQUE:
                pixels[x, y] = (*_nearest_opaque(pixels, opaque, x, y), a)
    return symbol


def _nearest_opaque(pixels, opaque, x, y):
    height, width = len(opaque), len(opaque[0])
    for radius in range(1, 12):
        best = None
        for dy in range(-radius, radius + 1):
            for dx in range(-radius, radius + 1):
                nx, ny = x + dx, y + dy
                if 0 <= nx < width and 0 <= ny < height and opaque[ny][nx]:
                    distance = dx * dx + dy * dy
                    if best is None or distance < best[0]:
                        best = (distance, pixels[nx, ny][:3])
        if best:
            return best[1]
    return pixels[x, y][:3]


def max_radius(symbol: Image.Image) -> float:
    """Farthest visible pixel from the symbol's centre, in source pixels."""
    pixels = symbol.load()
    cx, cy = symbol.width / 2, symbol.height / 2
    farthest = 0.0
    for y in range(symbol.height):
        for x in range(symbol.width):
            if pixels[x, y][3] > 128:
                farthest = max(farthest, math.hypot(x + 0.5 - cx, y + 0.5 - cy))
    return farthest


def place(symbol: Image.Image, canvas: int, scale: float, background) -> Image.Image:
    """The symbol scaled by [scale] and centred on a square canvas."""
    size = (round(symbol.width * scale), round(symbol.height * scale))
    scaled = symbol.resize(size, Image.LANCZOS)
    image = Image.new("RGBA", (canvas, canvas), background)
    image.alpha_composite(scaled, ((canvas - size[0]) // 2, (canvas - size[1]) // 2))
    return image


def build_ios(symbol: Image.Image) -> None:
    master = place(symbol, 1024, 1024 * IOS_SYMBOL_WIDTH / symbol.width, (*BACKGROUND, 255))
    master = master.convert("RGB")  # no alpha channel: App Store requirement
    contents = json.loads((IOS_SET / "Contents.json").read_text())
    for entry in contents["images"]:
        points = float(entry["size"].split("x")[0])
        pixels = round(points * int(entry["scale"].rstrip("x")))
        master.resize((pixels, pixels), Image.LANCZOS).save(IOS_SET / entry["filename"])


def build_android(symbol: Image.Image) -> None:
    master_size = 1296  # 108 dp at 12 px per dp, downscaled per density
    scale = ADAPTIVE_RADIUS * master_size / max_radius(symbol)
    foreground = place(symbol, master_size, scale, (0, 0, 0, 0))
    monochrome = Image.new("RGBA", foreground.size, (255, 255, 255, 0))
    monochrome.putalpha(foreground.getchannel("A"))

    # Legacy icons: the adaptive icon's visible 72 dp, composed.
    composed = Image.new("RGBA", foreground.size, (*BACKGROUND, 255))
    composed.alpha_composite(foreground)
    inset = master_size * 18 // 108
    visible = composed.crop((inset, inset, master_size - inset, master_size - inset))
    round_mask = Image.new("L", visible.size, 0)
    ImageDraw.Draw(round_mask).ellipse((0, 0, visible.width - 1, visible.height - 1), fill=255)
    round_icon = visible.copy()
    round_icon.putalpha(round_mask)

    for density, factor in ADAPTIVE_DENSITIES.items():
        folder = ANDROID_RES / f"mipmap-{density}"
        folder.mkdir(exist_ok=True)
        adaptive = round(108 * factor)
        legacy = round(48 * factor)
        foreground.resize((adaptive, adaptive), Image.LANCZOS).save(folder / "ic_launcher_foreground.png")
        monochrome.resize((adaptive, adaptive), Image.LANCZOS).save(folder / "ic_launcher_monochrome.png")
        visible.convert("RGB").resize((legacy, legacy), Image.LANCZOS).save(folder / "ic_launcher.png")
        round_icon.resize((legacy, legacy), Image.LANCZOS).save(folder / "ic_launcher_round.png")


def main() -> None:
    symbol = clean_symbol()
    build_ios(symbol)
    build_android(symbol)
    print(f"Symbol {symbol.width}x{symbol.height}; iOS and Android icons written.")


if __name__ == "__main__":
    main()
