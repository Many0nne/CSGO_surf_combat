# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Reprise 16 bis (#694) : planches etape1r14_* : haut de lame entier (face, avec le bord gauche prolongé derrière le
# manche, et 3/4) V2 | V3 | V4 | V5 ; coin haut droit ×3 en 3/4 image | V2 | V3 | V4 | V5 ; Cycles C2 en 3/4 et haut ×3.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
REL = json.loads((C / "releve.json").read_text(encoding="utf-8"))
rp = REL["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H0 = ref.size
H = int(rp["y_top"] + L / rp["s"] + 40)
V = [("V2", "V2 (0,045)"), ("V3", "V3 (0,061)"), ("V4", "V4 (0,08)"), ("V5", "V5 (0,10)")]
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


# Cette méthode permet de recadrer et d'agrandir une zone.
def zoom(im, box, k):
    return im.crop(box).resize(((box[2] - box[0]) * k, (box[3] - box[1]) * k), Image.LANCZOS)


ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
# 1. haut de lame entier, de face : trait fin prolongeant le bord gauche (corne) derrière le manche.
# Le bord gauche est relevé sur le rendu : silhouette haute de la lame à gauche du manche (colonnes 350 à 420 px).
fbox = (230, 200, 760, 430)
faces = []
for v, t in V:
    im = Image.open(C / f"etape1r14_{v}_face.png").convert("RGBA")
    a = np.asarray(im)
    fond = a[5, 5, :3].astype(int)
    lame = np.abs(a[..., :3].astype(int) - fond).sum(axis=2) > 25
    xs = np.arange(398, 413)  # juste à gauche de la bague : tangente du bord de la corne à son arrivée au manche
    ys = np.array([np.argmax(lame[150:500, x]) + 150 for x in xs])
    c = np.polyfit(xs, ys, 1)
    rgb = im.convert("RGB")
    d = ImageDraw.Draw(rgb)
    for x in range(330, 760, 6):  # pointillé fin
        d.line([(x, np.polyval(c, x)), (x + 3, np.polyval(c, x + 3))], fill=(255, 210, 0), width=1)
    faces.append(titre(zoom(rgb, fbox, 2), "face " + t))
planche(faces).save(C / "etape1r14_haut_face.png")
b34 = (230, 220, 650, 440)
planche([titre(zoom(recale(C / f"etape1r14_{v}_wb34.png"), b34, 2), "3/4 " + t) for v, t in V]).save(
    C / "etape1r14_haut_34.png")
# 2. coin haut droit ×3 en 3/4
cb = (440, 300, 640, 450)
planche([titre(zoom(ref_h, cb, 3), "image")] + [titre(zoom(recale(C / f"etape1r14_{v}_wb34.png"), cb, 3), t)
                                              for v, t in V]).save(C / "etape1r14_coin_34_x3.png")
# 3. Cycles C2
cy = {v: recale(C / f"etape1r14_{v}_C2_34.png") for v, _ in V}
planche([titre(ref_h, "image")] + [titre(cy[v], t + " C2") for v, t in V]).save(C / "etape1r14_C2_34.png")
hb = (230, 250, 640, 480)
planche([titre(zoom(ref_h, hb, 3), "image")] + [titre(zoom(cy[v], hb, 3), t) for v, t in V]).save(
    C / "etape1r14_C2_haut_x3.png")
print("ok")

# contrôle : chaque colonne Cycles de la planche haut ×3 comparée au même recadrage de son rendu brut recalé
plan = np.asarray(Image.open(C / "etape1r14_C2_haut_x3.png").convert("RGB")).astype(float)
for i, (v, _) in enumerate(V):
    ref_col = np.asarray(zoom(cy[v], hb, 3)).astype(float)
    w = ref_col.shape[1]
    x0_ = (i + 1) * (w + 10)
    col = plan[46:, x0_:x0_ + w]
    ecarts = {u: round(float(np.abs(col - np.asarray(zoom(cy[u], hb, 3)).astype(float)[46:]).mean()), 2) for u, _ in V}
    print("COLONNE", v, "écart à chaque rendu brut :", ecarts)
