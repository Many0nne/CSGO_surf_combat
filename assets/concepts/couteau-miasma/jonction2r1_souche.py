# /// script
# dependencies = ["numpy", "scipy", "scikit-image", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 1 : la souche comme une MASSE d'abord, les cordons ensuite (retour du relecteur).
# 1. Corps plein : surface décalée du support (lame, manche) d'une épaisseur R lue sur des cartes : silhouette pleine
#    de face (étape 1, sans griffes ni lanières, gaine remontée de 0,07) et de dos (deux lobes), bombée (relief au
#    centre, pente douce au bord), plus un manchon autour du manche (0,065 en bas de gaine, fondu à 0 en haut, bord
#    supérieur en biais irrégulier). Champ = distance signée au support − R.
# 2. Cordons en modelé : bourrelets ajoutés à R (profil parabolique, max entre bourrelets : sillons en V), nœuds renflés
#    aux rencontres, bourrelets en anneau au bord des fenêtres.
# 3. Fenêtres : R abaissé dans les amandes (fond 0,06-0,08 sous la crête).
# 4. Griffes (3) et lanières (rubans couchés) : tubes posés sur le support, unis au corps.
# Rien d'aléatoire : tous les tracés sont relevés ou posés à la main.
#   uv run jonction2r1_souche.py
# Sorties : jonction/J2/R1/souche.npz, axes.json, mesures.json, controle/jonction2r1_silhouettes.png.
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from skimage import draw, measure, morphology

ICI = Path(__file__).parent
VAR = "R1"
SORTIE = ICI / "jonction" / "J2" / VAR
SORTIE.mkdir(parents=True, exist_ok=True)
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
INFO = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
OC = INFO["globe"]["centre"]
Z_PB = INFO["empties"]["PriseBasse"]["loc"][2]
PAS = 0.005
R_BANDE = 0.168

# ── supports : cartes Y(X, Z) de la lame (avant : min, arrière : max) ──
GX = np.arange(-0.80, 0.70, PAS)
GZ = np.arange(-0.80, 0.70, PAS)


# Cette méthode permet de rastériser un maillage en carte Y(X, Z) (min pour la face avant, max pour l'arrière).
def carte(v, f):
    av = np.full((len(GZ), len(GX)), np.inf)
    ar = np.full((len(GZ), len(GX)), -np.inf)
    for t in f:
        p = v[t]
        i0, i1 = np.searchsorted(GX, p[:, 0].min()), np.searchsorted(GX, p[:, 0].max(), "right")
        j0, j1 = np.searchsorted(GZ, p[:, 2].min()), np.searchsorted(GZ, p[:, 2].max(), "right")
        if i1 <= i0 or j1 <= j0:
            continue
        xx, zz = np.meshgrid(GX[i0:i1], GZ[j0:j1])
        a, b, c = p[:, [0, 2]]
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12:
            continue
        l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
        l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
        ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (1 - l1 - l2 >= -1e-6)
        y = l1 * p[0, 1] + l2 * p[1, 1] + (1 - l1 - l2) * p[2, 1]
        sa, sb = av[j0:j1, i0:i1], ar[j0:j1, i0:i1]
        sa[ins] = np.minimum(sa[ins], y[ins])
        sb[ins] = np.maximum(sb[ins], y[ins])
    return av, ar


FAV, FAR = carte(SUP["Lame_v"], SUP["Lame_f"])
MASQUE = np.isfinite(FAV)
ZTOP = np.array([GZ[np.nonzero(MASQUE[:, i])[0].max()] if MASQUE[:, i].any() else -9 for i in range(len(GX))])
FAVc = np.where(MASQUE, FAV, -0.1)
FARc = np.where(MASQUE, FAR, 0.1)
GAV = np.gradient(FAVc, PAS)
GAR = np.gradient(FARc, PAS)


# Cette méthode permet de lire une carte (X, Z) en des points (bilinéaire, vectorisé).
def lire(m, x, z, ordre=1):
    x, z = np.atleast_1d(x), np.atleast_1d(z)
    return ndi.map_coordinates(m, [(z - GZ[0]) / PAS, (x - GX[0]) / PAS], order=ordre, mode="nearest")


# Cette méthode permet de lire le haut de lame à l'abscisse X.
def ztop(x):
    return float(np.interp(x, GX, ZTOP))


# Cette méthode permet de poser un point de projection (X, Z) sur le support (face de l'œil ou dos), point 3D et
# normale ; hors du manche, ramené sous le haut de la lame (marge m) : rien en l'air.
def poser(x, z, dos=False, m=0.0):
    sg = 1.0 if dos else -1.0
    r = R_BANDE if z > -0.29 else 0.0
    cands = []
    if r > 0 and abs(x) < r:
        yc = sg * math.sqrt(r * r - x * x)
        cands.append((yc, np.array([x, yc, 0.0]) / r))
    if abs(x) >= r * 0.999 and z > ztop(x) - m:
        z = ztop(x) - m
    if lire(MASQUE.astype(float), x, z)[0] > 0.5:
        if dos:
            y = lire(FARc, x, z)[0]
            n = np.array([-lire(GAR[1], x, z)[0], 1.0, -lire(GAR[0], x, z)[0]])
        else:
            y = lire(FAVc, x, z)[0]
            n = np.array([lire(GAV[1], x, z)[0], -1.0, lire(GAV[0], x, z)[0]])
        cands.append((y, n / np.linalg.norm(n)))
    if not cands:
        a = math.copysign(math.pi / 2, x)
        return np.array([R_BANDE * math.sin(a), 0.0, z]), np.array([math.sin(a), 0.0, 0.0])
    y, n = min(cands, key=lambda c: c[0]) if not dos else max(cands, key=lambda c: c[0])
    return np.array([x, y, z]), n


