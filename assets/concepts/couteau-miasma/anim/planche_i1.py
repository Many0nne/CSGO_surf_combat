# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Planche des rendus Studio de l'Inspect I1 (#694) : une piste, une image toutes les `pas` images, temps incrusté.

Usage : uv run planche_i1.py <images> <Piste> <sortie.jpg> [pas=6] [de=0] [a=fin] [colonnes=6]
"""

import glob
import os
import sys

from PIL import Image, ImageDraw, ImageFont

FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 18)
fichiers = sorted(glob.glob(os.path.join(sys.argv[1], sys.argv[2] + "_[0-9][0-9][0-9][0-9].png")))
pas = int(sys.argv[4]) if len(sys.argv) > 4 else 6
de = int(sys.argv[5]) if len(sys.argv) > 5 else 0
a = int(sys.argv[6]) if len(sys.argv) > 6 else len(fichiers) - 1
cols = int(sys.argv[7]) if len(sys.argv) > 7 else 6
idx = list(range(de, a + 1, pas))
w, h = 320, 180
im = Image.new("RGB", (cols * w, ((len(idx) + cols - 1) // cols) * h), (20, 20, 20))
for k, i in enumerate(idx):
    v = Image.open(fichiers[i]).convert("RGB").resize((w, h))
    d = ImageDraw.Draw(v)
    d.rectangle((0, 0, 110, 22), fill=(20, 20, 20))
    d.text((4, 1), f"{i} {i / 30:.2f}s", fill="white", font=FONT)
    d.line((w / 2 - 5, h / 2, w / 2 + 5, h / 2), fill=(255, 0, 0))
    d.line((w / 2, h / 2 - 5, w / 2, h / 2 + 5), fill=(255, 0, 0))
    im.paste(v, ((k % cols) * w, (k // cols) * h))
im.save(sys.argv[3], quality=85)
