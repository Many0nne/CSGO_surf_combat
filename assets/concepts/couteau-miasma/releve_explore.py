# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Exploration du seuil de clarté : masques à plusieurs seuils pour séparer l'arme du fond (étape 0, #694).
import sys
from pathlib import Path

import numpy as np
from PIL import Image

REF = Path(sys.argv[1])
OUT = Path(__file__).parent / "controle"
OUT.mkdir(exist_ok=True)

img = np.asarray(Image.open(REF).convert("RGB")).astype(np.float32)
lum = 0.2126 * img[..., 0] + 0.7152 * img[..., 1] + 0.0722 * img[..., 2]
print("taille", img.shape)
# profil du fond : coins
for name, (y, x) in {"hg": (20, 20), "hd": (20, 840), "milieu_g": (500, 100), "milieu_d": (500, 760)}.items():
    print(name, img[y, x], lum[y, x])
# histogramme grossier
h, e = np.histogram(lum, bins=26, range=(0, 260))
print(list(zip(e[:-1].astype(int), h)))

tiles = []
for t in (35, 45, 55, 65):
    m = (lum > t).astype(np.uint8) * 255
    tiles.append(Image.fromarray(m).resize((432, 576)))
board = Image.new("L", (432 * 4, 576))
for i, t in enumerate(tiles):
    board.paste(t, (432 * i, 0))
board.save(OUT / "explore_seuils.png")
