# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy"]
# ///
"""Recadre les captures Studio (fenêtre entière) sur le viewport en 16:9 centré (FOV vertical 90° : le 16:9 du jeu est
la bande centrale d'un viewport plus large), retourne l'image de 180° (rendu caméra retournée, contre la notification
Rojo du coin bas droit), écrit <nom>.png en 1280x720, et mesure la part d'écran couverte (pixels loin du fond uni).

Usage : uv run crop_studio.py <dossier_captures> <dossier_sortie> <x0,y0,x1,y1 du viewport dans la capture> [masque]
« masque » : peindre la zone de la notification Rojo (seulement si elle était affichée pendant le rendu).
"""

import json
import os
import sys

import numpy as np
from PIL import Image

SRC, DST = sys.argv[1], sys.argv[2]
x0, y0, x1, y1 = map(int, sys.argv[3].split(","))
MASK = len(sys.argv) > 4 and sys.argv[4] == "masque"
os.makedirs(DST, exist_ok=True)
h = y1 - y0
w = round(h * 16 / 9)
cx = (x0 + x1) / 2
box = (round(cx - w / 2), y0, round(cx - w / 2) + w, y1)
out = {}
for name in sorted(os.listdir(SRC)):
    if not name.endswith(".png"):
        continue
    im = Image.open(os.path.join(SRC, name)).convert("RGB").crop(box).rotate(180).resize((1280, 720), Image.LANCZOS)
    # notification Rojo (coin bas droit du viewport, en haut à gauche après retournement) : peinte du gris du fond
    if MASK:
        a0 = np.asarray(im).copy()
        a0[:175, :300] = np.median(a0[180:220, 310:450].reshape(-1, 3), axis=0)
        im = Image.fromarray(a0)
    im.save(os.path.join(DST, name))
    a = np.asarray(im).astype(float)
    # fond : couleur médiane des bandes du haut (le fond éclairé varie un peu du haut vers le bas)
    bg = np.median(a[:40].reshape(-1, 3), axis=0)
    diff = np.abs(a - bg).sum(axis=2)
    out[name[:-4]] = {"couverture_studio": float((diff > 60).mean())}
json.dump(out, open(os.path.join(DST, "couverture_studio.json"), "w"), indent=1)
print("OK", len(out), box)
