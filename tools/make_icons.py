#!/usr/bin/env python3
"""生成 iOS AppIcon（1024×1024）与配色资源。

沿用 Android 版 tools/icons.py 的设计：品牌蓝渐变底 + 白色 E 字标 + 播放三角。
iOS 图标会被系统自己裁圆角，所以这里不画圆角、不留透明边。
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONSET = os.path.join(ROOT, "ExViewer", "Assets.xcassets", "AppIcon.appiconset")
SS = 4  # 超采样

C1 = (0x2A, 0xAB, 0xEE)
C2 = (0x1F, 0x7C, 0xC9)

FONTS = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
]


def gradient(n):
    img = Image.new("RGB", (n, n))
    px = img.load()
    d = 2 * (n - 1) if n > 1 else 1
    for y in range(n):
        for x in range(n):
            t = (x + y) / d
            px[x, y] = tuple(int(a + (b - a) * t) for a, b in zip(C1, C2))
    return img


def pick_font(n):
    for path in FONTS:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, int(n * 0.52))
            except Exception:
                continue
    return ImageFont.load_default()


def draw_glyph(size):
    n = size * SS
    layer = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    k = n / 48.0
    cx = n / 2.0
    f = pick_font(n)
    txt = "E"
    try:
        box = d.textbbox((0, 0), txt, font=f)
    except Exception:
        box = (0, 0, n // 2, n // 2)
    tw, th = box[2] - box[0], box[3] - box[1]
    d.text((cx - tw / 2 - 5.5 * k, n / 2 - th / 2 - box[1]), txt, font=f, fill=(255, 255, 255, 255))
    x0, y0 = cx + 6.2 * k, n / 2 - 7.4 * k
    d.polygon([(x0, y0), (x0, y0 + 14.8 * k), (x0 + 12.2 * k, n / 2)], fill=(255, 255, 255, 235))
    return layer


def make(size, path):
    n = size * SS
    bg = gradient(n).convert("RGBA")
    bg.alpha_composite(draw_glyph(size))
    bg.convert("RGB").resize((size, size), Image.LANCZOS).save(path, "PNG")


def write_json(path, obj):
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, ensure_ascii=False, indent=2)
        fh.write("\n")


def color_asset(name, light, dark):
    d = os.path.join(ROOT, "ExViewer", "Assets.xcassets", name + ".colorset")
    os.makedirs(d, exist_ok=True)
    write_json(os.path.join(d, "Contents.json"), {
        "colors": [
            {"color": {"color-space": "srgb", "components": light}, "idiom": "universal"},
            {"appearances": [{"appearance": "luminosity", "value": "dark"}],
             "color": {"color-space": "srgb", "components": dark}, "idiom": "universal"},
        ],
        "info": {"author": "xcode", "version": 1},
    })


def main():
    os.makedirs(ICONSET, exist_ok=True)
    out = os.path.join(ICONSET, "AppIcon-1024.png")
    make(1024, out)
    write_json(os.path.join(ICONSET, "Contents.json"), {
        "images": [{"filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    })
    print("wrote", out)

    write_json(os.path.join(ROOT, "ExViewer", "Assets.xcassets", "Contents.json"),
               {"info": {"author": "xcode", "version": 1}})

    color_asset("AccentColor",
                {"alpha": "1.000", "blue": "0xEE", "green": "0xAB", "red": "0x2A"},
                {"alpha": "1.000", "blue": "0xEE", "green": "0xAB", "red": "0x2A"})
    color_asset("LaunchBackground",
                {"alpha": "1.000", "blue": "0xFF", "green": "0xFF", "red": "0xFF"},
                {"alpha": "1.000", "blue": "0x2B", "green": "0x21", "red": "0x17"})
    print("wrote color assets")


if __name__ == "__main__":
    sys.exit(main())
