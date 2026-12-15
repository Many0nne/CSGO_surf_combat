# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 10 : les veines de la jonction et du bandage (objet VeinesManche), balayées le long
# de courbes 3D posées sur leur support (face de la lame, tranche, bandage) : même section que les veines de chair4
# (largeur w, relief ≤ 0,6 w, plafonné ici à 0,055), même effilement des pointes (reste / 0,13)^0,75, même couleur
# (bordeaux → violet avec la distance, bouts plus sombres). Ce sont de vrais volumes : elles se chevauchent en couches,
# passent dans l'angle manche / bord de lame et sur la tranche, et font le tour du manche.
# - Quatre grosses veines (0,09) continuent les branches de chair qui franchissent la ligne, puis s'enroulent en
#   montant : les deux extérieures jusqu'au dos (où elles se croisent), les deux intérieures sur un quart de tour.
# - Deux anneaux (0,11) à cheval sur la lèvre du bandage, sur tout le tour, ondulés en sens contraires (entrelacés).
# - Dans chaque angle manche / bord de lame : une veine couchée sur la tranche, deux veines qui descendent du flanc du
#   manche en biais (côté face et côté dos) et s'étalent le long du bord, une troisième qui descend de plus haut.
# - Des filles qui montent en biais en s'enroulant, se fourchent une fois et finissent en pointes (Z ≤ 0,30).
#   uv run jonction10_veines.py   → jonction/J10/veines_manche.npz, veines_manche_fibres.png, veines_manche.json
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
D = ICI / "jonction" / "J10"
MJ = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))
HX, HZ = np.array(MJ["haut_lame"]["X"]), np.array(MJ["haut_lame"]["Z"])
Z_PB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["empties"]["PriseBasse"]["loc"][2]
PG, PD = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
K_HW, H_MAX, L_TAPER, P_TAPER = 0.6, 0.055, 0.20, 0.75  # effilement sur 0,20 (veines balayées : pointes couchées, pas d'épines)
PAS = 0.004
BURY = 0.012  # le dessous de la veine est enfoncé dans son support
Z_DENSE = 0.30
RNG = np.random.default_rng(10010)
# couleurs des veines de chair4 (étape 5, avant le gain de la matière)
K_BRAS = 0.62
C_BORD = K_BRAS * np.array([60, 26, 44]) / 255
C_VIOL = K_BRAS * np.array([52, 30, 56]) / 255
C_BOUT = K_BRAS * np.array([34, 22, 32]) / 255
K_RAP = np.array([1.032, 0.967, 0.943])  # recalage sur la chair au passage de la lèvre (mesuré en J9)


