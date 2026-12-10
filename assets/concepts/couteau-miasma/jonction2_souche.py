# /// script
# dependencies = ["numpy", "scipy", "scikit-image", "pillow"]
# ///
# Jonction (#694), étape 2 : la souche en volume, faite de cordons épais soudés (corrections du relecteur, étape 1).
# Chaque cordon : un axe posé sur son support (face de la lame, biseau, col ou bande du manche), une section elliptique
# (demi-largeur w, relief h) qui varie le long de l'axe. Champ de distance par cordon (min dur entre ses segments),
# union lissée entre cordons (sillons gardés), puis marching cubes. Rien d'aléatoire : tous les axes sont relevés.
#   uv run jonction2_souche.py [variante]      (A par défaut ; B = cordons plus épais)
# Entrées : jonction/J2/supports.npz (jonction2_export.py), chair/G_E1/axes4.npz, jonction1_trace.py (transposition).
# Sorties : jonction/J2/<v>/souche.npz (maillage dense), axes.json (axes 3D des cordons), mesures.json.
import json
import math
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from skimage import measure

ICI = Path(__file__).parent
sys.path.insert(0, str(ICI))
import jonction1_trace as T1  # noqa: E402

VAR = sys.argv[1] if len(sys.argv) > 1 else "A"
KW = {"A": 1.0, "B": 1.25}[VAR]  # épaisseur des cordons (B : +25 % en largeur et en relief)
SORTIE = ICI / "jonction" / "J2" / VAR
SORTIE.mkdir(parents=True, exist_ok=True)
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
INFO = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
OC = INFO["globe"]["centre"]
Z_PB = INFO["empties"]["PriseBasse"]["loc"][2]
PAS = 0.004  # grille du champ (studs)
K_UNION = 0.010  # union lissée entre cordons : soude sans combler les sillons

# ── 1. Supports : face avant / arrière de la lame en carte de hauteur (min / max de Y), rayon du manche ──
GX = np.arange(-1.0, 0.8, PAS)
GZ = np.arange(-1.0, 0.7, PAS)


# Cette méthode permet de rastériser un maillage en carte Y(X, Z) (min pour la face avant, max pour l'arrière) lorsqu'on
# veut poser des axes sur la surface de la lame.
def carte(v, f):
    av = np.full((len(GZ), len(GX)), np.inf)
    ar = np.full((len(GZ), len(GX)), -np.inf)
    for t in f:
        p = v[t]
        x0, x1 = p[:, 0].min(), p[:, 0].max()
        z0, z1 = p[:, 2].min(), p[:, 2].max()
        i0, i1 = np.searchsorted(GX, x0), np.searchsorted(GX, x1, "right")
        j0, j1 = np.searchsorted(GZ, z0), np.searchsorted(GZ, z1, "right")
        if i1 <= i0 or j1 <= j0:
            continue
        xx, zz = np.meshgrid(GX[i0:i1], GZ[j0:j1])
        a, b, c = p[:, [0, 2]]
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12:
            continue
        l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
        l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
        l3 = 1 - l1 - l2
        ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6)
        y = l1 * p[0, 1] + l2 * p[1, 1] + l3 * p[2, 1]
        sa, sb = av[j0:j1, i0:i1], ar[j0:j1, i0:i1]
        sa[ins] = np.minimum(sa[ins], y[ins])
        sb[ins] = np.maximum(sb[ins], y[ins])
    return av, ar


FAV, FAR = carte(SUP["Lame_v"], SUP["Lame_f"])
MASQUE = np.isfinite(FAV)
# haut de lame par colonne X (le plus haut Z couvert)
ZTOP = np.array([GZ[np.nonzero(MASQUE[:, i])[0].max()] if MASQUE[:, i].any() else -9 for i in range(len(GX))])
FAVc = np.where(MASQUE, FAV, -0.1)
FARc = np.where(MASQUE, FAR, 0.1)
GAV = np.gradient(FAVc, PAS)  # (dY/dZ, dY/dX)
GAR = np.gradient(FARc, PAS)


# Cette méthode permet de lire une carte (bilinéaire) en (X, Z) studs.
def lire(m, x, z):
    return ndi.map_coordinates(m, [[(z - GZ[0]) / PAS], [(x - GX[0]) / PAS]], order=1, mode="nearest")[0]


# Cette méthode permet de lire le haut de lame à l'abscisse X.
def ztop(x):
    return float(np.interp(x, GX, ZTOP))


# Cette méthode permet de donner le rayon extérieur du manche à la hauteur Z (col, bague, bande) ; 0 sous le col.
def r_manche(z):
    if z < -0.29:
        return 0.0
    if z < -0.055:
        return 0.148
    if z < 0.062:
        return 0.205
    return 0.168


