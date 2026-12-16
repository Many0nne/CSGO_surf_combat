# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Étape 1, reprise 8 (#694) : planches des 4 matières sur la forme à pointe complète.
# Recalage à l'échelle réelle : px de l'image par stud (1/s) divisé par px du rendu par stud (hauteur rendue /
# longueur de l'arme), pommeau en haut sur l'axe ; l'arme, plus longue que sur l'image, dépasse vers le bas.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
info = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]
L = info["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W = ref.width
H = int(rp["y_top"] + L / rp["s"] + 40)
try:
    F = ImageFont.truetype("arial.ttf", 22)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image, pommeau sur l'axe.
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (L / rp["s"]) / (rb - rt)
    cx = xs[ys < rt + 12].mean()
    rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
    fond = Image.new("RGBA", (W, H), (10, 10, 12, 255))
    fond.alpha_composite(rs, (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k)))
    return fond.convert("RGB")


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 32], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 255, 255), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte (hauteur commune, complétée en bas).
def planche(ims):
    h = max(i.height for i in ims)
    out = Image.new("RGB", (sum(i.width for i in ims) + 8 * (len(ims) - 1), h), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 8
    return out


ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
noms = {"A": "A : pierre", "B": "B : obsidienne", "M1": "M1 : acier poli", "M2": "M2 : acier forgé noirci"}
rec = {k: recale(C / f"etape2_{k}_34.png") for k in noms}
planche([titre(ref_h, "image")] + [titre(rec[k], t) for k, t in noms.items()]).save(C / "etape1r8_matieres.png")
x0, y0, x1, y1 = 200, 200, 650, 440
gros = [titre(im.crop((x0, y0, x1, y1)).resize(((x1 - x0) * 2, (y1 - y0) * 2), Image.LANCZOS), t)
        for im, t in [(ref_h, "image")] + [(rec[k], t) for k, t in noms.items()]]
haut = Image.new("RGB", (gros[0].width * 3 + 16, gros[0].height * 2 + 8), (30, 30, 30))
for i, g in enumerate(gros):
    haut.paste(g, ((i % 3) * (g.width + 8), (i // 3) * (g.height + 8)))
haut.save(C / "etape1r8_haut_matieres.png")
prof = Image.open(C / "etape1_rendu_tranche_dos.png").convert("RGB").crop((300, 0, 564, 1152))
titre(prof, "profil").save(C / "etape1r8_profil.png")
ech = Image.open(C / "etape1_echelle_r15.png").convert("RGB")
titre(ech, "arme %.2f studs, personnage 8,3 studs" % L).save(C / "etape1r8_echelle.png")
print("ok, longueur", round(L, 3))