# ── 1. Cartes du corps : silhouettes (studs), épaisseur bombée ──
# face : silhouette pleine de l'étape 1 sans griffes ni lanières, haut de gaine remonté de 0,07 (gauche 0,27, droite
# 0,42), contreforts gauche (sous la griffe haute) et droit (de la bande à l'empattement), tronc arrondi à −0,44
SIL_FACE = [(-0.25, 0.27), (-0.15, 0.30), (-0.05, 0.34), (0.05, 0.38), (0.13, 0.42), (0.185, 0.42), (0.19, 0.30),
            (0.20, 0.15), (0.22, 0.03), (0.25, -0.08), (0.28, -0.16), (0.24, -0.22), (0.17, -0.25), (0.10, -0.30),
            (0.06, -0.38), (0.03, -0.44), (-0.03, -0.45), (-0.07, -0.37), (-0.12, -0.29), (-0.20, -0.24),
            (-0.28, -0.18), (-0.32, -0.10), (-0.32, 0.00), (-0.31, 0.08), (-0.30, 0.15), (-0.28, 0.22)]
# dos : même corps en plus simple, bord inférieur en deux lobes courts et arrondis
SIL_DOS = [(-0.24, 0.28), (-0.10, 0.31), (0.02, 0.34), (0.12, 0.37), (0.19, 0.38), (0.20, 0.25), (0.24, 0.12),
           (0.28, 0.02), (0.28, -0.08), (0.24, -0.18), (0.18, -0.29), (0.11, -0.34), (0.05, -0.30), (0.00, -0.22),
           (-0.05, -0.30), (-0.12, -0.35), (-0.19, -0.31), (-0.25, -0.20), (-0.29, -0.07), (-0.29, 0.07),
           (-0.27, 0.18)]
E_BORD = 0.14  # largeur de la retombée vers la pierre : bombé sur toute la largeur, pente douce


# Cette méthode permet de rastériser une silhouette (studs) en masque (Z, X) et d'en tirer la distance au bord.
def masque_sil(poly):
    p = np.array(poly)
    rr, cc = draw.polygon((p[:, 1] - GZ[0]) / PAS, (p[:, 0] - GX[0]) / PAS, (len(GZ), len(GX)))
    m = np.zeros((len(GZ), len(GX)), bool)
    m[rr, cc] = True
    return m, ndi.distance_transform_edt(m) * PAS


