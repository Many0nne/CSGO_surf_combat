# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), reprise 8 : schéma rapide des axes de jonction/J8<V> (contrôle avant la chaîne de la chair) : à
# gauche le plan de la lame (u, v) près du manche, haut de lame en jaune ; à droite le bandage déroulé (s, z),
# PriseBasse en rouge. Chaque point est un disque de la largeur de la veine.
#   uv run jonction8_schema.py A B   → controle/jonction8_schema.png
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
K = 700  # px par stud
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
HL = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))["haut_lame"]
OC = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
Z_PB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["empties"]["PriseBasse"]["loc"][2]


# Cette méthode permet de dessiner les disques d'une liste de polylignes (u, v, largeur) dans un cadre donné.
def disques(dr, polys, x0, y1, col):
    for pts in polys:
        for p in pts:
            x, y, r = (p[0] - x0) * K, (y1 - p[1]) * K, p[2] / 2 * K
            dr.ellipse([x - r, y - r, x + r, y + r], fill=col)


lignes = []
for V in sys.argv[1:] or ["A", "B"]:
    D = ICI / "jonction" / (V if V.startswith("J") else f"J8{V}")
    J = json.loads((D / "axes.json").read_text(encoding="utf-8"))
    M = json.loads((D / "manche_arbre.json").read_text(encoding="utf-8"))
    u0, u1, v0, v1 = -0.70, 0.85, 0.40, 1.56
    im = Image.new("RGB", (int((u1 - u0) * K), int((v1 - v0) * K)), (40, 40, 44))
    dr = ImageDraw.Draw(im)
    us = np.linspace(-0.3, 0.45, 50)
    zt = np.interp(us + OC[0], HL["X"], HL["Z"]) - OC[2]
    dr.line([((u - u0) * K, (v1 - z) * K) for u, z in zip(us, zt)], fill=(230, 200, 40), width=3)
    disques(dr, list(J["elements"].values()), u0, v1, (190, 70, 80))
    disques(dr, [b["pts"] for b in J["branches"].values()], u0, v1, (150, 60, 120))
    dr.text((8, 8), f"{V} lame", fill=(255, 230, 0), font=F)
    per = 2 * math.pi * 0.168
    s0, s1, z0, z1 = -per / 2 - 0.05, per / 2 + 0.05, -0.12, 0.72
    ib = Image.new("RGB", (int((s1 - s0) * K), int((z1 - z0) * K)), (40, 40, 44))
    db = ImageDraw.Draw(ib)
    db.line([(0, (z1 - Z_PB) * K), (ib.width, (z1 - Z_PB) * K)], fill=(220, 50, 50), width=3)
    for sx in (-per / 2, per / 2):
        db.line([((sx - s0) * K, 0), ((sx - s0) * K, ib.height)], fill=(90, 90, 90), width=2)
    polys = []
    for b in M["branches"].values():
        polys.append([[((p[0] + per / 2) % per) - per / 2, p[1], p[2]] for p in b["pts"]])
    disques(db, polys, s0, z1, (150, 60, 120))
    db.text((8, 8), f"{V} bandage déroulé (dos aux bords)", fill=(255, 230, 0), font=F)
    h = max(im.height, ib.height)
    l_ = Image.new("RGB", (im.width + ib.width + 10, h), (20, 20, 20))
    l_.paste(im, (0, 0))
    l_.paste(ib, (im.width + 10, 0))
    lignes.append(l_)
out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10 * len(lignes)), (20, 20, 20))
y = 0
for l_ in lignes:
    out.paste(l_, (0, y))
    y += l_.height + 10
out.save(ICI / "controle" / "jonction8_schema.png")
print("SCHEMA", out.size)
