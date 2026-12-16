# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 1 : contrôle de l'assemblage (chair G_E1 matière 5 + sclère de H_N) : l'œil ×3 au 3/4,
# E1 étape 5 | N étape 6r1 | assemblage, mêmes pixels ; et le haut de la lame sur l'axe (Z) pour la transposition.
#   uv run jonction1_oeil.py
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recadrer l'œil d'un rendu 3/4 (750 × 1000) et de l'agrandir ×3 avec un titre.
def oeil(nom, t, boite=(300, 440, 450, 600)):
    im = Image.open(C / f"{nom}.png").convert("RGBA")
    fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
    fond.alpha_composite(im)
    c = fond.crop(boite).resize(((boite[2] - boite[0]) * 3, (boite[3] - boite[1]) * 3), Image.LANCZOS).convert("RGB")
    ImageDraw.Draw(c).text((8, 6), t, fill=(255, 230, 0), font=F)
    return c


ims = [oeil("chair5_G_E1_34", "E1 etape 5"), oeil("chair6_H_N_34", "N etape 6r1"),
       oeil("jonction1_depart_34", "assemblage (E1 + oeil N)")]
out = Image.new("RGB", (sum(i.width for i in ims) + 20, ims[0].height), (30, 30, 30))
x = 0
for i in ims:
    out.paste(i, (x, 0))
    x += i.width + 10
out.save(C / "jonction1_oeil_x3.png")
# haut de la lame près de l'axe (|X| < 0,03, côté face) : Z max des sommets de la lame
v = np.array(json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["objets"]["Lame"]["verts"])
for lx in (0.03, 0.17, 0.25):
    sel = v[np.abs(v[:, 0]) < lx]
    print(f"haut de lame |X|<{lx} : Z max {sel[:, 2].max():.3f}")
for xx in (-0.6, -0.4, -0.25, 0.25, 0.35, 0.5):
    sel = v[np.abs(v[:, 0] - xx) < 0.02]
    print(f"haut de lame X={xx:+.2f} : Z max {sel[:, 2].max():.3f}")