# Cette méthode permet de lisser une rampe 0 → 1 (smoothstep).
def lisse(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


ZZ, XX = np.meshgrid(GZ, GX, indexing="ij")
M_F, D_F = masque_sil(SIL_FACE)
M_D, D_D = masque_sil(SIL_DOS)
RC_F = np.interp(ZZ, [-0.45, -0.30, -0.15, 0.0, 0.12, 0.25, 0.42], [0.06, 0.10, 0.13, 0.14, 0.10, 0.07, 0.03])
RC_D = np.interp(ZZ, [-0.34, -0.15, 0.0, 0.15, 0.30, 0.38], [0.05, 0.08, 0.09, 0.07, 0.04, 0.02])
CORPS_F = RC_F * lisse(D_F / E_BORD)
CORPS_D = RC_D * lisse(D_D / E_BORD)

# fenêtres (relevé de l'étape 1) : centre, demi-largeur, demi-hauteur, inclinaison ; fond 0,07 sous la crête
FENETRES = {"F1": (0.044, -0.115, 0.045, 0.085, -8), "F2": (-0.073, 0.103, 0.030, 0.060, 12),
            "F3": (0.089, 0.203, 0.018, 0.056, -6)}


# Cette méthode permet de donner, pour une amande, la distance normalisée (0 au centre, 1 au bord) en tout point.
def amande_n(cx, cz, a, b, inc):
    t = math.radians(inc)
    u = (XX - cx) * math.cos(t) + (ZZ - cz) * math.sin(t)
    v = -(XX - cx) * math.sin(t) + (ZZ - cz) * math.cos(t)
    vv = np.abs(v) / b
    lar = a * np.sqrt(np.clip(1 - vv ** 3, 1e-6, 1))  # pointes en haut et en bas
    return np.maximum(np.abs(u) / lar, vv)


# ── 2. Bourrelets de modelé (studs, vue de face / de dos) : axe, demi-largeur w, saillie H ──
# cinq bourrelets côté œil (contrefort gauche haut Ca, gauche bas Cb, bord gauche de F1 Cc, bord droit Cd, contrefort
# droit Ce) qui suivent les axes A à E relevés ; deux qui se rencontrent fusionnent en nœud (pas de croisement)
W_B, H_B = 0.052, 0.060
BOURRELETS_F = {
    "Ca contrefort gauche": [(-0.19, 0.30), (-0.24, 0.22), (-0.27, 0.15), (-0.29, 0.13)],
    "Cb gauche bas": [(-0.12, 0.27), (-0.16, 0.15), (-0.20, 0.05), (-0.25, -0.03), (-0.29, -0.07)],
    "Cc bord gauche F1": [(0.00, 0.33), (-0.005, 0.22), (0.000, 0.10), (-0.035, 0.00), (-0.065, -0.10),
                          (-0.045, -0.20), (0.010, -0.275)],
    "Cd bord droit F1": [(0.11, 0.40), (0.14, 0.27), (0.15, 0.12), (0.155, -0.02), (0.145, -0.14), (0.085, -0.23),
                         (0.010, -0.275)],
    "Ce contrefort droit": [(0.175, 0.39), (0.19, 0.24), (0.205, 0.08), (0.225, -0.04), (0.255, -0.13)],
    "Ct tronc": [(0.010, -0.275), (0.005, -0.35), (-0.005, -0.42)],
}
NOEUDS_F = [(0.010, -0.275), (-0.17, 0.28), (0.15, 0.33)]
BOURRELETS_D = {
    "K1": [(-0.20, 0.27), (-0.17, 0.10), (-0.15, -0.08), (-0.12, -0.27)],
    "K2": [(0.02, 0.32), (0.00, 0.15), (0.00, 0.00), (0.00, -0.14)],
    "K3": [(0.17, 0.35), (0.16, 0.15), (0.14, -0.08), (0.11, -0.26)],
}
NOEUDS_D = []


# Cette méthode permet de calculer la carte de saillie des bourrelets (max des profils paraboliques, sillons en V) et
# de leurs nœuds renflés ; les bouts s'éteignent sur 0,05 (fondus dans la masse).
def saillie(bourrelets, noeuds, w=W_B, h=H_B):
    S = np.zeros_like(XX)
    for pts in bourrelets.values():
        p = np.array(pts, float)
        # rééchantillonnage fin
        s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
        u = np.linspace(0, s[-1], max(8, int(s[-1] / 0.004)))
        q = np.c_[np.interp(u, s, p[:, 0]), np.interp(u, s, p[:, 1])]
        fin = np.minimum(u, s[-1] - u)
        hq = h * lisse(fin / 0.05)
        tr = cKDTree(q)
        d, j = tr.query(np.c_[XX.ravel(), ZZ.ravel()], distance_upper_bound=w)
        ok = np.isfinite(d)
        val = np.zeros(d.shape)
        val[ok] = hq[j[ok]] * (1 - (d[ok] / w) ** 2)
        S = np.maximum(S, val.reshape(S.shape))
    for x, z in noeuds:
        d = np.hypot(XX - x, ZZ - z)
        S = np.maximum(S, 1.2 * h * np.clip(1 - (d / (1.3 * w)) ** 2, 0, None))
    return S


S_F = saillie(BOURRELETS_F, NOEUDS_F)
S_D = saillie(BOURRELETS_D, NOEUDS_D)
# fenêtres : bourrelet en anneau au bord (profil parabolique autour de n = 1.25) et fond abaissé
for nom, (cx, cz, a, b, inc) in FENETRES.items():
    n = amande_n(cx, cz, a, b, inc)
    anneau = 0.032 * np.clip(1 - ((n - 1.3) / 0.35) ** 2, 0, None)
    S_F = np.maximum(S_F, anneau)
R_F = (CORPS_F + S_F * M_F)
R_D = (CORPS_D + S_D * M_D)
CRETE_F = R_F.copy()
for nom, (cx, cz, a, b, inc) in FENETRES.items():
    n = amande_n(cx, cz, a, b, inc)
    m = lisse((1.15 - n) / 0.3)  # 1 au cœur, 0 au-delà du bord
    crete = R_F[n < 1.6].max() if (n < 1.6).any() else 0.1
    fond = max(crete - 0.07, 0.0)
    R_F = R_F * (1 - m) + np.minimum(R_F, fond) * m
R_F[~M_F] = 0
R_D[~M_D] = 0
# part « corps » (lissée en 3D) et part « modelé » (bourrelets, fenêtres : gardée nette)
B_F = R_F - CORPS_F * M_F
B_D = R_D - CORPS_D * M_D

# manchon : 0,065 au-dessus de la bande en bas de gaine, fondu à 0 au bord supérieur (en biais, irrégulier : hauteur
# du bord relevée à la main tous les 30°, θ = 0 face de l'œil, + vers +X)
TH_BORD = [-180, -150, -120, -90, -60, -30, 0, 30, 60, 90, 120, 150, 180]
Z_BORD = [0.30, 0.31, 0.28, 0.27, 0.30, 0.33, 0.35, 0.40, 0.39, 0.42, 0.37, 0.33, 0.30]


# Cette méthode permet de donner l'épaisseur du manchon en un point du manche (angle en degrés, hauteur).
def manchon(th, z):
    zb = np.interp(th, TH_BORD, Z_BORD)
    return 0.065 * lisse((zb - z) / 0.16) * (z > -0.30)  # retombée longue : pas de collerette


# ── 3. Champ du corps : distance signée au support − épaisseur lue au point de support le plus proche ──
X0, X1, Y0, Y1, Z0, Z1 = -0.66, 0.60, -0.34, 0.34, -0.66, 0.56
gx, gy, gz = np.arange(X0, X1, PAS), np.arange(Y0, Y1, PAS), np.arange(Z0, Z1, PAS)
QX, QY, QZ = np.meshgrid(gx, gy, gz, indexing="ij")
# support : lame (masque et entre les deux faces) et manche (cylindre de la bande, du col au-dessus de la gaine)
ix = np.clip(np.round((QX - GX[0]) / PAS).astype(int), 0, len(GX) - 1)
iz = np.clip(np.round((QZ - GZ[0]) / PAS).astype(int), 0, len(GZ) - 1)
dans_lame = MASQUE[iz, ix] & (QY >= FAVc[iz, ix]) & (QY <= FARc[iz, ix])
dans_manche = (np.hypot(QX, QY) <= np.where(QZ < -0.055, 0.148, R_BANDE)) & (QZ > -0.29)  # vrai col sous la bague
SUPP = dans_lame | dans_manche
del ix, iz
d_ext, ind = ndi.distance_transform_edt(~SUPP, sampling=PAS, return_indices=True)
d_int = ndi.distance_transform_edt(SUPP, sampling=PAS)
S_SIGNE = (d_ext - d_int).astype(np.float32)
del d_int
NX, NY, NZ = gx[ind[0]], gy[ind[1]], gz[ind[2]]  # point de support le plus proche
del ind
proche = S_SIGNE < 0.2
nx_, ny_, nz_ = NX[proche], NY[proche], NZ[proche]
cote_ = np.clip((ny_ + 0.03) / 0.06, 0, 1)  # 0 côté œil, 1 côté dos (fondu sur l'arête du haut)
r_lame = lire(CORPS_F * M_F, nx_, nz_) * (1 - cote_) + lire(CORPS_D * M_D, nx_, nz_) * cote_
r_mod = lire(B_F, nx_, nz_) * (1 - cote_) + lire(B_D, nx_, nz_) * cote_
rho = np.hypot(nx_, ny_)
sur_manche = (rho > np.where(nz_ < -0.055, 0.148, R_BANDE) - 1.5 * PAS) & (nz_ > -0.29)
th = np.degrees(np.arctan2(nx_, -ny_))
# manchon seulement au-dessus de la lame (le col noyé dans la lame est couvert par le corps de face et de dos)
hors_lame = nz_ > np.interp(nx_, GX, ZTOP) - 0.02
r_man = manchon(th, nz_) * hors_lame
# sur le manche au-dessus de la lame, le corps de face est plafonné à l'épaisseur du manchon (+ bourrelets)
cap = np.where(sur_manche & hors_lame, 0.065, 9)
R = np.maximum(np.minimum(r_lame, cap), np.where(sur_manche, r_man, 0))
R_MOD = np.where(R > 0.004, r_mod, 0)
# épaisseur lissée dans l'espace (σ 0,012) : le point de support le plus proche saute entre manche et lame aux angles
# rentrants, ce qui ferait des marches
RV = np.zeros(QX.shape, np.float32)
RV[proche] = R
RV = ndi.gaussian_filter(RV, 0.012 / PAS)
RM = np.zeros(QX.shape, np.float32)
RM[proche] = R_MOD
RV = RV + ndi.gaussian_filter(RM, 0.004 / PAS)  # modelé à peine adouci (sillons en V gardés)
del RM
EPS = 0.008  # bord du corps net (sinon une pellicule mince se fendille au maillage)
CH = np.maximum(S_SIGNE - RV + EPS, EPS - RV).astype(np.float32)  # hors corps là où R = 0
del RV
CH = np.maximum(CH, -0.012 - S_SIGNE)  # le corps ne s'enfonce pas de plus de 0,012 dans le support
# noyau : capsule arrondie autour du col (Z −0,30 à 0,05, rayon 0,215), unie au corps : ferme le dessous du manchon là
# où la lame plonge sous le manche (sinon le col se voit de profil)
_qx, _qy, _qz = np.meshgrid(gx, gy, gz, indexing="ij")
_zc = np.clip(_qz, -0.30, 0.05)
NOYAU = (np.sqrt(_qx ** 2 + _qy ** 2 + (_qz - _zc) ** 2) - 0.215).astype(np.float32)
NOYAU = np.maximum(NOYAU, -0.012 - S_SIGNE)
# seulement au-dessus du haut de lame : le noyau n'entre pas dans la lame
NOYAU = np.maximum(NOYAU, (np.interp(gx, GX, ZTOP)[:, None, None] - 0.03 - gz[None, None, :]).astype(np.float32))
del _qx, _qy, _qz, _zc
del NX, NY, NZ, d_ext, QX, QY, QZ


# ── 4. Griffes et lanières : tubes posés sur le support ──
# Cette méthode permet de rééchantillonner une polyligne 2D avec ses largeurs et reliefs (Chaikin, pas régulier).
def reech(pts, w, h, pas=0.006):
    p = np.array(pts, float)
    for _ in range(2):
        q = [p[0]]
        for a, b in zip(p[:-1], p[1:]):
            q += [0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b]
        q.append(p[-1])
        p = np.array(q)
    s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.array(pts, float), axis=0), axis=1))]
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    u = np.linspace(0, s[-1], max(4, int(s[-1] / pas)))
    p = np.c_[np.interp(u, s, p[:, 0]), np.interp(u, s, p[:, 1])]
    f = u / s[-1] * s0[-1]
    return p, np.interp(f, s0, w), np.interp(f, s0, h)


