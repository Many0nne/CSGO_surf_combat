# /// script
# dependencies = ["numpy", "pillow", "scikit-image"]
# ///
# Reprise 13 (#694) : forme nue, coin haut droit avant/après (vue de face et 3/4 Workbench), référence au même cadrage,
# contours du 3/4 recalé (avant, après) et silhouette de l'image superposés. Sorties controle/etape1r10_*.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage import measure

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H0 = ref.size
H = int(rp["y_top"] + L / rp["s"] + 40)
m_img = np.load(C / "masque_redresse.npy")
try:
    F = ImageFont.truetype("arialbd.ttf", 30)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image ; renvoie RVB et alpha.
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
    a = Image.new("L", (W, H), 0)
    a.paste(rs.getchannel("A"), (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k)))
    return fond.convert("RGB"), np.asarray(a) > 127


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


K = 3
ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
# 3/4 Workbench avant / après
av, m_av = recale(C / "r13_avant_wb34.png")
ap, m_ap = recale(C / "etape1_rendu_34.png")
x0, y0, x1, y1 = 440, 290, 640, 460
z = [titre(im.crop((x0, y0, x1, y1)).resize(((x1 - x0) * K, (y1 - y0) * K), Image.LANCZOS), t)
     for im, t in ((ref_h, "image"), (av, "avant (pan 45°)"), (ap, "après (pointe)"))]
planche(z).save(C / "etape1r10_coin_34_x3.png")
# vue de face avant / après (même grille de pixels que l'image en hauteur ; largeur élargie ×1,19 à droite)
fa, fp = Image.open(C / "r13_avant_face.png").convert("RGB"), Image.open(C / "etape1_rendu_face.png").convert("RGB")
fx0, fy0, fx1, fy1 = 440, 290, 720, 460
z = [titre(im.crop((fx0, fy0, fx1, fy1)).resize(((fx1 - fx0) * K, (fy1 - fy0) * K), Image.LANCZOS), t)
     for im, t in ((fa, "face avant"), (fp, "face après"))]
planche(z).save(C / "etape1r10_coin_face_x3.png")
# contours superposés sur l'image (3/4 recalé)
big = ref_h.crop((x0, y0, x1, y1)).resize(((x1 - x0) * K, (y1 - y0) * K), Image.LANCZOS)
d = ImageDraw.Draw(big)
for msk, col, w in ((np.pad(m_img, ((0, H - H0), (0, 0))), (255, 230, 0), 3), (m_av, (80, 160, 255), 2),
                    (m_ap, (255, 50, 50), 3)):
    sub = msk[y0:y1, x0:x1].astype(float)
    for cc in measure.find_contours(sub, 0.5):
        if len(cc) > 30:
            d.line([(q[1] * K, q[0] * K) for q in cc], fill=col, width=w)
d.text((10, (y1 - y0) * K - 40), "jaune : image   bleu : avant   rouge : après", fill=(255, 255, 255), font=F)
big.save(C / "etape1r10_coin_contours_x3.png")
# écart de la pointe : point le plus à droite de la silhouette au-dessus de y 400
for nom, msk in (("image", m_img), ("après", m_ap)):
    ys, xs = np.nonzero(msk[300:400, 440:700])
    i = int(np.argmax(xs))
    print(nom, "pointe (px)", int(xs[i] + 440), int(ys[i] + 300))
