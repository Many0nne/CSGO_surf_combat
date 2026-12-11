# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 12 : finition (parti de J10). Face et côtés traités comme le dos : tresse de quatre
# veines rondes, distinctes, entrelacées (plus de bande plate) ; filles nées seulement sur le dessus de la tresse, depuis
# l'axe de la mère (aucune cheville) ; plus de veine « descente » (pointes dressées) ; couleur du collier = celle des
# branches de chair au point de contact ; tresse du dos plus large (0,09) et plus basse ; racines du dos variées.
#   uv run jonction12_veines.py   → jonction/J12/veines_manche.npz, veines_manche_fibres.png, veines_manche.json
import json
import math
import os
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
D = ICI / "jonction" / "J12"
D.mkdir(parents=True, exist_ok=True)
MJ = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))
HX, HZ = np.array(MJ["haut_lame"]["X"]), np.array(MJ["haut_lame"]["Z"])
Z_PB = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["empties"]["PriseBasse"]["loc"][2]
PG, PD = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
K_HW, H_MAX, L_TAPER, P_TAPER = 0.6, 0.055, 0.16, 0.75  # effilement des pointes sur 0,16 (les filles maigrissent déjà sur toute leur longueur)
PAS = 0.004
BURY = 0.016  # le dessous de la veine est enfoncé dans son support (les pointes y plongent)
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
RHO = ndi.gaussian_filter(ndi.maximum_filter(RHO, size=(5, 5), mode=("nearest", "wrap")), (2.0, 2.0), mode=("nearest", "wrap"))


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


NIV = {}  # filles par niveau de fourche
CURL_SG = [1.0]  # sens de courbure du bout, alterné d'une veine à l'autre
C_MASSE = np.array([0.1432, 0.0646, 0.1110])  # branches de chair au point de contact (moyenne des quatre, J10)
TC_MASSE = 0.74
VEINES = []  # chaque veine : points (n, 3), normales, largeurs, reliefs, couleur (distance) par point


# Cette méthode permet d'ajouter une veine à partir de points de contrôle (point, normale, largeur, relief),
# rééchantillonnés tous les PAS ; pointe : effilée au bout comme chair4 ; prog : maigrit sur toute sa longueur (jusqu'à
# 30 % de sa largeur de départ) ; tc : distance de couleur au départ et au bout (rouge → bordeaux → violet).
def veine(ctrl, tc, pointe=True, nom="", debut=0.0, prog=False):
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
    if prog:
        Wi = Wi * (1 - 0.7 * t / max(t[-1], 1e-6))
    if pointe:
        Wi = Wi * np.clip((t[-1] - t) / L_TAPER, 0, 1) ** P_TAPER
    if debut > 0:  # départ fondu dans la veine mère (pas de bout plat)
        Wi = Wi * (0.45 + 0.55 * lisse(t / debut))
    if nom == "fille":  # départ enfoui dans la mère, qui s'élargit sur 0,03
        Wi = Wi * (0.7 + 0.3 * lisse(t / 0.03))
    if pointe and t[-1] > 0.06:
        Tg = np.gradient(Pi, axis=0)
        Tg /= np.linalg.norm(Tg, axis=1, keepdims=True) + 1e-12
        Bg = np.cross(Tg, Ni)
        Bg /= np.linalg.norm(Bg, axis=1, keepdims=True) + 1e-12
        u_ = np.clip((t - (t[-1] - 0.12)) / 0.12, 0, 1)
        Pi = Pi + Bg * (CURL_SG[0] * 0.05 * u_ ** 2)[:, None]
        k10 = int(np.searchsorted(t, t[-1] - 0.10))
        sg_ = Pi[k10:]
        arc_ = float(np.linalg.norm(np.diff(sg_, axis=0), axis=1).sum())
        if arc_ > 0 and np.linalg.norm(sg_[-1] - sg_[0]) / arc_ > 0.99:  # la courbure annulait celle de la veine
            Pi = Pi + Bg * (-CURL_SG[0] * 0.10 * u_ ** 2)[:, None]
        CURL_SG[0] = -CURL_SG[0]
    Hi = np.minimum(np.minimum(Hi, K_HW * Wi), H_MAX)
    tcol = tc[0] + (tc[1] - tc[0]) * t / max(t[-1], 1e-6)
    VEINES.append({"P": Pi, "N": Ni, "W": Wi, "H": Hi, "tc": tcol, "l": t, "nom": nom, "pointe": pointe})
    return Pi, Ni, Wi, t