# Cette méthode permet de poser un point de projection (X, Z) sur le support vu de face (dos = False : face de l'œil,
# −Y ; dos = True : +Y) et de renvoyer le point 3D et la normale sortante. Les points hors du manche sont ramenés sous
# le haut de la lame (marge m) : rien ne reste en l'air.
def poser(x, z, dos=False, m=0.0):
    sg = 1.0 if dos else -1.0
    r = r_manche(z)
    cands = []
    if r > 0 and abs(x) < r:
        yc = sg * math.sqrt(r * r - x * x)
        cands.append((yc, np.array([x, yc, 0.0]) / r))
    if abs(x) >= r * 0.999 and z > ztop(x) - m:
        z = ztop(x) - m
    if lire(MASQUE.astype(float), x, z) > 0.5:
        if dos:
            y = lire(FARc, x, z)
            n = np.array([-lire(GAR[1], x, z), 1.0, -lire(GAR[0], x, z)])
        else:
            y = lire(FAVc, x, z)
            n = np.array([lire(GAV[1], x, z), -1.0, lire(GAV[0], x, z)])
        cands.append((y, n / np.linalg.norm(n)))
    if not cands:  # au-dessus de la lame, hors du manche : sur le flanc du manche
        r = max(r, 0.168)
        a = math.copysign(math.pi / 2, x)
        return np.array([r * math.sin(a), 0.0, z]), np.array([math.sin(a), 0.0, 0.0]), z
    y, n = min(cands, key=lambda c: sg * -c[0]) if not dos else max(cands, key=lambda c: c[0])
    return np.array([x, y, z]), n, z


# ── 2. Axes des cordons ──
# Cette méthode permet de convertir un point du recadrage ×3 de l'étude (zoom 540 × 620, origine ×3 (220, 640)) en studs.
def zst(zx, zy):
    g = (13.333 + 1.3333 * zx, -26.667 + 1.3333 * zy)
    return T1.red2st(T1.r2red(T1.g2r(g)))


A = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
AX, AZ = A["uv"][:, 0] + OC[0], A["uv"][:, 1] + OC[2]


# Cette méthode permet de lire le bras de la chair G_E1 traversé près d'un point (arête du graphe des axes), avec sa
# demi-largeur, son relief et sa direction orientée en s'éloignant de l'origine o.
def bras(i_a, i_b, p, o):
    e = np.array([AX[i_b] - AX[i_a], AZ[i_b] - AZ[i_a]])
    e /= np.linalg.norm(e)
    if e @ (np.array(p) - np.array(o)) < 0:
        e = -e
    t = np.clip(((np.array(p) - [AX[i_a], AZ[i_a]]) @ (np.array([AX[i_b], AZ[i_b]]) - [AX[i_a], AZ[i_a]]))
                / np.sum((np.array([AX[i_b], AZ[i_b]]) - [AX[i_a], AZ[i_a]]) ** 2), 0, 1)
    r = A["r"][i_a] + t * (A["r"][i_b] - A["r"][i_a])
    h = A["H"][i_a] + t * (A["H"][i_b] - A["H"][i_a])
    return float(r), float(h), e


CORDONS = []  # dicts : nom, type (face | dos | cyl), pts (2D), w, h, marge


# Cette méthode permet de déclarer un cordon de face (points en zoom ou en studs), avec largeurs et reliefs par point.
def cordon(nom, pts, w, h, typ="face", zoom=True, marge=0.0, role="souche"):
    p2 = [zst(*p) if zoom else p for p in pts]
    CORDONS.append({"nom": nom, "type": typ, "pts": [list(map(float, q)) for q in p2], "w": [x * KW for x in w],
                    "h": [x * KW for x in h], "marge": marge, "role": role})


# face de l'œil : cinq cordons relevés sur le ×3 et transposés (studs, vue de face), chacun d'un seul tenant de la
# pointe (griffe, empattement, tronc) jusqu'à sa lanière effilée qui s'enroule vers la droite en montant (même sens que
# L1-L4 sur l'image). Pied évasé (contreforts de 0,12 à 0,13 de large), fenêtres F1 (C/D), F2 (B/C), F3 (D/E).
# bords des fenêtres en demi-largeur 0,034-0,036 (lu sur le ×3), pied évasé ; lanières plates (relief ≈ 0,6 × largeur)
cordon("A griffe haute", [(-0.598, 0.088), (-0.532, 0.124), (-0.438, 0.139), (-0.314, 0.150), (-0.215, 0.165),
                          (-0.168, 0.205), (-0.140, 0.250), (-0.105, 0.300), (-0.075, 0.340)],
       [.004, .015, .030, .048, .060, .030, .020, .016, .004], [.006, .018, .034, .052, .064, .018, .012, .010, .004],
       zoom=False, marge=0.035, role="griffe")
cordon("B griffe basse", [(-0.535, -0.183), (-0.467, -0.135), (-0.366, -0.082), (-0.234, -0.020), (-0.150, 0.050),
                          (-0.115, 0.140), (-0.085, 0.215), (-0.045, 0.275), (0.000, 0.320)],
       [.004, .017, .036, .058, .042, .034, .022, .018, .005], [.006, .020, .038, .060, .052, .044, .013, .011, .004],
       zoom=False, marge=0.035, role="griffe")
