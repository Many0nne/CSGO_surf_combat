# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Chair, étape 5 (#694) : planche des coupes par le centre de l'œil (chair5_profil.png), horizontale et verticale : lame
# (face de l'œil à 0, autre face à −0,20), globe enfoncé, muqueuse et paupière (hauteur de la chair), pour l'étape 4 B
# et les variantes de profondeur.
#   uv run chair5_planches.py profil F_B G_E1 G_E2
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
OUT = ICI / "controle"
R = 0.37
EP = 0.20  # épaisseur de la lame au centre de l'œil
COUL = [(150, 150, 160), (255, 60, 200), (60, 200, 255)]


# Cette méthode permet de dessiner une coupe (horizontale ou verticale) de toutes les variantes dans un cadre.
def coupe(d, x0, W, H, cle, noms, titre, f, fb):
    m = 60
    xmin, xmax, ymin, ymax = -0.75, 0.75, -0.25, 0.42
    X = lambda x: x0 + m + (x - xmin) / (xmax - xmin) * (W - 2 * m)
    Y = lambda y: H - m - (y - ymin) / (ymax - ymin) * (H - 2 * m)
    d.rectangle([X(xmin), Y(0), X(xmax), Y(-EP)], fill=(55, 55, 60))  # lame
    for x in np.arange(-0.7, 0.71, 0.1):
        d.line([X(x), Y(ymin), X(x), Y(ymax)], fill=(40, 40, 46))
        d.text((X(x) - 12, Y(ymin) + 6), f"{x:.1f}", fill=(200, 200, 200), font=f)
    for y in np.arange(-0.2, 0.41, 0.1):
        d.line([X(xmin), Y(y), X(xmax), Y(y)], fill=(40, 40, 46))
        d.text((x0 + 8, Y(y) - 8), f"{y:.1f}", fill=(200, 200, 200), font=f)
    d.text((x0 + m, 12), titre, fill=(255, 235, 0), font=fb)
    for i, (nom, c) in enumerate(zip(noms, COUL)):
        g = json.loads((ICI / "chair" / nom / "bourrelet.json").read_text(encoding="utf-8"))
        e = g["enfonce"]
        xs = np.linspace(-R, R, 200)
        gl = np.sqrt(np.clip(R * R - xs * xs, 0, None)) - e
        pts = [(X(x), Y(y)) for x, y in zip(xs, gl)]
        d.line(pts, fill=c, width=1)  # globe (demi-sphère, base à −e)
        d.line([X(-R), Y(-e), X(R), Y(-e)], fill=c, width=1)
        u, h = np.array(g[cle]["u" if cle == "coupe_u" else "v"]), np.array(g[cle]["h"])
        k = (u > xmin) & (u < xmax)
        d.line([(X(a), Y(b)) for a, b in zip(u[k], h[k])], fill=c, width=3)
        d.rectangle([x0 + W - 330, 46 + i * 24, x0 + W - 312, 62 + i * 24], fill=c)
        d.text((x0 + W - 304, 44 + i * 24), f"{nom} : œil enfoncé de {e:.3f}, base à {-e:.3f}, marge {EP - e:.3f}", fill=(255, 255, 255), font=f)


def profil(noms):
    W, H = 1200, 560
    im = Image.new("RGB", (2 * W + 20, H), (16, 16, 18))
    d = ImageDraw.Draw(im)
    f, fb = ImageFont.truetype("arial.ttf", 15), ImageFont.truetype("arialbd.ttf", 19)
    coupe(d, 0, W, H, "coupe_u", noms, "coupe horizontale par le centre de l'œil (u, studs) : chair épaisse, globe fin, lame grise", f, fb)
    coupe(d, W + 20, W, H, "coupe_v", noms, "coupe verticale par le centre de l'œil (v, studs)", f, fb)
    im.save(OUT / "chair5_profil.png")
    print(OUT / "chair5_profil.png")


if __name__ == "__main__" and sys.argv[1] == "profil":
    profil(sys.argv[2:])
