# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Étape 1, reprise 6 (#694) : lame propre, sans cassure, affûtée sur les deux bords (retour de l'utilisateur).
# - Contour : bord gauche = courbe lissée tirée de la silhouette de l'image (le côté arrondi), haut = tracé relevé
#   (corne, coins rentrants, pan à 45°), bord droit = silhouette lissée, bas = coupe droite.
# - Section symétrique : 4 points par rangée horizontale (fil gauche, fin du biseau gauche, début du biseau droit,
#   fil droit) ; épaisseur T au centre (≤ Ø de la poignée), fil TF aux bords. Le haut de l'épaulement droit est carré.
# - Œil : plus d'alvéole ; demi-sphère (côté pupille) posée sur la face.
# Repère : X vers le fil droit, Z vers le pommeau, -Y = face de l'œil, plan médian Y = 0.
# Entrées : controle/releve.json, controle/masque_redresse.npy, forme_mesh.json (forme_geo.py).
# Sortie : forme_mesh.json complété ("lame_simple", globe demi-sphère, repères).
import json
import math
import os
from pathlib import Path

import numpy as np
from scipy.interpolate import UnivariateSpline
from scipy.ndimage import median_filter

ICI = Path(__file__).parent
REL = json.loads((ICI / "controle" / "releve.json").read_text(encoding="utf-8"))
MESH = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
RP, TR = REL["repere"], REL["traces_redresses"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
mask = np.load(ICI / "controle" / "masque_redresse.npy")
E = os.environ.get
KXG = float(E("MIASMA_KXG", "1.155"))  # élargissement du côté gauche (l'image est un 3/4 : cos 33,4° = 0,84)
KXD = float(E("MIASMA_KXD", "1.19"))  # élargissement du côté droit
T = 0.30  # épaisseur au centre (≤ Ø 0,33 de la poignée)
TF = 0.02  # épaisseur au fil
WG = float(E("MIASMA_WG", "0.34"))  # largeur du biseau gauche (perpendiculaire au bord)
WD = float(E("MIASMA_WD", "0.20"))  # largeur du biseau droit
R_GLOBE = 0.37

TIP, CORNE_MID, JG, JD = (289, 237), (343, 273), (398, 295), (472, 340)
A45, B45 = (574, 364.7), (592, 392)
BAS_D, BAS_G = (496, 966), (442, 981)  # coupe du bout (droite, gauche)


# Cette méthode permet de convertir un point de l'image redressée (px) en coordonnées de face (X, Z), studs.
def m(x, y):
    k = np.where(np.asarray(x) < XA, KXG, KXD)
    return (np.asarray(x, float) - XA) * k * S, (YJ - np.asarray(y, float)) * S


# ── bords en px, fonctions de y ──
ys_all = np.arange(H := mask.shape[0])
gauche = np.array([np.nonzero(mask[y])[0].min() if mask[y].any() else np.nan for y in ys_all], float)
droite = np.array([np.nonzero(mask[y])[0].max() if mask[y].any() else np.nan for y in ys_all], float)
# bord gauche : silhouette entre la corne et le bout, entailles gommées (médiane glissante) puis spline lissante
yg = np.arange(TIP[1] + 4, BAS_G[1] - 3)
xg = median_filter(gauche[yg], size=41, mode="nearest")
yg = np.r_[TIP[1], yg, BAS_G[1]]
xg = np.r_[TIP[0], xg, BAS_G[0]]
w_ = np.ones_like(yg, float)
w_[[0, -1]] = 30.0  # extrémités tenues
sp_g = UnivariateSpline(yg, xg, w=w_, s=len(yg) * 4.0)
# bord droit (fil) : silhouette lissée entre le pan à 45° et le bout
yd = np.arange(B45[1], BAS_D[1] + 1)
xd = median_filter(droite[yd], size=61, mode="nearest")
wd_ = np.ones_like(yd, float)
wd_[[0, -1]] = 30.0
xd[0], xd[-1] = B45[0], BAS_D[0]
sp_d = UnivariateSpline(yd, xd, w=wd_, s=len(yd) * 4.0)
HAUT = [TIP, CORNE_MID, JG, JD, A45, B45]


# Cette méthode permet de donner les bords gauche et droit (px) de la lame à la hauteur y (px).
def bords(y):
    xl = float(sp_g(y))
    if y <= B45[1]:
        xr = float(np.interp(y, [q[1] for q in HAUT], [q[0] for q in HAUT]))
    elif y <= BAS_D[1]:
        xr = float(sp_d(y))
    else:
        xr = float(np.interp(y, [BAS_D[1], BAS_G[1]], [BAS_D[0], BAS_G[0]]))
    return xl, max(xr, xl)


# Cette méthode permet de mélanger linéairement deux valeurs selon y entre y0 et y1 (rampe).
def rampe(y, y0, y1, a, b):
    u = min(max((y - y0) / (y1 - y0), 0.0), 1.0)
    return a + (b - a) * u


rows = np.r_[np.linspace(TIP[1] + 0.5, B45[1], 40), np.linspace(B45[1] + 6, BAS_D[1], 90),
             np.linspace(BAS_D[1] + 1.5, BAS_G[1] - 0.5, 6)]
prof = []  # par rangée : [(X, t), ...] 4 points, Z
for y in rows:
    xl, xr = bords(y)
    dy = 3.0
    pente_g = (float(sp_g(y + dy)) - float(sp_g(y - dy))) / (2 * dy)
    pente_d = (bords(y + dy)[1] - bords(y - dy)[1]) / (2 * dy)
    (Xl, Z), (Xr, _) = m(xl, y), m(xr, y)
    larg = Xr - Xl
    # largeurs horizontales des biseaux (perpendiculaire / cos de l'angle du bord à la verticale)
    wg = WG * math.sqrt(1 + (pente_g * KXG) ** 2)
    if y < JG[1] - 5:  # corne : chanfrein du haut, la moitié de la largeur (triangle clair de l'image)
        wd, td = 0.5 * larg, TF
    else:
        wd = WD * math.sqrt(1 + (pente_d * KXD) ** 2)
        td = TF
        # haut de l'épaulement droit carré (pleine épaisseur), puis fil à partir du pan à 45° ; coupe du bout carrée
        carre = 1.0 - min(max((y - (A45[1] + 2)) / 28.0, 0.0), 1.0)
        carre = max(carre, 1.0 - min(max((JG[1] + 5 - y) / 10.0, 0.0), 1.0) if y < JG[1] + 5 else carre)
        carre = max(carre, rampe(y, BAS_D[1] - 12, BAS_D[1], 0.0, 1.0))
        wd, td = wd * (1 - carre), TF + (T - TF) * carre
    wg = min(wg, 0.45 * larg)
    wd = min(wd, 0.5 * larg)
    # épaisseur au centre : T, sauf là où la rangée est trop étroite (pointe de la corne, bout)
    tc = min(T, TF + (T - TF) * min(larg / (WG + WD), 1.0))
    prof.append(([(Xl, TF), (Xl + wg, tc), (Xr - wd, tc), (Xr, min(td, tc) if wd > 0 else tc)], float(Z)))

# ── maillage : face avant (-Y), face arrière (+Y) symétrique, flancs gauche/droit, bouchons haut/bas ──
n, c = len(prof), 4
V = []
for pts, Z in prof:
    for X, t in pts:
        V.append([X, -t / 2, Z])
for pts, Z in prof:
    for X, t in pts:
        V.append([X, t / 2, Z])


def F(i, j):
    return i * c + j


def B(i, j):
    return n * c + i * c + j


faces = []
for i in range(n - 1):
    for j in range(c - 1):
        faces.append([F(i, j), F(i + 1, j), F(i + 1, j + 1), F(i, j + 1)])
        faces.append([B(i, j), B(i, j + 1), B(i + 1, j + 1), B(i + 1, j)])
    faces.append([F(i, 0), B(i, 0), B(i + 1, 0), F(i + 1, 0)])
    faces.append([F(i, c - 1), F(i + 1, c - 1), B(i + 1, c - 1), B(i, c - 1)])
for i, sens in ((0, 1), (n - 1, -1)):
    for j in range(c - 1):
        q = [F(i, j), F(i, j + 1), B(i, j + 1), B(i, j)]
        faces.append(q if sens > 0 else q[::-1])

# ── œil : demi-sphère posée sur la face plane au centre de l'iris ──
ic = RP["iris_c"]
oX, oZ = m(ic[0], ic[1])
i_eye = int(np.argmin([abs(Z - float(oZ)) for _, Z in prof]))
t_eye = prof[i_eye][0][1][1]
oeil = [float(oX), -t_eye / 2, float(oZ)]
emp = MESH["empties"]
emp["OeilCentre"]["loc"] = oeil
pb = m((BAS_D[0] + BAS_G[0]) / 2, (BAS_D[1] + BAS_G[1]) / 2)
emp["Pointe"]["loc"] = [float(pb[0]), 0.0, float(pb[1])]
MESH["globe"] = {"centre": oeil, "rayon": R_GLOBE, "demi": True}
MESH["lame_simple"] = {"verts": V, "faces": faces}
MESH.pop("lame_plans", None)
MESH["info"].update({"KXG": KXG, "KXD": KXD, "T_centre": T, "T_fil": TF, "biseau_g": WG, "biseau_d": WD,
                     "profils": {"oeil": prof[i_eye], "mi_bas": prof[int(np.argmin([abs(Z - (-3.2)) for _, Z in prof]))]},
                     "B_dos": 0.0})
(ICI / "forme_mesh.json").write_text(json.dumps(MESH), encoding="utf-8")
print(f"lame : {len(V)} sommets, {sum(len(f) - 2 for f in faces)} triangles ; KX g/d {KXG}/{KXD} ; "
      f"largeur max {max(p[0][3][0] - p[0][0][0] for p in prof):.3f} ; œil épaisseur {t_eye:.3f}")
