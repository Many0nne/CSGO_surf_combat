# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Étape 2, reprise 10 (#694) : gros plans ×3 de la pierre, image de référence contre rendu A recalé, mêmes cadres.
# Usage : uv run zoom_r10.py [rendu_34.png] [suffixe]
import json
import sys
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
RENDU = Path(sys.argv[1]) if len(sys.argv) > 1 else C / "etape2_A_34.png"
SUF = sys.argv[2] if len(sys.argv) > 2 else "r10"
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


# Cette méthode permet d'assembler des images côte à côte.
def planche(ims):
    out = Image.new("RGB", (sum(i.width for i in ims) + 8 * (len(ims) - 1), max(i.height for i in ims)), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 8
    return out


ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
a = recale(RENDU)
print("taille", W, H, "repere", rp)
planche([titre(ref_h, "image"), titre(a, f"A {SUF}")]).save(C / f"etape2{SUF}_34_cote_a_cote.png")
CADRES = {"haut": (230, 250, 580, 500), "milieu": (250, 560, 580, 800), "bas": (330, 780, 600, 1000)}
for nom, (x0, y0, x1, y1) in CADRES.items():
    z = [titre(im.crop((x0, y0, x1, y1)).resize(((x1 - x0) * 3, (y1 - y0) * 3), Image.LANCZOS), t)
         for im, t in ((ref_h, "image"), (a, f"A {SUF}"))]
    planche(z).save(C / f"etape2{SUF}_zoom_{nom}.png")
print("ok")
