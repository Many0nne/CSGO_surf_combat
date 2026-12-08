# /// script
# dependencies = ["numpy", "pillow", "scikit-image"]
# ///
# Étape 1, reprise 6 (#694) : contrôle de la lame propre en 3/4 recalé (matière A) contre l'image.
# - contours du rendu (rouge) et de la silhouette de l'image (jaune) sur l'image ×2 ;
# - écarts des bords gauche et droit par tranche de 100 px (image redressée) ;
# - coupes horizontales de la lame (à l'œil, à mi-bas) avec la poignée (Ø) à côté, à la même échelle.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage import measure

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
MESH = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H = ref.size
m_img = np.load(C / "masque_redresse.npy")
try:
    F = ImageFont.truetype("arial.ttf", 22)
except OSError:
    F = ImageFont.load_default()

# recalage du rendu (alpha) : même hauteur d'arme, pommeau sur l'axe
r = Image.open(C / "etape2_A_34.png").convert("RGBA")
al = np.asarray(r)[..., 3] > 127
ys, xs = np.nonzero(al)
rt, rb = ys.min(), ys.max()
k = (rp["y_bot"] - rp["y_top"]) / (rb - rt)
cx = xs[ys < rt + 12].mean()
off = (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k))
rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
fond = Image.new("RGBA", (W, H), (10, 10, 12, 255))
fond.alpha_composite(rs, off)
rec = fond.convert("RGB")
a_rs = Image.new("L", (W, H), 0)
a_rs.paste(rs.getchannel("A"), off)
m_r = np.asarray(a_rs) > 127
# le globe fantôme dépasse de la face : on le retire du contrôle de silhouette (bords seulement)

# écarts par tranche (lame seulement : y > jonction + 10)
lignes = []
for y0 in range(300, 1000, 100):
    eg, ed = [], []
    for y in range(max(y0, int(rp["y_jonction"]) + 10), min(y0 + 100, 985)):
        if m_img[y].any() and m_r[y].any():
            eg.append(np.nonzero(m_r[y])[0].min() - np.nonzero(m_img[y])[0].min())
            ed.append(np.nonzero(m_r[y])[0].max() - np.nonzero(m_img[y])[0].max())
    if eg:
        lignes.append((y0, float(np.median(eg)), float(np.max(np.abs(eg))), float(np.median(ed)),
                       float(np.max(np.abs(ed)))))
print("tranche y | gauche médiane, max |écart| | droite médiane, max |écart|  (px ; + = rendu à droite)")
for row in lignes:
    print("%4d-%4d | %+5.1f  %4.1f | %+5.1f  %4.1f" % (row[0], row[0] + 99, *row[1:]))
iou = float((m_r & m_img).sum() / (m_r | m_img).sum())
print("IoU 3/4 recalé", round(iou, 3))

# contours sur l'image ×2
K = 2
big = ref.resize((W * K, H * K), Image.LANCZOS)
d = ImageDraw.Draw(big)
for msk, col, w in ((m_img, (255, 230, 0), 2), (m_r, (255, 50, 50), 3)):
    for cc in measure.find_contours(msk.astype(float), 0.5):
        if len(cc) > 150:
            d.line([(q[1] * K, q[0] * K) for q in cc], fill=col, width=w)
d.text((20, 20), "jaune : silhouette de l'image ; rouge : lame rendue en 3/4 recalé", fill=(255, 255, 255), font=F)
for i, row in enumerate(lignes):
    d.text((20, 60 + 28 * i), "y %d-%d : gauche %+.0f px (max %.0f), droite %+.0f px (max %.0f)" % (
        row[0], row[0] + 99, row[1], row[2], row[3], row[4]), fill=(255, 255, 255), font=F)
big.save(C / "etape1r6_contours_x2.png")
big.crop((150 * K, 200 * K, 520 * K, 1000 * K)).save(C / "etape1r6_contours_gauche_x2.png")

# planche image | 3/4 recalé
pl = Image.new("RGB", (2 * W + 8, H), (30, 30, 30))
pl.paste(ref, (0, 0))
pl.paste(rec, (W + 8, 0))
ImageDraw.Draw(pl).text((W + 16, 8), "lame propre, matière A, 3/4 recalé", fill=(255, 255, 255), font=F)
pl.save(C / "etape1r6_34_cote_a_cote.png")

# coupes horizontales (X, épaisseur) avec la poignée
info = MESH["info"]
r_poignee = 0.33 / 2
EC = 260  # px par stud
im = Image.new("RGB", (1500, 620), (20, 20, 22))
d = ImageDraw.Draw(im)
for k_, (nom, cle) in enumerate((("à la hauteur de l'œil", "oeil"), ("à mi-bas", "mi_bas"))):
    pts, Z = info["profils"][cle]
    y0 = 170 + k_ * 280
    x0 = 80
    X0 = pts[0][0]
    haut = [(x0 + (X - X0) * EC, y0 - t / 2 * EC) for X, t in pts]
    bas = [(x0 + (X - X0) * EC, y0 + t / 2 * EC) for X, t in pts]
    d.polygon(haut + bas[::-1], fill=(120, 120, 125), outline=(230, 230, 230))
    d.text((x0, y0 - 120), "coupe %s (Z = %.2f) : largeur %.2f, épaisseur centre %.2f, fil %.2f" % (
        nom, Z, pts[3][0] - pts[0][0], pts[1][1], pts[0][1]), fill=(255, 255, 255), font=F)
    cxp = x0 + (pts[3][0] - X0) * EC + 140
    d.ellipse([cxp - r_poignee * EC, y0 - r_poignee * EC, cxp + r_poignee * EC, y0 + r_poignee * EC],
              fill=(90, 60, 40), outline=(230, 230, 230))
    d.text((cxp - 60, y0 + 60), "poignée Ø 0,33", fill=(255, 255, 255), font=F)
im.save(C / "etape1r6_coupes.png")
