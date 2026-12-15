# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 3, arrêt A : tracé en formes pleines de l'élément continu de l'image, de la pointe
# haute de la paupière jusqu'aux pointes sur le bandage (tige, dédoublement autour de F1, nœud, branches, brins), et
# courbe de largeur relevée sur l'image. Aucun volume.
# Relevés à l'œil sur l'image redressée agrandie ×7 / ×8 (bords = sillons sombres de part et d'autre du cordon),
# précision ±2 px (±0,014 stud). Repère : image redressée (controle/reference_redressee.png), axe du manche vertical.
#   uv run jonction2r3a_trace.py
# Sorties : controle/jonction2r3a_trace.png (×3 et redressée), controle/jonction2r3a_largeurs.png (courbe),
#           controle/jonction2r3a_largeurs.json.
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
RP = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
S, YJ = RP["s"], RP["y_jonction"]
BRIEFS = ICI.parents[3] / ".briefs" if (ICI.parents[3] / ".briefs").exists() else ICI.parents[4] / ".briefs"
TH = math.radians(RP["angle_deg"])
try:
    F = ImageFont.truetype("arialbd.ttf", 18)
    FP = ImageFont.truetype("arial.ttf", 15)
except OSError:
    F = FP = ImageFont.load_default()

Y_POINTE = 412.0  # pointe haute de la paupière (fin du liseré) sur l'image redressée
# éléments : (x, y, largeur) en px de l'image redressée, du départ vers la pointe
ELEMENTS = {
    "paupiere (pointe)": ("paupiere", [(424.0, 446, 15.0), (432.0, 428, 14.0), (440.0, 416, 13.6), (443.0, 412, 13.6),
                                       (446.0, 416, 13.6), (455.0, 428, 14.0), (463.0, 446, 15.0)]),
    "tige": ("tige", [(443.0, 412, 13.6), (443.5, 405, 10.0), (443.5, 398, 10.0), (443.5, 391, 10.7), (443.5, 383, 11.5),
                      (444.0, 376, 12.0), (444.0, 369, 12.8), (443.8, 362, 13.7), (443.5, 355, 12.9)]),
    "F1 bord gauche": ("bord", [(443.5, 355, 6.0), (436.0, 350, 6.0), (431.0, 341, 5.7), (430.5, 331, 5.7),
                                (433.0, 322, 5.0), (440.0, 318, 7.0)]),
    "F1 bord droit": ("bord", [(443.5, 355, 5.0), (452.0, 350, 4.5), (456.0, 341, 4.0), (456.5, 331, 4.0),
                               (453.0, 322, 4.0), (447.0, 318, 6.0)]),
    "griffe haute": ("branche", [(434.0, 318, 7.5), (420.0, 309, 7.0), (401.0, 303, 6.5), (378.0, 303.6, 5.0),
                                 (368.0, 304.5, 3.5), (363.8, 306, 2.0), (362.0, 309, 1.0)]),
    "griffe basse": ("branche", [(418.0, 316, 8.0), (399.0, 318, 7.5), (386.0, 328, 6.0), (379.0, 336, 4.0),
                                 (374.0, 342.3, 1.5)]),
    "empattement": ("branche", [(451.0, 318, 9.0), (462.0, 320, 9.0), (467.0, 330, 7.5), (470.5, 338, 6.0),
                                (476.0, 346, 4.0), (482.2, 353.4, 1.5)]),
    "brin central (L1)": ("brin", [(442.0, 318, 6.0), (442.0, 305, 5.0), (441.5, 290, 4.5), (442.0, 276, 3.5),
                                   (445.0, 266, 2.5), (447.6, 262, 1.0)]),
    "brin droit (L2)": ("brin", [(449.0, 318, 5.0), (452.0, 305, 4.5), (455.0, 290, 4.0), (457.0, 275, 3.0),
                                 (458.4, 259, 1.0)]),
    "brin gauche (L3)": ("brin", [(437.0, 318, 5.0), (436.0, 305, 4.0), (437.0, 290, 3.0), (438.5, 274.4, 1.0)]),
    "brin bord gauche (L4)": ("brin", [(432.0, 316, 5.0), (424.0, 300, 4.0), (418.0, 292, 3.0), (413.4, 283.9, 1.0)]),
}
NOEUD = (442.0, 318.0, 15.7)  # nœud au-dessus de F1, où les deux bords se rejoignent et d'où partent branches et brins
FENETRES = {"F1": (443.5, 336.0, 20.0, 26.0), "F2": (429.0, 306.0, 5.0, 9.0), "F3": (447.5, 291.5, 3.5, 15.0)}
COUL = {"paupiere": (230, 120, 140), "tige": (255, 120, 0), "bord": (255, 190, 0), "branche": (255, 235, 60),
        "brin": (0, 220, 255)}


# Cette méthode permet de passer de l'image redressée à la référence brute (rotation inverse de releve.py).
def red2raw(p):
    x, y = p[0] - 432.0, p[1] - 576.0
    return (432.0 + x * math.cos(TH) + y * math.sin(TH), 576.0 - x * math.sin(TH) + y * math.cos(TH))


