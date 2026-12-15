# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Étape 2, reprise 12 (#694) : planche image | r11 | A | B | C en 3/4 recalé (lettres lisibles), et gros plans ×3 haut,
# milieu, bas avec les mêmes 5 colonnes. Lit controle/etape2r12_<v>_34.png.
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
    F = ImageFont.truetype("arialbd.ttf", 34)
except OSError:
    F = ImageFont.load_default()
import os  # noqa: E402

COLS = [("image", None), ("r11 (avant)", "r11"), ("A  mélange", "A"), ("B  poli sali", "B"), ("C  les deux", "C")]
PREFIXE = os.environ.get("MIASMA_PLANCHE", "etape2r12")
if PREFIXE == "etape2r13":
    COLS = [("image", None), ("C (avant)", "C"), ("C1  médiane 55", "C1"), ("C2  médiane 65", "C2")]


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


# Cette méthode permet de poser un titre en gros caractères sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 46], fill=(0, 0, 0))
    d.text((10, 4), t, fill=(255, 230, 0), font=F)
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
ims = [ref_h if v is None else recale(C / f"etape2r12_{v}_34.png") for _, v in COLS]
planche([titre(im, t) for im, (t, _) in zip(ims, COLS)]).save(C / f"{PREFIXE}_34_planche.png")
CADRES = {"haut": (230, 250, 580, 500), "milieu": (250, 560, 580, 800), "bas": (330, 780, 600, 1000)}
for nom, (x0, y0, x1, y1) in CADRES.items():
    z = [titre(im.crop((x0, y0, x1, y1)).resize(((x1 - x0) * 3, (y1 - y0) * 3), Image.LANCZOS), t)
         for im, (t, _) in zip(ims, COLS)]
    planche(z).save(C / f"{PREFIXE}_zoom_{nom}.png")
print("ok")
