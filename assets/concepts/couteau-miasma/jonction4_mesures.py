# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 4 : mesures de la langue sur la carte de hauteur de la chair J4 (celle qui fait le
# maillage) : largeur totale (chair présente en travers) et relief au centre, de l'épaule au pied du manche, contrôle de
# monotonie ; part du couloir œil → manche couverte par la chair (J4 et J3) ; brins (construction).
#   uv run jonction4_mesures.py   → jonction/J4/mesures.json, controle/jonction4_courbes.png
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi

ICI = Path(__file__).parent
C = ICI / "controle"
D = ICI / "jonction" / "J4"
G, U0, V0 = 0.004, -1.30, -3.30
J = json.loads((D / "axes.json").read_text(encoding="utf-8"))
H4 = np.load(ICI / "chair" / "J4" / "hauteur.npy")
H3 = np.load(ICI / "chair" / "J3" / "hauteur.npy")
try:
    F = ImageFont.truetype("arialbd.ttf", 18)
    FP = ImageFont.truetype("arial.ttf", 14)
except OSError:
    F = FP = ImageFont.load_default()


# Cette méthode permet de lire la carte de hauteur en des points (u, v).
def lire(hm, u, v):
    return ndi.map_coordinates(hm, [(np.asarray(v) - V0) / G, (np.asarray(u) - U0) / G], order=1)


# Cette méthode permet de mesurer la langue tous les 0,02 le long de son axe : largeur où la chair est présente en
# travers (d'un bord à l'autre, sans sauter de trou), relief maximal au centre (±0,02), hors fente F1 pour le relief.
def langue(hm):
    P = np.array([p[:2] for p in J["elements"]["langue"]])
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]
    t = np.arange(0, s[-1] + 1e-9, 0.02)
    Q = np.c_[np.interp(t, s, P[:, 0]), np.interp(t, s, P[:, 1])]
    Tg = np.gradient(Q, axis=0)
    Tg /= np.linalg.norm(Tg, axis=1, keepdims=True)
    Nn = np.c_[-Tg[:, 1], Tg[:, 0]]
    lam = np.arange(-0.35, 0.3501, 0.002)
    w, h = [], []
    fu, fv, fa, fb = J["F1_fente"]
    for q, n in zip(Q, Nn):
        L = q[None] + lam[:, None] * n[None]
        prof = lire(hm, L[:, 0], L[:, 1])
        dans = prof > 0.0015
        c = len(lam) // 2
        # bords : premier point sans chair de part et d'autre, en traversant la fente F1 si on y est
        en_f1 = abs(q[1] - fv) < fb / 2
        g_, d_ = c, c
        while g_ > 0 and (dans[g_ - 1] or (en_f1 and abs(lam[g_ - 1]) < fa / 2 + 0.01)):
            g_ -= 1
        while d_ < len(lam) - 1 and (dans[d_ + 1] or (en_f1 and abs(lam[d_ + 1]) < fa / 2 + 0.01)):
            d_ += 1
        w.append((d_ - g_ + 1) * 0.002)
        h.append(float(prof[np.abs(lam) < 0.02].max()) if not en_f1 else float(prof[(np.abs(lam) < fa / 2 + 0.03)].max()))
    return t, np.array(w), np.array(h), Q


t, w, h, Q = langue(H4)
k0 = int(np.searchsorted(t, 0.06))  # les premiers 0,06 sont encore dans la paupière


# Cette méthode permet de donner la plus forte remontée relative le long d'une courbe (au plus bas déjà rencontré).
def remontee(a):
    a = np.maximum(a, 1e-6)
    return float(np.max(a / np.minimum.accumulate(a)) - 1)