# C et D se croisent au-dessus de F1 (racines entrelacées) : F1 entre leurs parties basses, F2 entre B et D, la fente
# F3 entre D et C au-dessus du croisement
cordon("C bord gauche F1", [(0.004, -0.275), (-0.035, -0.170), (-0.045, -0.080), (-0.010, 0.000), (0.050, 0.060),
                            (0.100, 0.130), (0.130, 0.215), (0.150, 0.275)],
       [.062, .040, .036, .036, .036, .034, .030, .026], [.064, .052, .050, .050, .050, .046, .040, .034],
       zoom=False)
cordon("D bord droit F1", [(0.010, -0.283), (0.070, -0.220), (0.120, -0.120), (0.120, -0.040), (0.080, 0.030),
                           (0.030, 0.100), (0.020, 0.200), (0.040, 0.300), (0.070, 0.380), (0.095, 0.440),
                           (0.105, 0.465)],
       [.062, .045, .036, .036, .036, .034, .030, .022, .020, .016, .005],
       [.064, .056, .050, .050, .050, .046, .040, .013, .012, .010, .004], zoom=False)
# arcade gauche sous la griffe basse : du pied du tronc au pied de B (couvre le col à gauche de F1)
cordon("H arcade gauche", [(0.000, -0.285), (-0.080, -0.215), (-0.150, -0.130), (-0.215, -0.045)],
       [.050, .042, .042, .050], [.054, .048, .048, .054], zoom=False)
cordon("E empattement droit", [(0.337, -0.218), (0.270, -0.160), (0.210, -0.060), (0.175, 0.060), (0.160, 0.160),
                               (0.155, 0.250), (0.150, 0.290)],
       [.006, .030, .055, .042, .035, .030, .026], [.008, .034, .062, .054, .048, .040, .034], zoom=False,
       marge=0.07, role="griffe")
cordon("G pont sous F2", [(-0.150, 0.010), (-0.090, 0.000), (-0.035, 0.010)], [.034, .030, .034], [.046, .042, .046],
       zoom=False)
# tronc sous F1, jusqu'au départ de l'éventail
S0 = (0.006, -0.278)
S1 = (-0.01, -0.34)
cordon("T tronc", [S0, ((S0[0] + S1[0]) / 2, (S0[1] + S1[1]) / 2), S1], [.074, .072, .066], [.066, .062, .056],
       zoom=False)
# éventail : 3 cordons en arcade jusqu'aux bras de G_E1 (repérés par jonction2_axes.py), raccord à la largeur du bras
CIBLES = [("V1 arcade gauche", (-0.290, -0.604), 1137, 1170, (-0.17, -0.39)),
          ("V2 centre", (-0.043, -0.620), 1252, 1274, (-0.03, -0.47)),
          ("V3 arcade droite", (0.111, -0.587), 1073, 1081, (0.10, -0.40))]
RACCORDS = []
for nom, p, ia, ib, mil in CIBLES:
    r, hh, e = bras(ia, ib, p, S1)
    suite = (p[0] + e[0] * 0.06, p[1] + e[1] * 0.06)
    cordon(nom, [S1, mil, p, suite], [.050, .044, r * 0.95 / KW, r * 0.75 / KW], [.054, .048, hh * 0.95 / KW,
           hh * 0.8 / KW], zoom=False, role="raccord")
    RACCORDS.append({"cordon": nom, "point": p, "bras_largeur": round(2 * r, 4), "bras_relief": round(hh, 4),
                     "cordon_largeur": round(2 * r * 0.95, 4), "cordon_relief": round(hh * 0.95, 4)})
# dos : trois cordons qui descendent du manche, deux empattements courts sur la face arrière, une fenêtre entre K1 et K2
# (vu de dos, X garde le sens du monde) ; les sommets s'effilent en lanière dans le même sens d'enroulement
cordon("K1 dos gauche", [(-0.05, 0.27), (-0.11, 0.22), (-0.16, 0.09), (-0.21, 0.00), (-0.31, 0.02), (-0.42, 0.06)],
       [.006, .022, .060, .058, .030, .005], [.006, .014, .064, .058, .034, .008], typ="dos", zoom=False,
       marge=0.035, role="griffe")
cordon("K5 dos col gauche", [(-0.15, 0.06), (-0.125, -0.08), (-0.10, -0.20), (-0.07, -0.32), (-0.05, -0.40)],
       [.040, .052, .050, .030, .005], [.046, .058, .056, .034, .008], typ="dos", zoom=False)
cordon("K2 dos centre", [(-0.04, 0.33), (0.01, 0.26), (0.00, 0.10), (-0.01, -0.08), (0.00, -0.22), (0.02, -0.38)],
       [.006, .022, .060, .058, .046, .005], [.006, .014, .066, .062, .050, .008], typ="dos", zoom=False)