# Cette méthode permet de faire pousser une fille sur le bandage depuis (θ, z) : longue (L), sinueuse (courbure
# qui dérive lentement), couchée, presque à l'horizontale (alpha au-dessus de l'horizontale, sens ±1 autour du manche),
# maigrit sur toute sa longueur ; une fourche vers 45 % (et une seconde vers 75 % au premier niveau) ; couleur de tc0 au
# violet des pointes ; elle reste entre la ligne et Z_DENSE.
def fille(th, z, sens, alpha, w0, L, tc0, niveau=0):
    ctrl, l = [], 0.0
    a = math.radians(alpha)
    cv = RNG.uniform(-4, 4)
    while l < L:
        p, nrm = bande(th, z)
        ctrl.append((p, nrm, w0, 0.5 * w0))
        cv = float(np.clip(cv + RNG.normal(0, 2.0), -9, 9))
        a += cv * 0.008
        zl = float(ztop(0.168 * math.sin(th)))
        if z > Z_DENSE - 0.04:
            a -= 0.08
        if z < zl + 0.04:
            a += 0.08
        a = float(np.clip(a, math.radians(-30), math.radians(40)))
        th += sens * math.cos(a) * 0.008 / 0.17
        z += math.sin(a) * 0.008
        l += 0.008
    if len(ctrl) < 15:  # rien de plus court que 0,12 (pas de moignon en épine)
        return
    tc1 = tc0 + 0.6
    veine(ctrl, (tc0, tc1), nom="fille", prog=True)
    NIV[niveau] = NIV.get(niveau, 0) + 1
    if niveau < 2:
        for fr, da, kw, kl in ((0.40, 26, 0.75, 0.65), (0.70, -22, 0.6, 0.55)) if niveau == 0 else ((0.45, 24, 0.7, 0.7),):
            k = int(fr * len(ctrl))
            p = ctrl[k][0]
            fille(math.atan2(p[0], -p[1]), p[2], sens, math.degrees(math.atan2(math.sin(a), 1)) + da,
                  w0 * (1 - 0.7 * fr) * kw / 0.75, L * kl, tc0 + (tc1 - tc0) * fr, niveau + 1)


# Cette méthode permet de donner un point de la face arrière de la lame (X, Z) et sa normale.
def dos_lame(x, z):
    return np.array([x, -face_y(x, z), z]), np.array([0.0, 1.0, 0.0])


# Cette méthode permet de faire descendre une veine sur la face arrière de la lame, en biais, en ondulant comme les
# veines autour de l'œil, qui maigrit sur toute sa longueur et se fourche une fois vers 55 %.
def veine_dos(x0, z0, dx, dz, w0, L, tc0, ph, niveau=0):
    ctrl, n = [], max(6, int(L / 0.01))
    d = np.array([dx, dz]) / math.hypot(dx, dz)
    nrm_ = np.array([-d[1], d[0]])
    for k in range(n + 1):
        f = k / n
        q = np.array([x0, z0]) + d * L * f + nrm_ * 0.012 * math.sin(2 * math.pi * 1.0 * f + ph) * min(1, 4 * f)
        ctrl.append((*dos_lame(q[0], q[1]), w0, 0.5 * w0))
    veine(ctrl, (tc0, tc0 + 0.5), nom="dos_face", prog=True)
    if niveau == 0:
        k = int(0.55 * n)
        p = ctrl[k][0]
        rot = math.radians(30 if dx > 0 else -30)
        d2 = (d[0] * math.cos(rot) - d[1] * math.sin(rot), d[0] * math.sin(rot) + d[1] * math.cos(rot))
        veine_dos(p[0], p[2], d2[0], d2[1], w0 * 0.55, L * 0.5, tc0 + 0.27, ph + 1.3, 1)