# Cette méthode permet de dessiner un élément en forme pleine (trapèzes entre points successifs, disques aux points).
def dessine(d, pts, coul, proj, k):
    for (x0, y0, w0), (x1, y1, w1) in zip(pts[:-1], pts[1:]):
        a, b = np.array(proj((x0, y0))), np.array(proj((x1, y1)))
        t = b - a
        n = np.array([-t[1], t[0]]) / (np.linalg.norm(t) + 1e-9)
        d.polygon([tuple(a + n * w0 * k / 2), tuple(b + n * w1 * k / 2), tuple(b - n * w1 * k / 2),
                   tuple(a - n * w0 * k / 2)], fill=coul)
    for x, y, w in pts:
        c = proj((x, y))
        d.ellipse([c[0] - w * k / 2, c[1] - w * k / 2, c[0] + w * k / 2, c[1] + w * k / 2], fill=coul)


# Cette méthode permet de poser le tracé (calque semi-transparent) sur une image via une projection et une échelle.
def calque(taille, proj, k, alpha=150):
    cq = Image.new("RGBA", taille, (0, 0, 0, 0))
    d = ImageDraw.Draw(cq)
    for nom, (typ, pts) in ELEMENTS.items():
        dessine(d, pts, COUL[typ] + (alpha,), proj, k)
    c = proj(NOEUD[:2])
    r = NOEUD[2] * k / 2
    d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], fill=COUL["tige"] + (alpha,))
    for nom, (x, y, w, h) in FENETRES.items():
        c = proj((x, y))
        d.ellipse([c[0] - w * k / 2, c[1] - h * k / 2, c[0] + w * k / 2, c[1] + h * k / 2], fill=(40, 0, 70, 230))
    return cq


# Cette méthode permet d'assembler des images côte à côte à la même hauteur.
def cote(ims, h):
    ims = [i.resize((round(i.width * h / i.height), h), Image.LANCZOS) for i in ims]
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), h), (30, 30, 30))
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + 10
    return out


# Cette méthode permet de poser un titre.
def titre(im, t):
    im = im.convert("RGB")
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 30], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 230, 0), font=F)
    return im