# Cette méthode permet de faire l'union lissée de deux champs.
def smin(a, b, k):
    hh = np.clip(k - np.abs(a - b), 0, None) / k
    return np.minimum(a, b) - hh * hh * k / 4


# Cette méthode permet d'unir au champ un tube à section elliptique (w latéral, h selon la normale) le long d'un axe 3D.
def tube(P, N, w, h, k=0.012):
    global CH
    m = max(w.max(), h.max()) + 3 * PAS
    lo, hi = P.min(0) - m, P.max(0) + m
    sx = slice(np.searchsorted(gx, lo[0]), np.searchsorted(gx, hi[0]))
    sy = slice(np.searchsorted(gy, lo[1]), np.searchsorted(gy, hi[1]))
    sz = slice(np.searchsorted(gz, lo[2]), np.searchsorted(gz, hi[2]))
    xx, yy, zz = np.meshgrid(gx[sx], gy[sy], gz[sz], indexing="ij")
    Q = np.stack([xx.ravel(), yy.ravel(), zz.ravel()], 1)
    best = np.full(len(Q), 1.0)
    for i in range(len(P) - 1):
        a, ab = P[i], P[i + 1] - P[i]
        t = np.clip((Q - a) @ ab / (ab @ ab + 1e-12), 0, 1)
        C = a + t[:, None] * ab
        nn = N[i] + t[:, None] * (N[i + 1] - N[i])
        nn /= np.linalg.norm(nn, axis=1, keepdims=True)
        ww, hh = w[i] + t * (w[i + 1] - w[i]), h[i] + t * (h[i + 1] - h[i])
        D = Q - C
        dn = np.sum(D * nn, 1)
        dl = np.linalg.norm(D - dn[:, None] * nn, axis=1)
        best = np.minimum(best, (np.sqrt((dl / ww) ** 2 + (dn / hh) ** 2) - 1) * np.minimum(ww, hh))
    sub = CH[sx, sy, sz]
    CH[sx, sy, sz] = smin(sub, best.reshape(sub.shape).astype(np.float32), k)