cordon("K6 dos col droit", [(0.15, 0.06), (0.125, -0.08), (0.10, -0.20), (0.08, -0.31), (0.07, -0.37)],
       [.040, .052, .050, .030, .005], [.046, .058, .056, .034, .008], typ="dos", zoom=False)
cordon("K3 dos droit", [(0.08, 0.37), (0.13, 0.30), (0.16, 0.12), (0.20, -0.03), (0.26, -0.11), (0.33, -0.16)],
       [.006, .022, .060, .056, .030, .005], [.006, .014, .066, .058, .034, .008], typ="dos", zoom=False,
       marge=0.035, role="griffe")
cordon("K4 dos pont", [(-0.17, 0.06), (-0.08, 0.13), (0.01, 0.15)], [.036, .030, .036], [.046, .040, .046],
       typ="dos", zoom=False)
# lanière L2 : suite de E sur le flanc droit, en hélice vers le dos (θ = 0 face de l'œil, + vers +X), angle α sur
# l'axe, effilée à la pointe ; L5 au dos
LANIERES = [("L2", 62, 0.27, 32, 0.24, .024, .016), ("L5 dos", 160, 0.24, 34, 0.16, .022, .014)]
for nom, th0, z0, al, lg, w0, h0 in LANIERES:
    n = 8
    pts = []
    for i in range(n):
        s = lg * i / (n - 1)
        pts.append((math.radians(th0) + s * math.sin(math.radians(al)) / 0.168, z0 + s * math.cos(math.radians(al))))
    t = np.linspace(0, 1, n)
    CORDONS.append({"nom": nom, "type": "cyl", "pts": pts, "w": list(w0 * KW * (1 - t ** 3) + 0.004),
                    "h": list(h0 * KW * (1 - t ** 3) + 0.004), "marge": 0, "role": "laniere", "alpha": al})


# Cette méthode permet de rééchantillonner une polyligne 2D (pas régulier) et de l'adoucir (Chaikin), avec ses largeurs.
def reech(pts, w, h, pas=0.006):
    p = np.array(pts, float)
    for _ in range(2):  # Chaikin : coins arrondis, extrémités gardées
        q = [p[0]]
        for a, b in zip(p[:-1], p[1:]):
            q += [0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b]
        q.append(p[-1])
        p = np.array(q)
    s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.array(pts, float), axis=0), axis=1))]
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    n = max(4, int(s[-1] / pas))
    u = np.linspace(0, s[-1], n)
    p = np.c_[np.interp(u, s, p[:, 0]), np.interp(u, s, p[:, 1])]
    f = u / s[-1] * s0[-1]
    return p, np.interp(f, s0, w), np.interp(f, s0, h)


# Cette méthode permet de construire l'axe 3D d'un cordon (points, normales, tangentes) sur son support.
def axe3d(c):
    p2, w, h = reech(c["pts"], c["w"], c["h"], pas=0.006 if c["type"] != "cyl" else 0.03)
    P, N = [], []
    for i, (a, b) in enumerate(p2):
        if c["type"] == "cyl":
            r = 0.168
            P.append([r * math.sin(a), -r * math.cos(a), b])
            N.append([math.sin(a), -math.cos(a), 0])
        else:
            q, nn, zz = poser(a, b, dos=c["type"] == "dos", m=c["marge"] + 0.0)
            P.append(q)
            N.append(nn)
    P, N = np.array(P), np.array(N)
    if c["type"] != "cyl":  # passages manche ↔ lame : Y et normales adoucis sur ±7 échantillons (contrefort)
        k = np.ones(15) / 15
        for j in range(3):
            P[:, j] = np.convolve(np.pad(P[:, j], 7, mode="edge"), k, "valid") if j == 1 else P[:, j]
            N[:, j] = np.convolve(np.pad(N[:, j], 7, mode="edge"), k, "valid")
    N /= np.linalg.norm(N, axis=1, keepdims=True)
    Tg = np.gradient(P, axis=0)
    Tg /= np.linalg.norm(Tg, axis=1, keepdims=True) + 1e-12
    return P, N, Tg, w, h


# ── 3. Champ : par cordon min dur entre segments, entre cordons union lissée ──
X0, X1, Y0, Y1, Z0, Z1 = -0.70, 0.48, -0.33, 0.33, -0.72, 0.58
gx, gy, gz = np.arange(X0, X1, PAS), np.arange(Y0, Y1, PAS), np.arange(Z0, Z1, PAS)
CH = np.full((len(gx), len(gy), len(gz)), 1.0, np.float32)


# Cette méthode permet de faire l'union lissée (polynomiale) de deux champs.
def smin(a, b, k):
    hh = np.clip(k - np.abs(a - b), 0, None) / k
    return np.minimum(a, b) - hh * hh * k / 4


