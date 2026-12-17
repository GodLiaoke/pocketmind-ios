#!/usr/bin/env python3
"""Generate the 1024x1024 App Icon PNG (kept out of git as a binary)."""
import math
from pathlib import Path

from PIL import Image, ImageDraw

S = 1024
img = Image.new("RGB", (S, S), (255, 255, 255))
px = img.load()
for y in range(S):
    for x in range(0, S, 4):
        t = (x + y) / (2 * S)
        color = (int(240 - 70 * t), int(249 - 55 * t), int(255 - 10 * t))
        for dx in range(4):
            if x + dx < S:
                px[x + dx, y] = color

d = ImageDraw.Draw(img, "RGBA")
for rad, alpha in [(330, 45), (300, 70), (268, 110)]:
    d.ellipse([512 - rad, 512 - rad, 512 + rad, 512 + rad], fill=(56, 189, 248, alpha))
d.ellipse([274, 274, 750, 750], fill=(255, 255, 255, 235), outline=(186, 230, 253, 255), width=10)
d.rounded_rectangle([332, 392, 692, 612], radius=72, fill=(2, 132, 199, 255))
d.polygon([(420, 600), (420, 700), (540, 600)], fill=(2, 132, 199, 255))
for cx in (442, 512, 582):
    d.ellipse([cx - 27, 475, cx + 27, 529], fill=(255, 255, 255, 255))

cx, cy = 716, 318
pts = []
for i in range(8):
    ang = math.pi * i / 4
    rad = 92 if i % 2 == 0 else 34
    pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
d.polygon(pts, fill=(14, 165, 233, 255))

out = Path("App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
out.parent.mkdir(parents=True, exist_ok=True)
img.save(out)
print(f"wrote {out}")