CH = smin(CH, NOYAU, 0.03)
del NOYAU
AXES = {}
# griffes : naissent dans le corps, partie libre 0,30 / 0,27 / 0,31, couchées sur le biseau et la face, crochet vers le
# bas, bout arrondi (rayon 0,012)
GRIFFES = {
    "griffe haute": ([(-0.24, 0.165), (-0.31, 0.155), (-0.40, 0.148), (-0.48, 0.138), (-0.545, 0.120), (-0.585, 0.095),
                      (-0.600, 0.070)], [.055, .050, .040, .030, .022, .016, .012], [.060, .055, .044, .033, .024, .016, .012],
                     0.035),
    "griffe basse": ([(-0.24, -0.045), (-0.31, -0.070), (-0.38, -0.100), (-0.45, -0.135), (-0.51, -0.170),
                      (-0.545, -0.205), (-0.555, -0.230)], [.055, .048, .038, .029, .020, .015, .012],
                     [.060, .052, .042, .032, .022, .015, .012], 0.035),
    "empattement": ([(0.215, -0.090), (0.275, -0.165), (0.345, -0.215), (0.415, -0.255), (0.475, -0.285),
                     (0.515, -0.310), (0.530, -0.330)], [.058, .050, .040, .030, .021, .015, .012],
                    [.062, .054, .044, .032, .022, .015, .012], 0.045),
}
for nom, (pts, w, h, marge) in GRIFFES.items():
    p2, ww, hh = reech(pts, w, h)
    P, N = zip(*[poser(a, b, m=marge) for a, b in p2])
    P, N = np.array(P), np.array(N)
    k_ = np.ones(9) / 9
    P[:, 1] = np.convolve(np.pad(P[:, 1], 4, mode="edge"), k_, "valid")
    for j in range(3):
        N[:, j] = np.convolve(np.pad(N[:, j], 4, mode="edge"), k_, "valid")
    N /= np.linalg.norm(N, axis=1, keepdims=True)
    tube(P, N, ww, hh)
    AXES[nom] = {"P": P.tolist(), "w": ww.tolist(), "h": hh.tolist(), "role": "griffe", "pts2": p2.tolist()}
    print("GRIFFE", nom)
