# /// script
# dependencies = ["numpy"]
# ///
# Jonction (#694), étape 2 reprise 4 : brins (copie de jonction3_brins.py, départs au bout de la langue)
# Jonction (#694), étape 2 reprise 3 : brins de la dispersion sur la bande (second objet, Racines). Chacun part sur la
# face, du haut de l'élément de chair (nœud, bords de F1, arcades), passe la lèvre du bas de la bande et s'enroule en
# biais vers la droite en montant ; largeur et relief décroissent jusqu'à une pointe affleurante. Deux d'entre eux font
# le tour jusqu'au dos. Aucun brin au-dessus de PriseBasse.
#   uv run jonction3_brins.py   → jonction/J3/brins.json (sommets, rayons Skin, enfoncement, arêtes)
import json
import math
from pathlib import Path

import numpy as np

ICI = Path(__file__).parent
D = ICI / "jonction" / "J4"
M = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))
XS, ZT = np.array(M["haut_lame"]["X"]), np.array(M["haut_lame"]["Z"])
Z_PB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["empties"]["PriseBasse"]["loc"][2]
R_B = 0.168  # rayon de la bande


# Cette méthode permet de donner le haut de la lame à l'abscisse X.
def ztop(x):
    return float(np.interp(x, XS, ZT))


# face avant de la lame (Y min) sur une grille fine près du manche, biseau du haut compris
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
GX, GZ = np.arange(-0.35, 0.35, 0.004), np.arange(-0.25, 0.25, 0.004)
FAV = np.full((len(GZ), len(GX)), np.inf)
for t in SUP["Lame_f"]:
    q = SUP["Lame_v"][t]
    i0, i1 = np.searchsorted(GX, q[:, 0].min()), np.searchsorted(GX, q[:, 0].max(), "right")
    j0, j1 = np.searchsorted(GZ, q[:, 2].min()), np.searchsorted(GZ, q[:, 2].max(), "right")
    if i1 <= i0 or j1 <= j0:
        continue
    xx, zz = np.meshgrid(GX[i0:i1], GZ[j0:j1])
    a, b, c = q[:, [0, 2]]
    den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
    if abs(den) < 1e-12:
        continue
    l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
    l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
    ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (1 - l1 - l2 >= -1e-6)
    y = l1 * q[0, 1] + l2 * q[1, 1] + (1 - l1 - l2) * q[2, 1]
    sub = FAV[j0:j1, i0:i1]
    sub[ins] = np.minimum(sub[ins], y[ins])


# Cette méthode permet de donner Y de la face avant de la lame en (X, Z) (−0,10 hors carte).
def face_y(x, z):
    i, j = int(round((x - GX[0]) / 0.004)), int(round((z - GZ[0]) / 0.004))
    v = FAV[min(max(j, 0), len(GZ) - 1), min(max(i, 0), len(GX) - 1)]
    return float(v) if np.isfinite(v) else -0.10


# brins : départ sur la face (X, Z) dans le haut de l'élément de chair, puis sur la bande (angle de départ, longueur,
# angle de l'hélice sur l'axe au début et à la fin), largeur au départ ; le relief suit 0,5 × la largeur (≤ 0,02)
# reprise 4 : départs au bout de la langue (pied du manche, Z ≈ 0), dans son prolongement ; longueurs et angles
# inégaux ; B1 se dédouble à mi-hauteur (B1b) ; B2 et B4 font le tour vers le dos
BRINS = {
    "B1 centre": ((0.000, -0.035), 4, 0.40, 12, 24, 0.058),
    "B2 droite, fait le tour": ((0.085, -0.040), 30, 0.62, 38, 45, 0.052),
    "B3 gauche court": ((-0.060, -0.040), -18, 0.17, -10, -22, 0.048),
    "B4 bord gauche, fait le tour": ((-0.100, -0.050), -40, 0.58, -36, -45, 0.046),  # s'enroule vers la gauche
}
DEDOUBLE = {"B1 centre": (0.45, 38, 0.18)}
DEDOUBLE_FR = {k: v[0] for k, v in DEDOUBLE.items()}  # brin : (fraction où il se dédouble, angle de la branche, longueur)
V, R, H, E = [], [], [], []
info = {}
for nom, ((x0, z0), th0, lg, a0, a1, w0) in BRINS.items():
    pts = []
    # sur la face : du départ jusque sous la lèvre de la bande (sur la chair, même largeur)
    zl = ztop(x0) + 0.008
    yb = -math.sqrt(max(R_B ** 2 - x0 ** 2, 0))
    for z in np.linspace(z0, zl, 10):
        # posé sur la langue (face de la lame moins son relief, environ 0,03), qui monte en pente douce sur la lèvre de
        # la bande : pas de coude
        k_ = (z - z0) / max(zl - z0, 1e-6)
        k_ = k_ * k_ * (3 - 2 * k_)
        y = (face_y(x0, z) - 0.03) * (1 - k_) + yb * k_
        pts.append(((x0, y, z), w0, min(0.02, 0.5 * w0), "face"))
    # sur la bande : hélice
    n = 40
    th, z = math.radians(th0), zl
    for i in range(1, n + 1):
        t = i / n
        al = math.radians(a0 + (a1 - a0) * t)
        ds = lg / n
        th += ds * math.sin(al) / R_B
        z += ds * math.cos(al)
        w = w0 * (1 - 0.7 * t ** 1.2)
        h = min(0.02, 0.5 * w0) * (1 - t ** 1.5) + 0.001
        pts.append(((R_B * math.sin(th), -R_B * math.cos(th), z), w, h, "bande"))
    if nom in DEDOUBLE:
        fr, ang, lg2 = DEDOUBLE[nom]
        k0 = 10 + int(fr * n) - 1
        (px, py, pz), wk, hk, _ = pts[k0]
        thb = math.atan2(px, -py)
        zb = pz
        fille = [pts[k0]]
        for i in range(1, 21):
            t = i / 20
            thb += (lg2 / 20) * math.sin(math.radians(ang)) / R_B
            zb += (lg2 / 20) * math.cos(math.radians(ang))
            fille.append(((R_B * math.sin(thb), -R_B * math.cos(thb), zb), 0.7 * wk * (1 - 0.7 * t), 0.7 * hk * (1 - t) + 0.001,
                          "bande"))
        DEDOUBLE[nom] = fille
    i0 = len(V)
    for (p, w, h, ou) in pts:
        V.append(list(p))
        R.append(w / 2)
        H.append(h)
    E += [[i0 + k, i0 + k + 1] for k in range(len(pts) - 1)]
    if isinstance(DEDOUBLE.get(nom), list):  # la branche fille, chaînée au point de départ sur la mère
        fille = DEDOUBLE[nom]
        j0 = i0 + 10 + int(DEDOUBLE_FR[nom] * n) - 1
        prev = j0
        for (p, w, h, ou) in fille[1:]:
            V.append(list(p))
            R.append(w / 2)
            H.append(h)
            E.append([prev, len(V) - 1])
            prev = len(V) - 1
    info[nom] = {"pointe_Z": round(pts[-1][0][2], 3), "largeur_depart": w0, "relief_depart": round(min(0.02, 0.5 * w0), 3),
                 "tour_deg": round(math.degrees(th) - th0, 1)}
out = {"V": V, "R": R, "H": H, "E": E, "info": info}
(D / "brins.json").write_text(json.dumps(out), encoding="utf-8")
print("BRINS", info, "plus haut", max(v["pointe_Z"] for v in info.values()), "PriseBasse", round(Z_PB, 3))