# Cette méthode permet de calculer le champ d'un cordon (sections elliptiques w × h, normale n) dans sa boîte et de
# l'unir au champ global.
def ajoute(P, N, Tg, w, h):
    m = max(w.max(), h.max()) + 3 * PAS
    lo, hi = P.min(0) - m, P.max(0) + m
    ix = (np.searchsorted(gx, lo[0]), np.searchsorted(gx, hi[0]))
    iy = (np.searchsorted(gy, lo[1]), np.searchsorted(gy, hi[1]))
    iz = (np.searchsorted(gz, lo[2]), np.searchsorted(gz, hi[2]))
    xx, yy, zz = np.meshgrid(gx[ix[0]:ix[1]], gy[iy[0]:iy[1]], gz[iz[0]:iz[1]], indexing="ij")
    Q = np.stack([xx.ravel(), yy.ravel(), zz.ravel()], 1).astype(np.float32)
    best = np.full(len(Q), 1.0, np.float32)
    for i in range(len(P) - 1):
        a, b = P[i], P[i + 1]
        ab = b - a
        L2 = ab @ ab + 1e-12
        t = np.clip((Q - a) @ ab / L2, 0, 1)
        C = a + t[:, None] * ab
        nn = N[i] + t[:, None] * (N[i + 1] - N[i])
        nn /= np.linalg.norm(nn, axis=1, keepdims=True)
        ww = w[i] + t * (w[i + 1] - w[i])
        hh = h[i] + t * (h[i + 1] - h[i])
        D = Q - C
        dn = np.sum(D * nn, 1)
        dl = np.linalg.norm(D - dn[:, None] * nn, axis=1)
        v = (np.sqrt((dl / ww) ** 2 + (dn / hh) ** 2) - 1) * np.minimum(ww, hh)
        best = np.minimum(best, v)
    sub = CH[ix[0]:ix[1], iy[0]:iy[1], iz[0]:iz[1]]
    CH[ix[0]:ix[1], iy[0]:iy[1], iz[0]:iz[1]] = smin(sub, best.reshape(sub.shape), K_UNION)


AXES = {}
for c in CORDONS:
    P, N, Tg, w, h = axe3d(c)
    AXES[c["nom"]] = {"P": P.tolist(), "N": N.tolist(), "w": w.tolist(), "h": h.tolist(), "role": c["role"],
                      "type": c["type"]}
    ajoute(P, N, Tg, w, h)
    print("CORDON", c["nom"], len(P), "pts")

# manchon : recouvre le col et la bague sous les cordons (fond des fenêtres au niveau du col), effilé dans la bande
rr_ = np.sqrt(gx[:, None, None] ** 2 + gy[None, :, None] ** 2)
zs_ = gz[None, None, :]
_zk = np.array([-0.30, -0.27, -0.14, -0.04, 0.07, 0.13, 0.17])
_rk = np.array([0.0, 0.158, 0.165, 0.218, 0.218, 0.178, 0.160])
r_s = np.interp(gz, np.linspace(_zk[0], _zk[-1], 200), ndi.gaussian_filter1d(np.interp(
    np.linspace(_zk[0], _zk[-1], 200), _zk, _rk), 6))  # profil adouci : pas de marche de bague
f_s = (rr_ - r_s[None, None, :]) * np.ones_like(rr_)
f_s = np.maximum(f_s, np.maximum(-0.29 - zs_, zs_ - 0.15)).astype(np.float32)
CH = smin(CH, f_s, K_UNION)

# ── 4. Maillage ──
vs, fs, _, _ = measure.marching_cubes(CH, 0.0, spacing=(PAS, PAS, PAS))
vs += [gx[0], gy[0], gz[0]]
# ne garder que la plus grande pièce (des pointes sous la grille peuvent laisser des miettes)
lab = np.zeros(len(vs), int)
from scipy.sparse import coo_matrix  # noqa: E402
from scipy.sparse.csgraph import connected_components  # noqa: E402

e_ = np.r_[fs[:, [0, 1]], fs[:, [1, 2]], fs[:, [2, 0]]]
nc, lab = connected_components(coo_matrix((np.ones(len(e_)), (e_[:, 0], e_[:, 1])), shape=(len(vs), len(vs))))
garde = np.bincount(lab).argmax()
tri_ok = lab[fs[:, 0]] == garde
print("MAILLAGE", len(vs), "sommets", len(fs), "triangles,", nc, "pièces, gardée", tri_ok.sum())
np.savez_compressed(SORTIE / "souche.npz", v=vs.astype(np.float32), f=fs[tri_ok].astype(np.int32))
(SORTIE / "axes.json").write_text(json.dumps(AXES), encoding="utf-8")


# ── 5. Mesures ──
# Cette méthode permet de lire le champ (trilinéaire) en des points 3D.
def champ(Q):
    Q = np.atleast_2d(Q)
    return ndi.map_coordinates(CH, [(Q[:, 0] - gx[0]) / PAS, (Q[:, 1] - gy[0]) / PAS, (Q[:, 2] - gz[0]) / PAS],
                               order=1, mode="nearest")