# lanières : rubans plats (largeur ≥ 2,5 × relief) collés à la bande, qui sortent du haut du manchon en s'amincissant,
# courbes (angle sur l'axe qui croît de α0 à α1) ; (θ0, longueur, α0, α1) ; 4 côté œil, 2 au dos
LANIERES = {"L1": (-55, 0.22, 22, 36), "L2": (-15, 0.26, 20, 34), "L3": (25, 0.28, 24, 38), "L4": (62, 0.24, 22, 34),
            "L5 dos": (150, 0.22, 24, 36), "L6 dos": (-150, 0.20, 22, 32)}
for nom, (th0, lg, a0, a1) in LANIERES.items():
    z0 = float(np.interp(th0, TH_BORD, Z_BORD)) - 0.07  # départ sous le bord du manchon (sort en s'amincissant)
    n = 40
    s = np.linspace(0, lg, n)
    al = np.radians(np.linspace(a0, a1, n))
    th = math.radians(th0) + np.cumsum(np.r_[0, np.diff(s)] * np.sin(al)) / R_BANDE
    z = z0 + np.cumsum(np.r_[0, np.diff(s)] * np.cos(al))
    t = s / lg
    w = 0.030 * (1 - 0.55 * t ** 1.5)  # demi-largeur 0,030 → 0,0135 : bout plat et large, pas une pointe
    h = 0.021 * (1 - t ** 1.2) + 0.0015  # relief 0,0225 → 0,0015 : affleurant ; largeur 0,060 = 2,7 × relief
    P = np.c_[R_BANDE * np.sin(th), -R_BANDE * np.cos(th), z]
    N = np.c_[np.sin(th), -np.cos(th), np.zeros(n)]
    tube(P, N, w, h, k=0.008)
    AXES[nom] = {"P": P.tolist(), "w": w.tolist(), "h": h.tolist(), "role": "laniere", "alpha": [a0, a1]}
    print("LANIERE", nom)

# ── 5. éventail du bas (acquis de l'étape 2) : V1-V3 du bas du tronc aux bras de G_E1, largeur du bras ──
A_ = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
AX, AZ = A_["uv"][:, 0] + OC[0], A_["uv"][:, 1] + OC[2]
S1 = (-0.005, -0.40)
RACCORDS = []
for nom, p, ia, ib, mil in [("V1 arcade gauche", (-0.290, -0.604), 1137, 1170, (-0.17, -0.47)),
                            ("V2 centre", (-0.043, -0.620), 1252, 1274, (-0.03, -0.51)),
                            ("V3 arcade droite", (0.111, -0.587), 1073, 1081, (0.08, -0.48))]:
    pa, pb = np.array([AX[ia], AZ[ia]]), np.array([AX[ib], AZ[ib]])
    e = (pb - pa) / np.linalg.norm(pb - pa)
    if e @ (np.array(p) - np.array(S1)) < 0:
        e = -e
    t_ = np.clip((np.array(p) - pa) @ (pb - pa) / ((pb - pa) @ (pb - pa)), 0, 1)
    r = float(A_["r"][ia] + t_ * (A_["r"][ib] - A_["r"][ia]))
    hh = float(A_["H"][ia] + t_ * (A_["H"][ib] - A_["H"][ia]))
    suite = (p[0] + e[0] * 0.06, p[1] + e[1] * 0.06)
    p2, ww, hv = reech([S1, mil, p, suite], [.050, .044, r * 0.95, r * 0.75], [.050, .046, hh * 0.95, hh * 0.8])
    P, N = zip(*[poser(a, b) for a, b in p2])
    tube(np.array(P), np.array(N), ww, hv)
    AXES[nom] = {"P": np.array(P).tolist(), "w": ww.tolist(), "h": hv.tolist(), "role": "raccord"}
    RACCORDS.append({"cordon": nom, "point": p, "bras_largeur": round(2 * r, 4), "cordon_largeur": round(2 * r * 0.95, 4),
                     "ecart_pc": -5.0})
    print("RACCORD", nom)

# ── 6. Maillage : marching cubes, faces cachées dans le support retirées ──
vs, fs, _, _ = measure.marching_cubes(CH, 0.0, spacing=(PAS, PAS, PAS))
vs += [gx[0], gy[0], gz[0]]
s_v = ndi.map_coordinates(S_SIGNE, [(vs[:, 0] - gx[0]) / PAS, (vs[:, 1] - gy[0]) / PAS, (vs[:, 2] - gz[0]) / PAS], order=1)
# maillage gardé fermé (le retrait des faces cachées ouvrait des trous au col, plus fin que le support simplifié)
from scipy.sparse import coo_matrix  # noqa: E402
from scipy.sparse.csgraph import connected_components  # noqa: E402