# ── 1. quatre grosses veines qui continuent les branches de chair, montent et passent sous la tresse ──
VM = json.loads((ICI / "jonction" / "J10" / "vers_manche.json").read_text(encoding="utf-8"))
for vm in VM:
    x = vm["x"]
    sg = -1 if x < 0 else 1
    zl = float(ztop(x))
    th0 = math.asin(max(-0.99, min(0.99, x / 0.168)))
    ctrl = [(*face(x, zl - 0.075), 0.088, 0.036), (*face(x, zl - 0.02), 0.090, 0.045)]
    p, nrm = levre(th0, 0.012)
    ctrl.append((p, nrm, 0.092, 0.05))
    ext = abs(x) > 0.1
    th_fin = sg * math.radians(200 if ext else 115)
    z_fin = (0.14 if ext else 0.19)
    for k in range(1, 25):
        f = k / 24
        th = th0 + (th_fin - th0) * f
        z = zl + 0.035 + (z_fin - zl - 0.035) * f ** 1.3
        w = 0.092 if f < 0.35 else 0.092 - (0.092 - 0.06) * (f - 0.35) / 0.65
        pb, nb = bande(th, z)
        ctrl.append((pb, nb, w, min(K_HW * w, H_MAX)))
    veine(ctrl, (TC_MASSE, TC_MASSE + 0.12), nom="grosse")


# Cette méthode permet de poser une tresse de quatre grosses veines rondes et distinctes autour du manche, centrée sur
# l'angle th_c (étendue en degrés), qui se croisent en ondulant à cheval sur la lèvre ; les filles ne partent que de
# la veine la plus haute, depuis son axe (départ dans la mère, aucune cheville).
def tresse(th_c, etendue, w0, z0, dz, ph0, tc0, nom):
    for kk in range(4):
        sens = 1 if kk % 2 == 0 else -1
        ctrl = []
        for f in np.linspace(0, 1, 44):
            th = th_c + sens * (f - 0.5) * math.radians(etendue)
            zl = float(ztop(0.168 * math.sin(th)))
            z = zl + z0 + dz * kk + 0.028 * math.sin(2 * math.pi * 1.25 * f + kk * math.pi / 2 + ph0)
            pb, nb = bande(th, z)
            w = w0 if 0.08 < f < 0.92 else w0 * (0.5 + 0.5 * lisse(min(f, 1 - f) / 0.08))
            ctrl.append((pb, nb, w, min(K_HW * w, H_MAX)))
        Pi, Ni, Wi, t = veine(ctrl, (tc0, tc0 + 0.06), nom=nom)
        if kk == 3:
            for l0 in np.arange(0.10, t[-1] - 0.12, 0.13):
                k = int(np.searchsorted(t, l0))
                q = Pi[k]
                fille(math.atan2(q[0], -q[1]), q[2], sens if RNG.random() < 0.5 else -sens, RNG.uniform(5, 22),
                      0.055, RNG.uniform(0.24, 0.32), tc0 + 0.06)


# ── 2. face et côtés : tresse de quatre veines rondes, comme au dos (plus de bande plate) ──
tresse(0.0, 250, 0.088, 0.006, 0.026, 0.9, TC_MASSE + 0.02, "tresse_face")
# ── 3. dos : tresse de quatre veines, plus large et plaquée plus bas ──
tresse(math.pi, 235, 0.090, 0.004, 0.026, 0.0, TC_MASSE + 0.03, "tresse")
# ── 4. face arrière de la lame : racines qui descendent en biais en ondulant (longueurs et angles variés), et deux
# veines qui longent le bord haut ──
RR = np.random.default_rng(1212)
for x0 in (-0.16, -0.10, -0.035, 0.03, 0.095, 0.155):
    dx = float(np.sign(x0) * RR.uniform(0.1, 0.9))
    veine_dos(x0, float(ztop(x0)) - 0.006, dx, -1.0, 0.110, float(RR.uniform(0.20, 0.34)), 0.80, float(RR.uniform(0, 6.3)))
for sx in (-1, 1):
    ctrl = [(*dos_lame(sx * x_, float(ztop(sx * x_)) - 0.05 + 0.006 * math.sin(x_ * 33)), 0.100, 0.05)
            for x_ in np.arange(0.06, 0.38, 0.012)]
    veine(ctrl, (0.78, 1.2), nom="bord_dos", prog=True)
