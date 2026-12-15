# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "imageio-ffmpeg", "scipy"]
# ///
"""Planche de l'aperçu filaire I1 (#694) : une piste, une image toutes les `pas` images (contrôle interne, pas un livrable).

Usage : uv run planche_apercu_i1.py <poses.json> <Piste> <sortie.jpg> [pas=6] [de=0] [a=fin]
"""

import json
import sys

from PIL import Image, ImageDraw

from apercu_i1 import H, W, dessiner
from videos_a3 import FONT

poses = json.load(open(sys.argv[1], encoding="utf-8"))
fr = [p for p in poses if p["meta"]["track"] == sys.argv[2]]
pas = int(sys.argv[4]) if len(sys.argv) > 4 else 6
de = int(sys.argv[5]) if len(sys.argv) > 5 else 0
a = int(sys.argv[6]) if len(sys.argv) > 6 else len(fr) - 1
idx = list(range(de, a + 1, pas))
cols = 6
w, h = W // 2, H // 2
im = Image.new("RGB", (cols * w, ((len(idx) + cols - 1) // cols) * h), (20, 20, 20))
for k, i in enumerate(idx):
    v = dessiner(fr[i]).resize((w, h))
    ImageDraw.Draw(v).text((4, 2), f"{i} {i / 30:.2f}s", fill="white", font=FONT)
    im.paste(v, ((k % cols) * w, (k // cols) * h))
im.save(sys.argv[3], quality=85)
