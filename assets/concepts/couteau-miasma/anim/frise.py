# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Frise des temps (A2) : une ligne par piste, poses clés numérotées, fin de piste, verrous du jeu, murmures de l'inspect.

Usage : uv run frise.py <poses.json> <sortie.png>
"""

import json
import sys

from PIL import Image, ImageDraw, ImageFont

poses = json.load(open(sys.argv[1], encoding="utf-8"))
OUT = sys.argv[2]
# piste : (durée de la piste, verrou du jeu (s) ou None, repères supplémentaires)
TRACKS = {
    "Equip": (1.0, 1.0, {}),
    "Shoot": (1.0, 0.4, {0.5: "verrou si touché"}),
    "Shoot2": (1.067, 0.4, {0.5: "verrou si touché"}),
    "Stab": (1.2, 1.0, {1.1: "verrou si touché"}),
    "Inspect": (5.2, None, {2.3: "murmure 1", 3.2: "murmure 2", 4.0: "murmure 3"}),
}
F = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 15)
FB = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 17)
W, ROW, X0 = 1700, 110, 120
im = Image.new("RGB", (W, 60 + ROW * len(TRACKS)), (250, 250, 250))
d = ImageDraw.Draw(im)
d.text((10, 10), "MIASMA · frise des poses clés (temps en s ; rouge = verrou du jeu ; gris = fin de piste)", fill=(0, 0, 0), font=FB)
for row, (track, (length, lock, extra)) in enumerate(TRACKS.items()):
    y = 70 + row * ROW
    span = 5.4 if track == "Inspect" else 1.3
    sx = (W - X0 - 40) / span

    # Cette méthode permet de placer un temps de la piste sur l'axe de sa ligne lorsqu'on dessine la frise.
    def x_of(t):
        return X0 + t * sx

    d.text((10, y + 18), track, fill=(0, 0, 0), font=FB)
    d.line((X0, y + 30, x_of(span), y + 30), fill=(120, 120, 120), width=2)
    for k in range(int(span * 10) + 1):
        t = k / 10
        if track == "Inspect" and k % 5:
            continue
        d.line((x_of(t), y + 26, x_of(t), y + 34), fill=(150, 150, 150))
        d.text((x_of(t) - 8, y + 36), f"{t:.1f}", fill=(120, 120, 120), font=F)
    d.line((x_of(length), y + 5, x_of(length), y + 55), fill=(130, 130, 130), width=3)
    d.text((x_of(length) + 4, y + 2), f"fin {length:.2f}", fill=(100, 100, 100), font=F)
    if lock:
        d.line((x_of(lock), y + 5, x_of(lock), y + 55), fill=(220, 30, 30), width=3)
        d.text((x_of(lock) + 4, y + 56), f"verrou {lock:.1f}", fill=(220, 30, 30), font=F)
    for t, label in extra.items():
        d.line((x_of(t), y + 12, x_of(t), y + 48), fill=(220, 120, 0) if "murmure" in label else (230, 120, 120), width=1)
        d.text((x_of(t) + 3, y + 56 + (14 if "touché" in label else 0)), label, fill=(200, 100, 0) if "murmure" in label else (200, 80, 80), font=F)
    items = [p for p in poses if p["meta"].get("track") == track]
    for i, p in enumerate(items):
        t = p["meta"]["t"]
        x = x_of(t)
        d.ellipse((x - 9, y + 21, x + 9, y + 39), fill=(30, 80, 200))
        d.text((x - 4, y + 22), str(i + 1), fill="white", font=F)
im.save(OUT)
print("OK", OUT)