e_ = np.r_[fs[:, [0, 1]], fs[:, [1, 2]], fs[:, [2, 0]]]
nc, lab = connected_components(coo_matrix((np.ones(len(e_)), (e_[:, 0], e_[:, 1])), shape=(len(vs), len(vs))))
taille = np.bincount(lab[fs[:, 0]], minlength=nc)
garde = np.nonzero(taille >= 0.01 * taille.max())[0]  # les pièces notables (miettes de bord retirées)
fs = fs[np.isin(lab[fs[:, 0]], garde)]
print("MAILLAGE", len(vs), "sommets,", len(fs), "triangles,", nc, "pièces")
np.savez_compressed(SORTIE / "souche.npz", v=vs.astype(np.float32), f=fs.astype(np.int32))
(SORTIE / "axes.json").write_text(json.dumps(AXES), encoding="utf-8")

# ── 7. Mesures ──
OCC = CH < 0
mes = {"variante": VAR, "triangles_denses": int(len(fs))}
iy_f, iy_d = gy < -0.0, gy > 0.0


# Cette méthode permet de lire le relief de la souche au-dessus d'un point de support le long de sa normale.
def relief(p, n):
    t = np.arange(0, 0.25, PAS / 2)
    Q = p[None, :] + t[:, None] * n[None, :]
    v = ndi.map_coordinates(CH, [(Q[:, 0] - gx[0]) / PAS, (Q[:, 1] - gy[0]) / PAS, (Q[:, 2] - gz[0]) / PAS], order=1,
                            mode="nearest")
    dd = np.nonzero(v < 0)[0]
    return float(t[dd.max()]) if len(dd) else 0.0


# relief au pied (face de la lame, autour de l'axe) et au-dessus de la bande en bas de gaine
pied = [relief(*poser(x, z)) for x in np.arange(-0.15, 0.16, 0.02) for z in np.arange(-0.20, 0.0, 0.02)
        if lire(MASQUE.astype(float), x, z)[0] > 0.5]
mes["relief_au_pied_max_median"] = [round(max(pied), 3), round(float(np.median(pied)), 3)]
gaine = []
for thd in range(-180, 180, 15):
    for zz in (0.10, 0.15):
        a = math.radians(thd)
        p_ = np.array([R_BANDE * math.sin(a), -R_BANDE * math.cos(a), zz])
        gaine.append(relief(p_, np.array([math.sin(a), -math.cos(a), 0.0])))
mes["manchon_au_dessus_de_la_bande_bas_de_gaine_min_median_max"] = [round(min(gaine), 3), round(float(np.median(gaine)), 3),
                                                                     round(max(gaine), 3)]
# bourrelets : largeur, saillie sur le corps (construction), part du corps couverte (face)
mes["bourrelets_face"] = len(BOURRELETS_F)
mes["bourrelets_dos"] = len(BOURRELETS_D)
mes["bourrelet_largeur"] = 2 * W_B
mes["bourrelet_saillie_sur_le_corps"] = H_B
mes["noeuds_renfles"] = {"nombre": len(NOEUDS_F), "largeur_sur_bourrelet": 1.3}
mes["part_du_corps_couverte_par_les_bourrelets_face"] = round(float(((S_F > 0.005) & M_F).sum() / M_F.sum()), 3)
# fenêtres : taille de l'amande et profondeur du fond sous la crête (lues sur la carte R de face)
fen = {}
for nom, (cx, cz, a, b, inc) in FENETRES.items():
    n = amande_n(cx, cz, a, b, inc)
    fen[nom] = {"hauteur": round(2 * b, 3), "largeur": round(2 * a, 3),
                "fond_sous_la_crete": round(float(R_F[(n > 1.1) & (n < 1.6)].max() - R_F[n < 0.4].mean()), 3)}
mes["fenetres_face"] = fen
mes["fenetres_dos"] = 0
# griffes : partie libre (hors silhouette du corps) et écart à la pierre
lib = {}
for nom, a in AXES.items():
    if a["role"] != "griffe":
        continue
    p2 = np.array(a["pts2"])
    dedans = lire(M_F.astype(float), p2[:, 0], p2[:, 1]) > 0.5
    seg = np.linalg.norm(np.diff(p2, axis=0), axis=1)
    k_ = len(dedans) - 1
    while k_ > 0 and not dedans[k_ - 1]:
        k_ -= 1
    P = np.array(a["P"])
    ec = 0.0
    air = 0
    for x, y, z in P:
        if math.hypot(x, y) < 0.2:
            continue
        if lire(MASQUE.astype(float), x, z)[0] < 0.5:
            air += 1
            continue
        ec = max(ec, max(0.0, lire(FAVc, x, z)[0] - y))
    lib[nom] = {"partie_libre": round(float(seg[k_:].sum()), 3), "ecart_pierre_max": round(ec, 4), "points_en_l_air": air,
                "rayon_de_bout": a["w"][-1]}
