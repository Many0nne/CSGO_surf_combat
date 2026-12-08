# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Reprise 17 (#694) : forme V4 + matière C2, rendu procédural contre rendu avec les cartes 1024 cuites seules.
# Sorties : controle/etape2r17_cuit_34.png (image | procédural | cuit) et etape2r17_cuit_haut_x3.png.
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
try:
    F = ImageFont.truetype("arialbd.ttf", 30)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image.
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
    d.rectangle([0, 0, im.width, 42], fill=(0, 0, 0))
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


ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
ims = [(ref_h, "image"), (recale(C / "etape2r12_P17_34.png"), "V4 + C2 procédural"),
       (recale(C / "etape2r12_K17_34.png"), "V4 + C2 cartes cuites 1024")]
planche([titre(im, t) for im, t in ims]).save(C / "etape2r17_cuit_34.png")
hb = (230, 250, 640, 480)
planche([titre(im.crop(hb).resize(((hb[2] - hb[0]) * 3, (hb[3] - hb[1]) * 3), Image.LANCZOS), t) for im, t in ims]
        ).save(C / "etape2r17_cuit_haut_x3.png")
print("ok")