# ── 5. angles manche / bord de lame : deux veines en biais (côté face, côté dos) qui partent sous la tresse et couvrent
# la tranche ──
for sx in (-1, 1):
    for sy, th_deg in ((-1, 75), (1, 105)):
        ctrl = []
        pb, nb = bande(sx * math.radians(th_deg), float(ztop(sx * 0.168)) + 0.07)
        ctrl.append((pb, nb, 0.09, 0.045))
        pb2, nb2 = bande(sx * math.radians(85 if sy < 0 else 95), float(ztop(sx * 0.168)) + 0.035)
        ctrl.append((pb2, (nb2 + np.array([0, 0, 0.6])) / np.linalg.norm(nb2 + np.array([0, 0, 0.6])), 0.10, 0.05))
        for x_ in np.arange(0.20, 0.345, 0.012):
            ctrl.append((*tranche(sx * x_, sy * 0.024, sy * 0.55), 0.10, 0.05))
        veine(ctrl, (TC_MASSE + 0.02, TC_MASSE + 0.4), nom="biais", prog=True)

# Préparation Roblox : avec J12_COURBES=<fichier.npz>, écrit les axes des veines (point, normale, largeur, relief,
# couleur, abscisse) pour la version basse (roblox1_veines.py) et s'arrête sans réécrire les livrables de J12.
if os.environ.get("J12_COURBES"):
    np.savez_compressed(os.environ["J12_COURBES"], n=np.array([len(V["P"]) for V in VEINES]),
                        P=np.concatenate([V["P"] for V in VEINES]), N=np.concatenate([V["N"] for V in VEINES]),
                        W=np.concatenate([V["W"] for V in VEINES]), H=np.concatenate([V["H"] for V in VEINES]),
                        tc=np.concatenate([V["tc"] for V in VEINES]), l=np.concatenate([V["l"] for V in VEINES]),
                        pointe=np.array([V["pointe"] for V in VEINES]), nom=np.array([V["nom"] for V in VEINES]),
                        consts=np.array([BURY, TC_MASSE, *C_MASSE, *C_VIOL, *C_BOUT]))
    print("COURBES", len(VEINES))
    raise SystemExit(0)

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
    tcol = V["tc"]
    cb = C_MASSE + (C_VIOL - C_MASSE) * lisse((tcol - TC_MASSE) / 0.55)[:, None]
    kb = lisse((0.025 - W) / 0.02)[:, None]
    col = np.clip(cb * (1 - kb) + C_BOUT * kb, 0, 1)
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
        ctr = np.mean([verts[a + j] for j in range(ring)], axis=0)
        kk = 0 if rev else m - 1
        verts.append(ctr + (-T[kk] if rev else T[kk]) * 0.35 * max(W[kk], 0.002))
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
Tf = 0.5 + 0.012 * np.tanh(1.2 * bruit)  # fibres rares et douces, comme les veines de la lame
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
                               for n in ("grosse", "tresse_face", "tresse", "dos_face", "bord_dos", "biais")}}
# pointes droites : bouts dont les 0,10 derniers sont rectilignes (corde / longueur > 0,995) ; filles de premier niveau
droites, bouts = 0, 0
for V in VEINES:
    if not V["pointe"] or V["l"][-1] < 0.12:
        continue
    bouts += 1
    k = int(np.searchsorted(V["l"], V["l"][-1] - 0.10))
    seg = V["P"][k:]
    arc = float(np.linalg.norm(np.diff(seg, axis=0), axis=1).sum())
    if arc > 0 and np.linalg.norm(seg[-1] - seg[0]) / arc > 0.995:
        droites += 1
        print("POINTE_DROITE", V["nom"], round(float(V["l"][-1]), 3), np.round(V["P"][-1], 3).tolist())
info["pointes"] = {"bouts_de_plus_de_0_12": bouts, "pointes_droites": droites,
                   "filles_par_niveau": NIV}
(D / "veines_manche.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
print("VEINES_J12", json.dumps(info, ensure_ascii=False))