mes["griffes"] = lib
# lanières : écart ruban-bande (dessous du ruban − surface de la bande, positif = en l'air), largeur / relief
bande_v = SUP["Bande_v"]
rb = np.hypot(bande_v[:, 0], bande_v[:, 1])
tb = np.arctan2(bande_v[:, 0], -bande_v[:, 1])
kd = cKDTree(np.c_[tb * R_BANDE, bande_v[:, 2]])
lan = {}
for nom, a in AXES.items():
    if a["role"] != "laniere":
        continue
    P, w, h = np.array(a["P"]), np.array(a["w"]), np.array(a["h"])
    thp = np.arctan2(P[:, 0], -P[:, 1])
    ec = []
    for i in range(len(P)):
        idx = kd.query_ball_point([thp[i] * R_BANDE, P[i, 2]], r=max(w[i], 0.012))
        rloc = rb[idx].max() if idx else R_BANDE
        ec.append((R_BANDE - h[i]) - rloc)  # dessous du ruban − surface de bande la plus haute sous lui
    ec = np.array(ec)
    lan[nom] = {"longueur": round(float(np.linalg.norm(np.diff(P, axis=0), axis=1).sum()), 3),
                "angle_sur_axe": a["alpha"], "largeur_sur_relief_pied": round(2 * w[0] / h[0], 2),
                "relief_pied": round(h[0], 4), "ecart_ruban_bande_max": round(float(max(ec.max(), 0)), 4),
                "pointe_Z": round(float(P[:, 2].max()), 3)}
mes["lanieres"] = lan
mes["plus_haut_brin_Z"] = round(max(v["pointe_Z"] for v in lan.values()), 3)
mes["plus_haut_brin_sous_PriseBasse"] = round(Z_PB - mes["plus_haut_brin_Z"], 3)
mes["gaine_bord_Z_gauche_face_droite_dos"] = [Z_BORD[3], Z_BORD[6], Z_BORD[9], Z_BORD[0]]
mes["raccords_chair"] = RACCORDS


# Cette méthode permet de compter les pointes saillantes d'une silhouette 2D (ouverture morphologique de rayon r :
# ce qui disparaît et dépasse 0,04 de long est une pointe).
def pointes(mask, r=0.03):
    op = morphology.binary_opening(mask, morphology.disk(max(1, int(round(r / PAS)))))
    res = mask & ~op
    lab, n = ndi.label(res)
    out = []
    for i in range(1, n + 1):
        ii, jj = np.nonzero(lab == i)
        ext = math.hypot(np.ptp(ii), np.ptp(jj)) * PAS
        if ext >= 0.04:
            out.append((float(ii.mean()), float(jj.mean()), round(ext, 3)))
    return out, res


manche_vol = (np.hypot(gx[:, None, None], gy[None, :, None]) <= R_BANDE + 0.002) & (gz[None, None, :] > -0.29)
sil = {}
img = []
for nom, vol, axe in (("face (moitie oeil)", OCC[:, iy_f, :], 1), ("dos (moitie dos)", OCC[:, iy_d, :], 1),
                      ("profil", OCC, 0)):
    m = vol.any(axis=axe)  # (x, z) ou (y, z)
    pts_, res = pointes(m)
    m2 = (vol | (manche_vol[:, iy_f, :] if "face" in nom else manche_vol[:, iy_d, :] if "dos" in nom else manche_vol)).any(axis=axe)
    pts2_, res2 = pointes(m2)
    if nom == "profil":  # au-dessus de la lame seulement
        zl = INFO["info"]["Z_lame_axe"]
        pts_ = [p for p in pts_ if gz[int(round(p[1]))] > zl]
        pts2_ = [p for p in pts2_ if gz[int(round(p[1]))] > zl]
    sil[nom] = {"pointes_racines_seules": len(pts_), "pointes_avec_manche": len(pts2_),
                "detail_racines_seules": [[round(float((gx if axe == 1 else gy)[int(round(p[0]))]), 3),
                                           round(float(gz[int(round(p[1]))]), 3), p[2]] for p in pts_]}
    im = np.where(m, 0, 255).astype(np.uint8)
    rgb = np.stack([im, im, im], -1)
    rgb[res] = [220, 30, 30]
    img.append(Image.fromarray(np.flipud(rgb.transpose(1, 0, 2))))
mes["silhouettes_pointes"] = sil
# planche des silhouettes : noir = Racines, rouge = résidu de l'ouverture (pointes candidates)
W_ = sum(i.width for i in img) + 20
pl = Image.new("RGB", (W_, max(i.height for i in img) + 30), (60, 60, 60))
x_ = 0
try:
    FT = ImageFont.truetype("arialbd.ttf", 16)
except OSError:
    FT = ImageFont.load_default()
for i, (nom, v) in zip(img, sil.items()):
    pl.paste(i, (x_, 30))
    ImageDraw.Draw(pl).text((x_ + 4, 6), f"{nom} : {v['pointes_racines_seules']} pointes ({v['pointes_avec_manche']} avec manche)",
                            fill=(255, 230, 0), font=FT)
    x_ += i.width + 10
pl.save(ICI / "controle" / "jonction2r1_silhouettes.png")
(SORTIE / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(mes, ensure_ascii=False))
