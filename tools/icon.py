#!/usr/bin/env python3
"""Draws the app icon, the same loop as `LoopMark` in the app: tools/icon.py"""
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).parent.parent / "App/Assets.xcassets/AppIcon.appiconset"
SIZE, BIG = 1024, 3072


def loop(width, middle):
    points = []
    for step in range(1201):
        t = -math.pi * 1.18 + step / 1200 * 2 * math.pi * 1.18
        points.append((0.52 * t + 1.25 * math.sin(t), -1.25 * math.cos(t)))
    left, right = min(x for x, _ in points), max(x for x, _ in points)
    top, bottom = min(y for _, y in points), max(y for _, y in points)
    scale = width / (right - left)
    return [(middle + (x - (left + right) / 2) * scale, middle + (y - (top + bottom) / 2) * scale) for x, y in points]


def scallop(radius, wave, count, middle):
    return [
        (middle + radius * (1 - wave + wave * math.cos(count * a)) * math.cos(a), middle + radius * (1 - wave + wave * math.cos(count * a)) * math.sin(a))
        for a in (i / 1440 * 2 * math.pi for i in range(1440))
    ]


def icon(ground, shape, line):
    top, bottom = ground
    column = Image.new("RGB", (1, BIG))
    for y in range(BIG):
        part = y / (BIG - 1)
        column.putpixel((0, y), tuple(round(a + (b - a) * part) for a, b in zip(top, bottom)))
    picture = column.resize((BIG, BIG))
    draw = ImageDraw.Draw(picture)
    draw.polygon(scallop(BIG * 0.385, 0.04, 9, BIG / 2), fill=shape)
    points, thick = loop(BIG * 0.43, BIG / 2), BIG * 0.062
    for x, y in points:
        draw.ellipse((x - thick / 2, y - thick / 2, x + thick / 2, y + thick / 2), fill=line)
    return picture.resize((SIZE, SIZE), Image.LANCZOS)


pictures = {
    "light": icon(((0xC4, 0xF3, 0xF9), (0x9A, 0xE3, 0xEE)), (0x1B, 0x68, 0x71), (0xEA, 0xFC, 0xFF)),
    "dark": icon(((0x12, 0x25, 0x28), (0x0A, 0x16, 0x18)), (0x8F, 0xD3, 0xDD), (0x06, 0x36, 0x3C)),
    "tinted": icon(((0, 0, 0), (0, 0, 0)), (0xD8, 0xD8, 0xD8), (0x18, 0x18, 0x18)),
}
images = []
for name, picture in pictures.items():
    picture.save(OUT / f"{name}.png", optimize=True)
    image = {"filename": f"{name}.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
    if name != "light":
        image["appearances"] = [{"appearance": "luminosity", "value": name}]
    images.append(image)
(OUT / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
sheet = Image.new("RGB", (900, 300), "white")
for i, picture in enumerate(pictures.values()):
    sheet.paste(picture.resize((280, 280), Image.LANCZOS), (10 + i * 300, 10))
Path(__file__).parent.parent.joinpath("build").mkdir(exist_ok=True)
sheet.save(Path(__file__).parent.parent / "build/icons.png")
