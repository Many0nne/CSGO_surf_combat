# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Cette méthode permet d'assembler les planches de l'étape 2 reprise 1 de l'œil (#694) : arme au 3/4 (regard caméra)
# à côté de l'image avec zoom ×3, gros plans étape 2 V1 contre reprise 1, poses de la reprise 1.
# Sorties : controle/oeil2r1_arme_34.png, oeil2r1_gros_plan.png, oeil2r1_poses.png.
# (oeil2r1_vaisseaux.png : `oeil_planche.py controle/oeil2r1_vaisseaux.png M1,V1,R1`.)
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W = ref.width
H = int(rp["y_top"] + L / rp["s"] + 40)
T = 560
try:
    F = ImageFont.truetype("arialbd.ttf", 28)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image (même code que planches_r17).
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
    d.rectangle([0, 0, im.width, 40], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 230, 0), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte.
def planche(ims):
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), max(i.height for i in ims)), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 10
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


# Cette méthode permet de charger un rendu carré à la taille de case.
def case(nom):
    return Image.open(C / f"{nom}.png").convert("RGB").resize((T, T), Image.LANCZOS)


ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
arme = recale(C / "oeil2r1_R1_34_regard.png")
ic = rp["iris_c"]
bx = (round(ic[0]) - 110, round(ic[1]) - 110, round(ic[0]) + 110, round(ic[1]) + 110)
zoom = [titre(im.crop(bx).resize((660, 660), Image.LANCZOS), t) for im, t in ((ref_h, "image x3"), (arme, "reprise 1 x3"))]
gauche = planche([titre(ref_h, "image"), titre(arme, "reprise 1, regard camera")])
planche([gauche, pile(zoom)]).save(C / "oeil2r1_arme_34.png")
pile([planche([titre(case("oeil2_V1_face_centre"), "etape 2 V1, face"), titre(case("oeil2_R1_face_centre"), "reprise 1, face")]),
      planche([titre(case("oeil2_V1_rasant_centre"), "etape 2 V1, rasant"),
               titre(case("oeil2_R1_rasant_centre"), "reprise 1, rasant")])]).save(C / "oeil2r1_gros_plan.png")
poses = [("centre", "centre"), ("haut", "haut 25°"), ("bas", "bas 25°"), ("gauche", "gauche 25°"),
         ("droite", "droite 25°"), ("max", "droite 49° (max)")]
ims = [titre(case(f"oeil2_R1_face_{p}"), t) for p, t in poses]
pile([planche(ims[:3]), planche(ims[3:])]).save(C / "oeil2r1_poses.png")
print("ok")