# Cette méthode permet de lisser un passage de 0 à 1 (comme chair3b.lisse).
def lisse(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


# Cette méthode permet de donner Z du haut de la lame (pied du bandage) à l'abscisse X, prolongé en ligne droite.
def ztop(x):
    x = np.asarray(x, float)
    return np.where(x < HX[0], np.polyval(PG, x), np.where(x > HX[-1], np.polyval(PD, x), np.interp(x, HX, HZ)))


# ── face avant de la lame (Y le plus petit), lame symétrique ──
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
FX, FZ = np.arange(-0.40, 0.40, 0.004), np.arange(-0.25, 0.25, 0.004)
FAV = np.full((len(FZ), len(FX)), np.inf)
for t in SUP["Lame_f"]:
    q = SUP["Lame_v"][t]
    i0, i1 = np.searchsorted(FX, q[:, 0].min()), np.searchsorted(FX, q[:, 0].max(), "right")
    j0, j1 = np.searchsorted(FZ, q[:, 2].min()), np.searchsorted(FZ, q[:, 2].max(), "right")
    if i1 <= i0 or j1 <= j0:
        continue
    xx, zz = np.meshgrid(FX[i0:i1], FZ[j0:j1])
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
FAV = np.where(np.isfinite(FAV), FAV, -0.05)


# Cette méthode permet de donner Y de la face avant de la lame en (X, Z).
def face_y(x, z):
    return float(ndi.map_coordinates(FAV, [[(z - FZ[0]) / 0.004], [(x - FX[0]) / 0.004]], order=1, mode="nearest")[0])


# ── rayon extérieur du bandage en (θ, z) : enveloppe lissée des bandes (comme jonction8_manche) ──
G = 0.004
TH = np.arange(-math.pi, math.pi, G / 0.168)
ZB = np.arange(-0.12, 0.62, G)
RHO = np.zeros((len(ZB), len(TH)))
bv = np.array([v for p in MJ["Bande"]["parts"] for v in p["verts"]], float)
bf, off = [], 0
for p in MJ["Bande"]["parts"]:
    for f in p["faces"]:
        for k in range(1, len(f) - 1):
            bf.append((f[0] + off, f[k] + off, f[k + 1] + off))
    off += len(p["verts"])
bth, brh = np.arctan2(bv[:, 0], -bv[:, 1]), np.hypot(bv[:, 0], bv[:, 1])
for t in bf:
    th_, z_, r_ = bth[list(t)], bv[list(t), 2], brh[list(t)]
    if np.ptp(th_) > math.pi:
        continue
    i0, i1 = np.searchsorted(TH, th_.min()), np.searchsorted(TH, th_.max(), "right")
    j0, j1 = np.searchsorted(ZB, z_.min()), np.searchsorted(ZB, z_.max(), "right")
    if i1 <= i0 or j1 <= j0:
        continue
    tt, zz = np.meshgrid(TH[i0:i1], ZB[j0:j1])
    a, b, c = np.c_[th_, z_]
    den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
    if abs(den) < 1e-14:
        continue
    l1 = ((b[1] - c[1]) * (tt - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
    l2 = ((c[1] - a[1]) * (tt - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
    ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (1 - l1 - l2 >= -1e-6)
    rr = l1 * r_[0] + l2 * r_[1] + (1 - l1 - l2) * r_[2]
    sub = RHO[j0:j1, i0:i1]
    sub[ins] = np.maximum(sub[ins], rr[ins])
RHO = np.where(RHO > 0.1, RHO, 0.168)
RHO = ndi.gaussian_filter(ndi.maximum_filter(RHO, size=(9, 9), mode=("nearest", "wrap")), (3.0, 3.0), mode=("nearest", "wrap"))


# Cette méthode permet de donner le rayon extérieur du bandage en (θ, z).
def rho(th, z):
    return float(ndi.map_coordinates(RHO, [[(z - ZB[0]) / G], [((th + math.pi) % (2 * math.pi)) / (G / 0.168)]],
                                     order=1, mode="grid-wrap")[0])


# Cette méthode permet de donner un point du bandage (θ, z) et sa normale (radiale).
def bande(th, z):
    r = rho(th, z)
    d = np.array([math.sin(th), -math.cos(th), 0.0])
    return d * r + np.array([0, 0, z]), d


# Cette méthode permet de donner un point de la lèvre du bandage (θ) et la normale de l'angle (vers l'extérieur et le bas).
def levre(th, dz=0.0):
    x = 0.168 * math.sin(th)
    z = float(ztop(x)) + dz
    p, d = bande(th, z + 0.01)
    p[2] = z
    return p, (d - np.array([0, 0, 0.75])) / np.linalg.norm(d - np.array([0, 0, 0.75]))


# Cette méthode permet de donner un point de la tranche (bord haut de la lame) en X, décalé de y, et sa normale.
def tranche(x, y=0.0, ny=0.0):
    n = np.array([0.0, ny, 1.0])
    return np.array([x, y, float(ztop(x))]), n / np.linalg.norm(n)


# Cette méthode permet de donner un point de la face avant de la lame (X, Z) et sa normale.
def face(x, z):
    return np.array([x, face_y(x, z), z]), np.array([0.0, -1.0, 0.0])


VEINES = []  # chaque veine : points (n, 3), normales, largeurs, reliefs, distance de couleur au départ, pointe au bout


# Cette méthode permet d'ajouter une veine à partir de points de contrôle (point, normale, largeur, relief),
# rééchantillonnés tous les PAS ; pointe : effilée au bout comme chair4.
def veine(ctrl, t0, pointe=True, nom="", debut=0.0):
    P = np.array([c[0] for c in ctrl], float)
    N = np.array([c[1] for c in ctrl], float)
    W = np.array([c[2] for c in ctrl], float)
    Hh = np.array([c[3] for c in ctrl], float)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    n = max(2, int(s[-1] / PAS) + 1)
    t = np.linspace(0, s[-1], n)
    Pi = np.c_[[np.interp(t, s, P[:, j]) for j in range(3)]].T
    Ni = np.c_[[np.interp(t, s, N[:, j]) for j in range(3)]].T
    Ni /= np.linalg.norm(Ni, axis=1, keepdims=True)
    Wi, Hi = np.interp(t, s, W), np.interp(t, s, Hh)
    if pointe:
        eff = np.clip((t[-1] - t) / L_TAPER, 0, 1) ** P_TAPER
        Wi = Wi * eff
    if debut > 0:  # départ fondu dans la veine mère (pas de bout plat) : de 0,45 à 1 sur la longueur « debut »
        Wi = Wi * (0.45 + 0.55 * lisse(t / debut))
    Hi = np.minimum(np.minimum(Hi, K_HW * Wi), H_MAX)
    VEINES.append({"P": Pi, "N": Ni, "W": Wi, "H": Hi, "t0": t0, "l": t, "nom": nom})
    return Pi, Ni, Wi, t


# Cette méthode permet de faire pousser une fille sur le bandage depuis un point (θ, z) : elle monte en biais
# (angle alpha au-dessus de l'horizontale, sens ±1 autour du manche) en s'enroulant, se fourche une fois vers 60 %
# et finit en pointes ; rien au-dessus de Z_DENSE.
def fille(th, z, sens, alpha, w0, L, t0, fourche=True):
    ctrl, l = [], 0.0
    a = math.radians(alpha)
    courbe = RNG.uniform(-1.5, 1.5)
    while l < L and z < Z_DENSE - 0.01:
        p, nrm = bande(th, z)
        w = w0 * (1 - 0.25 * l / L)
        ctrl.append((p, nrm, w, 0.42 * w))  # filles plus plates que la règle (pointes plaquées)
        a += courbe * 0.008
        th += sens * math.cos(a) * 0.008 / 0.17
        z += math.sin(a) * 0.008
        l += 0.008
    if len(ctrl) < 3:
        return
    veine(ctrl, t0, nom="fille")
    if fourche and len(ctrl) > 8:
        k = int(0.6 * len(ctrl))
        p = ctrl[k][0]
        th_k, z_k = math.atan2(p[0], -p[1]), p[2]
        fille(th_k, z_k, sens, alpha + 28, ctrl[k][2] * 0.65, L * 0.45, t0 + 0.6 * L, fourche=False)
        fille(th_k, z_k, sens, alpha - 22, ctrl[k][2] * 0.5, L * 0.35, t0 + 0.6 * L, fourche=False)


# ── 1. quatre grosses veines qui continuent les branches de chair et s'enroulent ──
VM = json.loads((D / "vers_manche.json").read_text(encoding="utf-8"))
for vm in VM:
    x = vm["x"]
    sg = -1 if x < 0 else 1
    zl = float(ztop(x))
    th0 = math.asin(max(-0.99, min(0.99, x / 0.168)))
    ctrl = [(*face(x, zl - 0.075), 0.088, 0.036), (*face(x, zl - 0.02), 0.090, 0.045)]
    p, nrm = levre(th0, 0.012)
    ctrl.append((p, nrm, 0.092, 0.05))
    ext = abs(x) > 0.1
    th_fin = sg * math.radians(205 if ext else 115)
    z_fin = (0.15 if ext else 0.21)
    n_ = 24
    l_tot = 0.0
    for k in range(1, n_ + 1):
        f = k / n_
        th = th0 + (th_fin - th0) * f
        z = zl + 0.035 + (z_fin - zl - 0.035) * f ** 1.3
        w = 0.092 if f < 0.35 else 0.092 - (0.092 - 0.055) * (f - 0.35) / 0.65
        pb, nb = bande(th, z)
        ctrl.append((pb, nb, w, min(K_HW * w, H_MAX)))
    Pi, Ni, Wi, t = veine(ctrl, 0.74, nom="grosse")
    # filles le long de la partie sur le bandage
    for l0 in np.arange(0.16, t[-1] - 0.08, 0.085):
        k = int(np.searchsorted(t, l0))
        q = Pi[k]
        fille(math.atan2(q[0], -q[1]), q[2] + 0.01, sg if RNG.random() < 0.6 else -sg, RNG.uniform(22, 40),
              Wi[k] * 0.65, RNG.uniform(0.22, 0.32), 0.74 + l0)
# ── 2. deux anneaux à cheval sur la lèvre, sur tout le tour, entrelacés ──
for sens, th_dep, ph in ((-1, math.radians(40), 0.0), (1, math.radians(-40), math.pi)):
    ctrl = []
    for k in range(0, 91):
        th = th_dep + sens * math.radians(4 * k)
        p, nrm = levre(th, 0.006 + 0.012 * math.sin(3 * th + ph))
        ctrl.append((p, nrm, 0.110, 0.05))
    Pi, Ni, Wi, t = veine(ctrl, 0.80, nom="anneau")
    for l0 in np.arange(0.10, t[-1] - 0.1, 0.11):
        k = int(np.searchsorted(t, l0))
        q = Pi[k]
        fille(math.atan2(q[0], -q[1]), q[2] + 0.04, sens if RNG.random() < 0.5 else -sens, RNG.uniform(20, 38),
              0.065, RNG.uniform(0.22, 0.30), 0.80 + l0 % 0.4)
# ── 2 bis. au dos, deux couches de plus au-dessus des anneaux : deux grosses veines ondulées qui se croisent en X
# (elles montent d'un côté et redescendent de l'autre), avec leurs filles ──
for sens, ph in ((1, 0.0), (-1, 1.7)):
    ctrl = []
    for k, f in enumerate(np.linspace(0, 1, 30)):
        th = math.radians(180 + sens * (-95 + 190 * f))
        zl = float(ztop(0.168 * math.sin(th)))
        z = zl + 0.035 + 0.075 * math.sin(math.pi * f) * (0.6 + 0.4 * math.sin(3 * f + ph))
        pb, nb = bande(th, z)
        ctrl.append((pb, nb, 0.095, 0.05))
    Pi, Ni, Wi, t = veine(ctrl, 0.95, nom="dos")
    for l0 in np.arange(0.06, t[-1] - 0.08, 0.075):
        k = int(np.searchsorted(t, l0))
        q = Pi[k]
        fille(math.atan2(q[0], -q[1]), q[2] + 0.02, sens if RNG.random() < 0.5 else -sens, RNG.uniform(20, 38),
              0.06, RNG.uniform(0.2, 0.28), 0.95 + l0)
# ── 2 ter. face arrière de la lame, sous la ligne (le pendant de la chair de la face avant) : quatre grosses veines qui
# descendent de l'anneau du dos en s'écartant, et deux qui longent le bord haut de part et d'autre du manche ──


# Cette méthode permet de donner un point de la face arrière de la lame (X, Z) et sa normale.
def dos_lame(x, z):
    return np.array([x, -face_y(x, z), z]), np.array([0.0, 1.0, 0.0])


for x0, x1 in ((-0.12, -0.24), (-0.04, -0.07), (0.04, 0.08), (0.12, 0.25)):
    th0 = math.pi - math.asin(max(-0.99, min(0.99, x0 / 0.168)))
    p, nrm = dos_lame(x0, float(ztop(x0)) - 0.004)  # départ sur la face arrière, sous l'anneau (pas de cône rentrant)
    ctrl = [(p, nrm, 0.092, 0.045)]
    zl = float(ztop(x0))
    for f in np.linspace(0.08, 1, 18):
        x = x0 + (x1 - x0) * f ** 1.4
        z = zl - 0.012 - 0.20 * f
        ctrl.append((*dos_lame(x, z), 0.092 - 0.03 * f, 0.045))
    veine(ctrl, 0.95, nom="dos")
for sx in (-1, 1):
    ctrl = [(*dos_lame(sx * x_, float(ztop(sx * x_)) - 0.05 + 0.004 * math.sin(x_ * 33)), 0.094 if x_ < 0.26 else 0.07, 0.05)
            for x_ in np.arange(0.06, 0.36, 0.012)]
    veine(ctrl, 0.95, nom="dos")
# ── 3. angles manche / bord de lame, de chaque côté ──
for sx in (-1, 1):
    # couchée sur la tranche, de l'intérieur du manche jusqu'à X 0,38 (pointe)
    ctrl = [(*tranche(sx * x_), 0.085 if abs(x_) < 0.32 else 0.07, 0.045) for x_ in np.arange(0.13, 0.385, 0.01)]
    veine(ctrl, 0.85, nom="tranche")
    # deux veines qui descendent du flanc en biais (côté face, côté dos) et s'étalent le long du bord
    for sy, th_deg in ((-1, 70), (1, 110)):
        ctrl = []
        pb, nb = bande(sx * math.radians(th_deg), float(ztop(sx * 0.168)) + 0.13)
        ctrl.append((pb, nb, 0.095, 0.05))
        pb2, nb2 = bande(sx * math.radians(85 if sy < 0 else 95), float(ztop(sx * 0.168)) + 0.06)
        ctrl.append((pb2, (nb2 + np.array([0, 0, 0.6])) / np.linalg.norm(nb2 + np.array([0, 0, 0.6])), 0.10, 0.05))
        for x_ in np.arange(0.20, 0.355, 0.012):
            ctrl.append((*tranche(sx * x_, sy * 0.032, sy * 0.45), 0.095 if x_ < 0.30 else 0.08, 0.05))
        veine(ctrl, 0.86, nom="biais", debut=0.06)
    # une troisième qui descend de plus haut sur le flanc, en s'enroulant, jusque dans l'angle
    ctrl = []
    for k, f in enumerate(np.linspace(0, 1, 16)):
        th = sx * math.radians(130 - 40 * f)
        z = float(ztop(sx * 0.168)) + 0.24 - 0.21 * f
        pb, nb = bande(th, z)
        ctrl.append((pb, nb, 0.06 + 0.03 * f, 0.045))
    ctrl.append((*tranche(sx * 0.22, 0.0), 0.09, 0.045))
    veine(ctrl, 0.88, pointe=True, nom="descente", debut=0.06)

# ── maillage : un anneau de section par point (dessus en dôme, dessous plat enfoncé), bouts fermés ──
NS_ = 14  # points du dessus
s_top = np.linspace(-1, 1, NS_)
verts, faces, cols, fib, uvp = [], [], [], [], []
for V in VEINES:
    P, N, W, H, l = V["P"], V["N"], V["W"], V["H"], V["l"]
    T = np.gradient(P, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-12
    B = np.cross(T, N)
    B /= np.linalg.norm(B, axis=1, keepdims=True) + 1e-12
    Nn = np.cross(B, T)
    i0 = len(verts)
    m = len(P)
    tcol = V["t0"] + l
    cb = np.where((tcol < 0.6)[:, None], C_BORD, C_BORD + (C_VIOL - C_BORD) * lisse((tcol - 0.6) / 0.6)[:, None])
    kb = lisse((0.03 - W) / 0.02)[:, None]
    col = np.clip((cb * (1 - kb) + C_BOUT * kb) * K_RAP, 0, 1)
    ring = NS_ + 2
    for k in range(m):
        w2, hk = max(W[k], 0.002) / 2, H[k]
        for s in s_top:
            prof = hk * (0.5 * (1 - abs(s)) ** 1.1 + 0.5 * (1 - s * s))  # toit de chair4 adouci (crête, flancs nets)
            verts.append(P[k] + B[k] * s * w2 + Nn[k] * (prof - BURY * (1 - 0.0)))
            cols.append(col[k])
            fib.append((l[k], s * w2))
            uvp.append(((s + 1) / 2 * 0.96 + 0.02, (l[k] % 0.5) / 0.5))
        for s in (1.0, -1.0):  # dessous, enfoncé dans le support
            verts.append(P[k] + B[k] * s * w2 * 0.9 - Nn[k] * BURY * 1.5)
            cols.append(col[k])
            fib.append((l[k], s * w2))
            uvp.append((0.01, (l[k] % 0.5) / 0.5))
    for k in range(m - 1):
        a, b = i0 + k * ring, i0 + (k + 1) * ring
        for j in range(ring):
            j2 = (j + 1) % ring
            faces.append((a + j, a + j2, b + j2))
            faces.append((a + j, b + j2, b + j))
    # bouts : éventail fermé
    for a, rev in ((i0, True), (i0 + (m - 1) * ring, False)):
        c = len(verts)
        verts.append(np.mean([verts[a + j] for j in range(ring)], axis=0))
        cols.append(cols[a])
        fib.append(fib[a])
        uvp.append(uvp[a])
        for j in range(ring):
            f_ = (c, a + (j + 1) % ring, a + j) if rev else (c, a + j, a + (j + 1) % ring)
            faces.append(f_)
verts, faces, cols = np.array(verts), np.array(faces), np.array(cols)
# carte de fibres en bande (u = travers de la veine, v = le long) : stries le long de l'axe, crête au milieu
nu_, nv_ = 128, 1024
uu, vv = np.meshgrid(np.linspace(0, 1, nu_), np.linspace(0, 1, nv_))
s_ = (uu - 0.02) / 0.96 * 2 - 1
bruit = ndi.gaussian_filter(RNG.standard_normal((nv_, nu_)), (30, 1.5), mode="wrap")
bruit /= bruit.std() + 1e-9
Tf = 0.5 + 0.07 * np.tanh(1.2 * bruit) + 0.03 * np.cos(np.pi * 4 * s_)
crete = np.clip(1 - np.abs(s_), 0, 1)
img = np.dstack([Tf, np.ones_like(Tf), crete])
Image.fromarray((np.clip(img[::-1], 0, 1) * 255).round().astype(np.uint8)).save(D / "veines_manche_fibres.png")
lin = lambda a: np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
np.savez_compressed(D / "veines_manche.npz", v=verts.astype(np.float32), f=faces.astype(np.int32),
                    couleur=lin(cols).astype(np.float32), rugo=np.full(len(verts), 0.52, np.float32),
                    fib=np.array(fib, np.float32), uvp=np.array(uvp, np.float32))
# mesures
noms = [V["nom"] for V in VEINES]
pts_all = np.concatenate([V["P"] for V in VEINES])
info = {"veines": len(VEINES), "par_type": {n: noms.count(n) for n in sorted(set(noms))},
        "triangles": int(len(faces)), "z_max_axes": round(float(pts_all[:, 2].max()), 3),
        "z_max_maillage": round(float(verts[:, 2].max()), 3), "marge_sous_PriseBasse": round(Z_PB - float(verts[:, 2].max()), 3),
        "relief_max": round(float(max(V["H"].max() for V in VEINES)), 4),
        "largeur_a_la_ligne": {n: round(float(max(V["W"].max() for V in VEINES if V["nom"] == n)), 3)
                               for n in ("grosse", "anneau", "dos", "tranche", "biais", "descente")}}
(D / "veines_manche.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
print("VEINES_J10", json.dumps(info, ensure_ascii=False))