# Cette méthode permet de mesurer le relief de la souche au-dessus d'un point du support, le long de sa normale.
def relief(p, n):
    t = np.arange(0, 0.2, PAS / 2)
    v = champ(p[None, :] + t[:, None] * n[None, :])
    dedans = np.nonzero(v < 0)[0]
    return float(t[dedans.max()]) if len(dedans) else 0.0


mes = {"variante": VAR, "cordons": len([c for c in CORDONS]),
       "cordons_par_role": {r: sum(c["role"] == r for c in CORDONS) for r in ("souche", "griffe", "raccord", "laniere")},
       "triangles_denses": int(tri_ok.sum())}
# relief au-dessus de la lame (face) près du pied, et des crêtes de chaque cordon
crete = {}
for nom, a in AXES.items():
    P, N = np.array(a["P"]), np.array(a["N"])
    crete[nom] = [relief(P[i], N[i]) for i in range(len(P))]
# relief au-dessus de la face de la lame (plan Y = −0,10), mesuré en Y depuis la face pour X, Z au pied
pied = []
for x in np.arange(-0.25, 0.26, 0.01):
    for z in np.arange(-0.25, 0.06, 0.01):
        if lire(MASQUE.astype(float), x, z) > 0.5:
            y0 = lire(FAVc, x, z)
            pied.append(relief(np.array([x, y0, z]), np.array([0, -1.0, 0])))
mes["relief_max_au_dessus_de_la_lame_au_pied"] = round(max(pied), 3)
mes["relief_p50_au_dessus_de_la_lame_au_pied"] = round(float(np.median([p for p in pied if p > 0])), 3)
# relief au-dessus de la bande (zone Z > 0,1) : rayon max de la souche − rayon de la bande (0,168)
occ = CH < 0
pres = (rr_[:, :, 0] < 0.26)[:, :, None]
izb = gz > 0.2  # au-dessus de la gaine la plus basse (lanières seules ou presque)
rmax = np.where(occ[:, :, izb] & pres, rr_[:, :, 0][:, :, None] * np.ones((1, 1, izb.sum())), 0).max()
mes["relief_max_au_dessus_de_la_bande_Z_sup_0_2"] = round(float(rmax) - 0.168, 3)
izb = gz > 0.38  # zone des lanières seules
rmax = np.where(occ[:, :, izb] & pres, rr_[:, :, 0][:, :, None] * np.ones((1, 1, izb.sum())), 0).max()
mes["relief_max_au_dessus_de_la_bande_Z_sup_0_38"] = round(float(rmax) - 0.168, 3)
# hauteur gainée et brins : Z max de la souche par secteur (face, dos, gauche, droite) et global
zmax_t = {}
for nom_s, (a0, a1) in {"face": (-45, 45), "droite": (45, 135), "dos": (135, 225), "gauche": (225, 315)}.items():
    th = np.degrees(np.arctan2(gx[:, None], -gy[None, :])) % 360
    sec = ((th - a0) % 360) < (a1 - a0)
    o2 = occ & sec[:, :, None] & (rr_ < 0.26)
    zz = np.nonzero(o2.any(axis=(0, 1)))[0]
    zmax_t[nom_s] = round(float(gz[zz.max()]), 3) if len(zz) else None
mes["Z_max_par_secteur_brins_compris"] = zmax_t
mes["plus_haut_brin_Z"] = max(v for v in zmax_t.values() if v is not None)
mes["PriseBasse_Z"] = round(Z_PB, 3)
mes["plus_haut_brin_sous_PriseBasse"] = round(Z_PB - mes["plus_haut_brin_Z"], 3)
# gaine continue (sans lanière) : Z où le manche est couvert sur au moins 50 % du tour, par secteur
cov = []
for k_, z in enumerate(gz):
    if z < -0.05 or z > 0.5:
        continue
    th = np.degrees(np.arctan2(gx[:, None], -gy[None, :])) % 360
    ring = (rr_[:, :, 0] > 0.17) & (rr_[:, :, 0] < 0.2)
    occ_r = occ[:, :, k_] & ring
    bins = np.histogram(th[occ_r], bins=36, range=(0, 360))[0] > 0
    cov.append((float(z), bins))
for nom_s, (a0, a1) in {"face": (-45, 45), "gauche": (225, 315), "droite": (45, 135), "dos": (135, 225)}.items():
    idx = [int(((a0 + 360) % 360) / 10 + i) % 36 for i in range(int((a1 - a0) / 10))]
    zs_ok = [z for z, b in cov if b[idx].mean() >= 0.5]
    mes.setdefault("gaine_haut_Z_couverture_50pc", {})[nom_s] = round(max(zs_ok), 3) if zs_ok else None
# fenêtres : zones vues de face où la souche est absente ou au niveau du support (manchon compris, < 0,02 au-dessus
# de la pierre ou du col), entourées de cordons
emp = occ[:, gy < -0.02, :].any(axis=1)  # (x, z) empreinte de face


