# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 2 : planches de la souche en gris.
#   uv run jonction2_planches.py <variante>
# 1. controle/jonction2_<v>_34.png : image | nous (argile sur l'arme, Cycles) | nous tout en gris (Workbench), 3/4
#    recalé sur l'image redressée.
# 2. controle/jonction2_<v>_gros_plan.png : même trio au cadrage du recadrage ×3 de l'étape 1 (zone autour de la
#    jonction, ×3), recadré dans le rendu 3/4 en double résolution.
# 3. controle/jonction2_<v>_vues.png : face | dos | profil, en argile (Cycles) puis tout en gris (Workbench).
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
V = sys.argv[1] if len(sys.argv) > 1 else "A"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W = ref.width
H = int(rp["y_top"] + L / rp["s"] + 40)
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
FOND = (12, 12, 14, 255)


# Cette méthode permet de calculer le recalage d'un rendu 3/4 sur l'image redressée (échelle k, décalage), comme
# oeil_planches3.recale, pour pouvoir recadrer ensuite dans le rendu à pleine résolution.
def recalage(r):
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (L / rp["s"]) / (rb - rt)
    cx = xs[ys < rt + 24].mean()  # haut du pommeau (rendu en double résolution : 24 px = 12 px de recale)
    return k, rp["x_axe"] - cx * k, rp["y_top"] - rt * k


# Cette méthode permet de poser un rendu RGBA sur le fond sombre.
def a_plat(im):
    f = Image.new("RGBA", im.size, FOND)
    f.alpha_composite(im.convert("RGBA"))
    return f.convert("RGB")


# Cette méthode permet de renvoyer le rendu recalé au format de l'image, et le gros plan ×3 de la zone donnée (en
# pixels de l'image redressée), recadré dans le rendu à pleine résolution.
def recale_et_zoom(chemin, zone):
    r = Image.open(chemin).convert("RGBA")
    k, ox, oy = recalage(r)
    rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
    fond = Image.new("RGBA", (W, H), FOND)
    fond.alpha_composite(rs, (round(ox), round(oy)))
    x0, y0, x1, y1 = zone
    boite = ((x0 - ox) / k, (y0 - oy) / k, (x1 - ox) / k, (y1 - oy) / k)
    z = a_plat(r).crop(tuple(round(b) for b in boite)).resize(((x1 - x0) * 3, (y1 - y0) * 3), Image.LANCZOS)
    return fond.convert("RGB"), z


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 34], fill=(0, 0, 0))
    d.text((8, 5), t, fill=(255, 230, 0), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte à la même hauteur.
def cote(ims, h):
    ims = [i.resize((round(i.width * h / i.height), h), Image.LANCZOS) for i in ims]
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), h), (30, 30, 30))
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + 10
    return out


# Cette méthode permet d'empiler des lignes d'images.
def pile(lignes):
    out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10 * (len(lignes) - 1)),
                    (30, 30, 30))
    y = 0
    for l in lignes:
        out.paste(l, (0, y))
        y += l.height + 10
    return out


zone = (int(rp["x_axe"] - 150), int(rp["y_jonction"] - 150), int(rp["x_axe"] + 150), int(rp["y_jonction"] + 130))
cy34, cyz = recale_et_zoom(C / f"jonction2_{V}_cy_34.png", zone)
wb34, wbz = recale_et_zoom(C / f"jonction2_{V}_wb_34.png", zone)
refz = ref.crop(zone).resize(((zone[2] - zone[0]) * 3, (zone[3] - zone[1]) * 3), Image.LANCZOS)
hh = min(ref.height, cy34.height)
cote([titre(ref.crop((0, 0, W, hh)), "image"), titre(cy34.crop((0, 0, W, hh)), f"{V} : souche argile"),
      titre(wb34.crop((0, 0, W, hh)), f"{V} : tout en gris")], 1150).save(C / f"jonction2_{V}_34.png")
cote([titre(refz, "image x3"), titre(cyz, f"{V} x3, argile"), titre(wbz, f"{V} x3, gris")], 840).save(
    C / f"jonction2_{V}_gros_plan.png")
if (C / f"jonction2_{V}_wb_34r.png").exists():  # lumière rasante (vue 34r) : image ×3 | gris ×3 rasant
    _, wbr = recale_et_zoom(C / f"jonction2_{V}_wb_34r.png", zone)
    cote([titre(refz, "image x3"), titre(wbz, f"{V} x3, gris"), titre(wbr, f"{V} x3, gris, lumiere rasante")],
         840).save(C / f"jonction2_{V}_gros_plan_rasant.png")
vues = ["face", "dos", "profil"]
lignes = []
for mode, t in (("cy", "argile"), ("wb", "gris")):
    lignes.append(cote([titre(a_plat(Image.open(C / f"jonction2_{V}_{mode}_{v}.png")), f"{V} {v}, {t}") for v in vues],
                       800))
pile(lignes).save(C / f"jonction2_{V}_vues.png")
print("PLANCHES", V)