# 1. tracé sur la référence redressée (zone œil → manche, ×4) et sur le recadrage ×3
red = Image.open(C / "reference_redressee.png").convert("RGBA")
Z0 = (350, 230, 520, 470)
k4 = 4
zr = red.crop(Z0).resize(((Z0[2] - Z0[0]) * k4, (Z0[3] - Z0[1]) * k4), Image.LANCZOS)
pz = lambda p: ((p[0] - Z0[0]) * k4, (p[1] - Z0[1]) * k4)  # noqa: E731
zs = zr.copy()
zs.alpha_composite(calque(zr.size, pz, k4, 130))
pleine = Image.new("RGBA", zr.size, (235, 235, 235, 255))
pleine.alpha_composite(zr.point(lambda v: v // 4 + 40))
pleine.alpha_composite(calque(zr.size, pz, k4, 255))
d = ImageDraw.Draw(zs)
for nom, (typ, pts) in ELEMENTS.items():
    x, y, w = pts[-1]
    d.text(pz((x + 2, y - 4)), nom.split(" (")[0], fill=(255, 255, 255), font=FP)
x3 = Image.open(BRIEFS / "miasma-ref-jonction-x3.png").convert("RGBA")
p3 = lambda p: ((red2raw(p)[0] - 230) * 3, (red2raw(p)[1] - 20) * 3)  # noqa: E731
x3s = x3.copy()
x3s.alpha_composite(calque(x3.size, p3, 3, 130))
cote([titre(zr, "image redressee x4 (oeil -> manche)"), titre(zs, "trace superpose"), titre(pleine, "formes pleines"),
      titre(x3s, "recadrage x3 + trace")], 1100).save(C / "jonction2r3a_trace.png")

# 2. largeurs (studs) : tige tous les 0,05 depuis la pointe de la paupière, bords de F1, nœud, branches et brins
st = lambda px: round(px * S, 3)  # noqa: E731
tige = ELEMENTS["tige"][1]
ys, ws = np.array([p[1] for p in tige]), np.array([p[2] for p in tige])
dist = np.arange(0, (Y_POINTE - 355) * S + 1e-9, 0.05)
tige_w = [{"distance": round(float(t), 2), "Z": round(float((YJ - (Y_POINTE - t / S)) * S), 3),
           "largeur": st(float(np.interp(Y_POINTE - t / S, ys[::-1], ws[::-1])))} for t in dist]
bords = {}
for nom in ("F1 bord gauche", "F1 bord droit"):
    pts = ELEMENTS[nom][1]
    bords[nom] = {"largeurs": [st(w) for x, y, w in pts[1:-1]], "distance_depart_fin": [round((Y_POINTE - pts[1][1]) * S, 2),
                                                                                       round((Y_POINTE - pts[-2][1]) * S, 2)]}
branches = {}
for nom, (typ, pts) in ELEMENTS.items():
    if typ not in ("branche", "brin"):
        continue
    P = np.array(pts)
    seg = np.hypot(np.diff(P[:, 0]), np.diff(P[:, 1]))
    s = np.r_[0, np.cumsum(seg)]
    mid = float(np.interp(s[-1] / 2, s, P[:, 2]))
    branches[nom] = {"type": typ, "naissance": st(P[0, 2]), "mi_longueur": st(mid), "longueur": st(s[-1]),
                     "pointe_Z": round(float((YJ - P[-1, 1]) * S), 3)}
res = {"pointe_paupiere_Z": round((YJ - Y_POINTE) * S, 3), "longueur_couloir_pointe_jonction": round((Y_POINTE - YJ) * S, 3),
       "liseré_image_cotes": [0.11, 0.175], "tige": tige_w, "bords_F1": bords, "noeud_au_dessus_de_F1": st(NOEUD[2]),
       "noeud_Z": round((YJ - NOEUD[1]) * S, 3), "F1_interieur_largeur_hauteur": [st(FENETRES["F1"][2]), st(FENETRES["F1"][3])],
       "branches_et_brins": branches}
(C / "jonction2r3a_largeurs.json").write_text(json.dumps(res, indent=1, ensure_ascii=False), encoding="utf-8")

# 3. courbe : largeur (studs) en fonction de la distance depuis la pointe de la paupière (studs), le long du chemin
W, H = 1100, 620
g = Image.new("RGB", (W, H), (250, 250, 250))
d = ImageDraw.Draw(g)
ox, oy, kx, ky = 80, 560, 1000 / 1.15, 500 / 0.20
X = lambda t: ox + t * kx  # noqa: E731
Y = lambda w: oy - w * ky  # noqa: E731
d.rectangle([X(0), Y(0.175), X(1.12), Y(0.11)], fill=(250, 215, 225))
d.text((X(0.80), Y(0.175) + 4), "lisere de la paupiere sur l'image (cotes) 0,11-0,175", fill=(150, 60, 80), font=FP)
for v in np.arange(0, 0.21, 0.05):
    d.line([X(0), Y(v), X(1.12), Y(v)], fill=(210, 210, 210))
    d.text((10, Y(v) - 8), f"{v:.2f}", fill=(60, 60, 60), font=FP)
for t in np.arange(0, 1.15, 0.1):
    d.line([X(t), Y(0), X(t), Y(0.2)], fill=(225, 225, 225))
    d.text((X(t) - 10, oy + 8), f"{t:.1f}", fill=(60, 60, 60), font=FP)
d.text((X(0.3), oy + 30), "distance depuis la pointe de la paupiere, le long du chemin (stud)", fill=(0, 0, 0), font=FP)


# Cette méthode permet de tracer un élément (largeur en fonction de la distance cumulée depuis la pointe de la paupière).
def serie(pts, t0, coul, epais=3):
    P = np.array(pts)
    s = t0 + np.r_[0, np.cumsum(np.hypot(np.diff(P[:, 0]), np.diff(P[:, 1])))] * S
    q = [(X(a), Y(w * S)) for a, w in zip(s, P[:, 2])]
    d.line(q, fill=coul, width=epais)
    for x, y in q:
        d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=coul)
    return s[-1]


t_t = serie(tige, 0.0, (230, 100, 0), 4)
t_b = serie(ELEMENTS["F1 bord gauche"][1], t_t, (220, 170, 0))
serie(ELEMENTS["F1 bord droit"][1], t_t, (200, 150, 0))
d.ellipse([X(t_b) - 7, Y(NOEUD[2] * S) - 7, X(t_b) + 7, Y(NOEUD[2] * S) + 7], outline=(230, 0, 0), width=3)
d.text((X(t_b) + 10, Y(NOEUD[2] * S) - 10), "noeud au-dessus de F1", fill=(200, 0, 0), font=FP)
for nom, (typ, pts) in ELEMENTS.items():
    if typ in ("branche", "brin"):
        fin = serie(pts, t_b, (160, 140, 0) if typ == "branche" else (0, 150, 200), 2)
        d.text((X(fin) + 4, Y(pts[-1][2] * S) - 16), nom.split(" (")[0], fill=(80, 80, 80), font=FP)
d.text((X(0.02), Y(0.115)), "tige", fill=(230, 100, 0), font=F)
d.text((X(t_t) + 0.0, Y(0.05)), "bords de F1", fill=(200, 150, 0), font=FP)
d.text((20, 10), "Largeur relevee sur l'image (stud, +-0,014) : tige, bords de F1, noeud, branches (jaune) et brins (bleu)",
       fill=(0, 0, 0), font=F)
g.save(C / "jonction2r3a_largeurs.png")
print(json.dumps(res, ensure_ascii=False))