mes = {"langue": {"distance": t.round(3).tolist(), "largeur": w.round(3).tolist(), "relief": np.round(h, 4).tolist(),
                  "largeur_depart_mi_pied": [round(float(w[k0]), 3), round(float(w[len(w) // 2]), 3), round(float(w[-1]), 3)],
                  "relief_depart_mi_pied": [round(float(h[k0]), 4), round(float(h[len(h) // 2]), 4), round(float(h[-1]), 4)],
                  "remontee_max_largeur": round(remontee(w[k0:]), 3), "remontee_max_relief": round(remontee(h[k0:]), 3)}}
mes["relief_au_pied_du_manche"] = round(float(h[-3:].max()), 4)


# Cette méthode permet de mesurer la part du couloir œil → manche couverte par la chair : de la pointe haute de la
# paupière (v 0,57) au haut de lame (v 1,40), à ±0,30 de l'axe de la langue.
def couverture(hm):
    vv = np.arange(0.57, 1.40, G)
    tot, occ = 0, 0
    for v in vv:
        uc = float(np.interp(v, [p[1] for p in J["elements"]["langue"]], [p[0] for p in J["elements"]["langue"]]))
        uu = np.arange(uc - 0.30, uc + 0.30, G)
        hv = lire(hm, uu, np.full(len(uu), v))
        tot += len(uu)
        occ += int((hv > 0.0015).sum())
    return round(occ / tot, 3)


mes["couverture_couloir"] = {"J4": couverture(H4), "J3": couverture(H3), "cible": [0.45, 0.60]}
BR = json.loads((D / "brins.json").read_text(encoding="utf-8"))
mes["brins"] = BR["info"]
mes["F1_fente"] = {"centre_uv": J["F1_fente"][:2], "largeur": J["F1_fente"][2], "hauteur": J["F1_fente"][3],
                   "bords": round((J["langue_largeur_a_F1"] - J["F1_fente"][2]) / 2, 3)}
(D / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")

# courbes : largeur et relief de la langue, cibles du relecteur (recalées) en cercles
W_, H_ = 1000, 640
g = Image.new("RGB", (W_, H_), (250, 250, 250))
d = ImageDraw.Draw(g)
ox, kx = 80, 860 / 1.0
X = lambda a: ox + a * kx  # noqa: E731
YW = lambda a: 300 - a * 520  # noqa: E731
YH = lambda a: 610 - a * 4000  # noqa: E731
d.text((20, 8), "Langue J4 : largeur (haut) et relief au centre (bas), de l'epaule au pied du manche (stud)", fill=(0, 0, 0), font=F)
for v in np.arange(0, 0.51, 0.1):
    d.line([X(0), YW(v), X(1.0), YW(v)], fill=(220, 220, 220))
    d.text((20, YW(v) - 8), f"{v:.1f}", fill=(80, 80, 80), font=FP)
for v in np.arange(0, 0.071, 0.01):
    d.line([X(0), YH(v), X(1.0), YH(v)], fill=(220, 220, 220))
    d.text((20, YH(v) - 8), f"{v:.2f}", fill=(80, 80, 80), font=FP)
for a in np.arange(0, 1.01, 0.1):
    d.text((X(a) - 10, 310), f"{a:.1f}", fill=(80, 80, 80), font=FP)
d.line([(X(a), YW(b)) for a, b in zip(t, w)], fill=(200, 60, 60), width=3)
d.line([(X(a), YH(b)) for a, b in zip(t, h)], fill=(200, 60, 60), width=3)
L_ = t[-1]
for fr, cw, ch in ((0.0, 0.50, 0.060), (0.5, 0.30, 0.042), (1.0, 0.18, 0.029)):
    d.ellipse([X(fr * L_) - 6, YW(cw) - 6, X(fr * L_) + 6, YW(cw) + 6], outline=(0, 0, 0), width=2)
    d.ellipse([X(fr * L_) - 6, YH(ch) - 6, X(fr * L_) + 6, YH(ch) + 6], outline=(0, 0, 0), width=2)
fu, fv, fa, fb = J["F1_fente"]
d.text((X(0.62), YW(0.45)), "cercles : cibles du relecteur ; F1 traversee comme de la chair", fill=(60, 60, 60), font=FP)
g.save(C / "jonction4_courbes.png")
print(json.dumps({k: v for k, v in mes.items() if k != "langue"}, ensure_ascii=False), json.dumps(
    {k: v for k, v in mes["langue"].items() if k not in ("distance", "largeur", "relief")}))
