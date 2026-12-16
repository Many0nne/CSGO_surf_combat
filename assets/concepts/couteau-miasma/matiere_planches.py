# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Étape 2 (#694) : recale les rendus 3/4 de matière sur l'image redressée (même hauteur d'arme, échelle uniforme et
# translation seulement) et assemble les planches : A | B | image, recadrages image | A (haut, dos, bas), A cuit,
# cartes 1024.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H = ref.size
try:
    F = ImageFont.truetype("arial.ttf", 22)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu à fond transparent sur l'image redressée (hauteur d'arme, pommeau sur l'axe).
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (rp["y_bot"] - rp["y_top"]) / (rb - rt)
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


# Cette méthode permet d'assembler des images côte à côte (même hauteur).
def planche(ims, h=None):
    if h:
        ims = [im.resize((round(im.width * h / im.height), h), Image.LANCZOS) for im in ims]
    out = Image.new("RGB", (sum(i.width for i in ims) + 8 * (len(ims) - 1), ims[0].height), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 8
    return out


rec = {}
for nom in ("A", "B", "A_cuit"):
    f = C / f"etape2_{nom}_34.png"
    if f.exists():
        rec[nom] = recale(f)
        rec[nom].save(C / f"etape2_{nom}_recale.png")
planche([titre(ref, "image"), titre(rec["A"], "A : pierre grise"), titre(rec["B"], "B : obsidienne")]).save(
    C / "etape2_A_B_image.png")
CADRES = {"haut": (200, 200, 650, 440), "dos": (230, 300, 470, 1000), "bas": (330, 690, 640, 1000)}
for n, (x0, y0, x1, y1) in CADRES.items():
    a, b = (im.crop((x0, y0, x1, y1)) for im in (ref, rec["A"]))
    a, b = (im.resize((im.width * 2, im.height * 2), Image.LANCZOS) for im in (a, b))
    planche([titre(a, "image"), titre(b, "A")]).save(C / f"etape2_recadrage_{n}.png")
if "A_cuit" in rec:
    planche([titre(ref, "image"), titre(rec["A"], "A procédurale"), titre(rec["A_cuit"], "A cartes cuites 1024 seules")]
            ).save(C / "etape2_A_cuit.png")
    cartes = [Image.open(ICI / "textures" / f"miasma_lame_{n}.png").convert("RGB") for n in ("couleur", "rugosite",
                                                                                            "normales")]
    planche([titre(c_, t) for c_, t in zip(cartes, ("couleur", "rugosité", "normales"))], h=700).save(
        C / "etape2_cartes.png")
print("ok")