# Cette méthode permet de compter les fenêtres d'une vue (dos = False : face de l'œil) : zones minces fermées.
def fenetres(dos):
    sel = gy > 0.0 if dos else gy < 0.0
    o = occ[:, sel, :]
    ys = gy[sel]
    if dos:
        yext = np.where(o.any(1), ys[::-1][np.argmax(o[:, ::-1, :], axis=1)], np.nan)
    else:
        yext = np.where(o.any(1), ys[np.argmax(o, axis=1)], np.nan)
    sup = np.full(yext.shape, np.nan)
    for i, x in enumerate(gx):
        for k, z in enumerate(gz):
            if np.isnan(yext[i, k]):
                continue
            cs = []
            r = max(r_manche(z), float(np.interp(z, gz, r_s)))  # le manchon compte comme support (fond de fenêtre)
            if r > 0 and abs(x) < r:
                cs.append(math.sqrt(r * r - x * x))
            ii, kk = int(round((x - GX[0]) / PAS)), int(round((z - GZ[0]) / PAS))
            if 0 <= kk < len(GZ) and 0 <= ii < len(GX) and MASQUE[kk, ii]:
                cs.append(FAR[kk, ii] if dos else -FAV[kk, ii])
            sup[i, k] = max(cs) if cs else np.nan
    epais = np.abs(yext) - sup
    mince = np.isnan(yext) | (epais < 0.02)
    lab, nl = ndi.label(mince)
    bd = set(np.unique(np.r_[lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
    out = []
    for i in range(1, nl + 1):
        if i in bd:
            continue
        ii, kk = np.nonzero(lab == i)
        aire = len(ii) * PAS * PAS
        if aire < 0.0004:
            continue
        out.append({"centre_XZ": [round(float(gx[ii].mean()), 3), round(float(gz[kk].mean()), 3)],
                    "hauteur": round(float(np.ptp(gz[kk]) + PAS), 3), "largeur": round(float(np.ptp(gx[ii]) + PAS), 3),
                    "aire": round(aire, 4)})
    return sorted(out, key=lambda f: -f["aire"])


mes["fenetres_face"] = fenetres(False)
mes["fenetres_dos"] = fenetres(True)
# largeur au pied (Z = 0, face) et emprise
iz0 = np.argmin(abs(gz - 0.0))
xs0 = gx[emp[:, iz0]]
mes["largeur_au_pied_Z0_face"] = round(float(xs0.max() - xs0.min()), 3) if len(xs0) else None
xs_all = gx[emp.any(axis=1)]
mes["emprise_X_face"] = [round(float(xs_all.min()), 3), round(float(xs_all.max()), 3)]
mes["largeur_au_pied_sur_diametre_0_33"] = round(mes["largeur_au_pied_Z0_face"] / 0.33, 2)
# sillons : entre deux cordons soudés, relief au milieu des crêtes / relief de la plus basse des deux crêtes
sill = []
noms = [n for n, a in AXES.items() if a["role"] in ("souche", "griffe", "raccord")]


# Cette méthode permet de lire le profil de relief en travers entre deux points d'axe (chaque point du profil reposé
# sur le support) et de renvoyer (crête 1, creux, crête 2) lorsqu'on mesure un sillon entre deux cordons soudés.
def profil(p1, p2, dos):
    rs = []
    for t in np.linspace(0, 1, 17):
        q = p1 + t * (p2 - p1)
        qs, nq, _ = poser(q[0], q[2], dos=dos)
        rs.append(relief(qs, nq))
    rs = np.array(rs)
    return rs[:6].max(), rs[4:13].min(), rs[11:].max()


for i, n1 in enumerate(noms):
    P1 = np.array(AXES[n1]["P"])
    W1 = np.array(AXES[n1]["w"])
    for n2 in noms[i + 1:]:
        if AXES[n1]["type"] != AXES[n2]["type"]:
            continue
        P2 = np.array(AXES[n2]["P"])
        W2 = np.array(AXES[n2]["w"])
        d, j = cKDTree(P2).query(P1)
        # côte à côte et soudés : écart entre 0,8 × max(w) et 1,05 × (w1 + w2), hors des nœuds (0,06 des bouts)
        loin = (np.linalg.norm(P1 - P1[0], axis=1) > 0.06) & (np.linalg.norm(P1 - P1[-1], axis=1) > 0.06)
        loin2 = (np.linalg.norm(P2[j] - P2[0], axis=1) > 0.06) & (np.linalg.norm(P2[j] - P2[-1], axis=1) > 0.06)
        ok = (d < (W1 + W2[j]) * 1.05) & (d > 0.8 * np.maximum(W1, W2[j])) & loin & loin2 & (W1 > 0.02) & (W2[j] > 0.02)
        for a in np.nonzero(ok)[0][::3]:
            c1, cr, c2 = profil(P1[a], P2[j[a]], AXES[n1]["type"] == "dos")
            cm = min(c1, c2)
            if cm > 0.02:
                sill.append({"paire": f"{n1} / {n2}", "profondeur": round(cm - cr, 4), "rapport": round((cm - cr) / cm, 3)})
rap = np.array([s["rapport"] for s in sill]) if sill else np.array([0.0])
mes["sillons"] = {"points": len(sill), "rapport_min": round(float(rap.min()), 3), "rapport_p25": round(float(np.percentile(rap, 25)), 3),
                  "rapport_median": round(float(np.median(rap)), 3), "part_sous_30pc": round(float((rap < 0.3).mean()), 3)}
par_paire = {}
for s in sill:
    par_paire.setdefault(s["paire"], []).append(s["rapport"])
mes["sillons_par_paire_median"] = {k: round(float(np.median(v)), 3) for k, v in par_paire.items()}
# crêtes : relief max par cordon
mes["relief_crete_max_par_cordon"] = {n: round(max(v), 3) for n, v in crete.items()}
# griffes : écart dessous-pierre. Pour chaque point d'axe d'une griffe hors du manche : y a-t-il de la lame sous la
# section, et l'arrière de la section entre-t-il dans la lame ?
lame_pts = SUP["Lame_v"]
ecarts = {}
for nom, a in AXES.items():
    if a["role"] != "griffe":
        continue
    P, N, w = np.array(a["P"]), np.array(a["N"]), np.array(a["w"])
    pire, air = 0.0, 0
    for i in range(len(P)):
        x, y, z = P[i]
        if math.hypot(x, y) < 0.21:  # partie sur le manche
            continue
        dos = a["type"] == "dos"
        on = lire(MASQUE.astype(float), x, z) > 0.5
        if not on:
            air += 1
            pire = max(pire, 0.05)
            continue
        ys = lire(FARc if dos else FAVc, x, z)
        # point le plus proche de la lame sur la section : axe − 0 × n (l'axe est sur la surface) ; écart = distance
        # entre l'axe et la surface le long de la normale, positive si l'axe est devant la surface
        ec = (ys - y) if not dos else (y - ys)
        pire = max(pire, -ec if ec < 0 else 0.0)
    ecarts[nom] = {"ecart_max": round(pire, 4), "points_en_l_air": air}
mes["griffes_ecart_pierre"] = ecarts
# longueurs des griffes (axe hors manche) et plus long tronçon droit (écart d'angle < 6° sur la portion)
lg = {}
droit = {}
for nom, a in AXES.items():
    P = np.array(a["P"])
    seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
    if a["role"] == "griffe":  # longueur libre : la partie de l'axe qui n'est plus soudée à un autre cordon
        W = np.array(a["w"])
        autres = [(np.array(b["P"]), np.array(b["w"])) for n2, b in AXES.items() if n2 != nom and b["role"] != "laniere"]
        libre = np.ones(len(P) - 1, bool)
        for Pb, Wb in autres:
            dd, jj = cKDTree(Pb).query(P[:-1])
            libre &= dd > (W[:-1] + Wb[jj])
        # on ne garde que la portion libre du côté de la pointe (l'extrémité la plus fine)
        if W[0] < W[-1]:
            libre, seg_ = libre[::-1], seg[::-1]
        else:
            seg_ = seg
        k_ = len(libre)
        while k_ > 0 and libre[k_ - 1]:
            k_ -= 1
        lg[nom] = round(float(seg_[k_:].sum()), 3)
    T = np.diff(P, axis=0) / (seg[:, None] + 1e-12)
    best, i0 = 0.0, 0
    for i in range(len(T)):
        while i0 < i and math.degrees(math.acos(np.clip(T[i0] @ T[i], -1, 1))) > 6:
            i0 += 1
        best = max(best, float(seg[i0:i + 1].sum()))
    droit[nom] = round(best, 3)
mes["griffes_longueur_hors_manche"] = lg
mes["plus_long_troncon_droit"] = max(droit.values())
mes["plus_long_troncon_droit_par_cordon"] = droit
mes["raccords_chair"] = RACCORDS
# lanières : partie de chaque cordon sur la bande (Z > 0,2, rayon < 0,2) : angle de la tangente sur l'axe du manche
lan = {}
for nom, a in AXES.items():
    P = np.array(a["P"])
    sel = (P[:, 2] > 0.2) & (np.hypot(P[:, 0], P[:, 1]) < 0.2)
    if sel.sum() < 3:
        continue
    Q = P[sel]
    T = np.diff(Q, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    ang = np.degrees(np.arccos(np.clip(np.abs(T[:, 2]), 0, 1)))
    i0 = np.nonzero(sel)[0][0]
    lan[nom] = {"angle_sur_axe_deg_median": round(float(np.median(ang)), 1),
                "angle_min_max": [round(float(ang.min()), 1), round(float(ang.max()), 1)],
                "pointe_Z": round(float(Q[:, 2].max()), 3), "relief_au_depart": round(crete[nom][i0], 3)}
mes["lanieres"] = lan
(SORTIE / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps({k: v for k, v in mes.items() if k not in ("sillons_par_paire_median", "relief_crete_max_par_cordon",
                                                           "plus_long_troncon_droit_par_cordon")}, ensure_ascii=False))
