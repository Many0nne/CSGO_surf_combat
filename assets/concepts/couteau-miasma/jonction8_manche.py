# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Jonction (#694), étape 2 reprise 8 : les veines enroulées sur le bas du manche (second objet, VeinesManche), faites
# par le même code que la chair : l'arbre de jonction8_axes.py (manche_arbre.json, coordonnées déroulées s = R θ, z)
# est posé par chair4.cordons (mêmes disques, section en toit des veines, règle relief ≤ 0,6 × largeur, effilement des
# pointes sur 0,13), puis replié sur le bandage. Au pied, chaque veine part de la face de la lame (sous la lèvre, où la
# chair la laisse) et passe la lèvre par un congé plein. Couleur : formule des veines de chair4 (bordeaux → violet avec
# la distance, bouts plus sombres), recalée sur la couleur de la chair au point de passage ; rugosité, zone et carte de
# fibres comme la chair (la matière de rendu est une copie de « Chair » avec cette carte).
#   uv run jonction8_manche.py A|B   → jonction/J8<V>/veines_manche.npz, veines_manche_fibres.png, veines_manche.json
import json
import math
import os
import sys
from pathlib import Path

os.environ.setdefault("CHAIR_5", "1")
os.environ.setdefault("CHAIR4_VAR", "B")

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from scipy import ndimage as ndi  # noqa: E402

import chair4  # noqa: E402

ICI = Path(__file__).parent
VAR = sys.argv[1] if len(sys.argv) > 1 else "A"
NOMV = VAR if VAR.startswith("J") else f"J8{VAR}"  # « A » → J8A ; un nom complet (J9) tel quel
D = ICI / "jonction" / NOMV
DC = ICI / "chair" / NOMV
A = json.loads((D / "manche_arbre.json").read_text(encoding="utf-8"))
FORME = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
OC = FORME["globe"]["centre"]
MJ = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))
HX, HZ = np.array(MJ["haut_lame"]["X"]), np.array(MJ["haut_lame"]["Z"])
R_B = 0.168
PER = 2 * math.pi * R_B
G, G_T = 0.004, 0.002
W_R = 0.12  # hauteur du congé sous la lèvre du bandage (long et doux : la marche lame / bandage fait jusqu'à 0,12)
lisse = chair4.lisse


# Cette méthode permet de donner Z du haut de la lame (pied du bandage) à l'abscisse X.
def ztop(x):
    return np.interp(x, HX, HZ)


# ── face de la lame (Y le plus petit) sur une grille fine près du manche ──
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
FX, FZ = np.arange(-0.30, 0.30, 0.004), np.arange(-0.25, 0.20, 0.004)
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
FAV = np.where(np.isfinite(FAV), FAV, -0.10)


# Cette méthode permet de donner Y de la face avant de la lame en (X, Z) (tableaux).
def face_y(x, z):
    return ndi.map_coordinates(FAV, [(z - FZ[0]) / 0.004, (x - FX[0]) / 0.004], order=1, mode="nearest")


# ── rayon extérieur du bandage en (θ, z) (bandes enroulées, chevauchements compris), lissé ──
TH = np.arange(-math.pi, math.pi, G / R_B)
ZB = np.arange(-0.12, 0.62, G)
RHO = np.zeros((len(ZB), len(TH)))
bv = np.array([v for p in MJ["Bande"]["parts"] for v in p["verts"]], float)
bf, off = [], 0
for p in MJ["Bande"]["parts"]:
    for f in p["faces"]:
        for k in range(1, len(f) - 1):
            bf.append((f[0] + off, f[k] + off, f[k + 1] + off))
    off += len(p["verts"])
bth = np.arctan2(bv[:, 0], -bv[:, 1])
brh = np.hypot(bv[:, 0], bv[:, 1])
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
# enveloppe lissée : les veines passent par-dessus les marches des bandes (sans marche ni enfoncement)
RHO = ndi.gaussian_filter(ndi.maximum_filter(RHO, size=(9, 9), mode=("nearest", "wrap")), (3.0, 3.0),
                          mode=("nearest", "wrap"))


# Cette méthode permet de donner le rayon extérieur du bandage en (θ, z) (tableaux).
def rho(th, z):
    return ndi.map_coordinates(RHO, [(z - ZB[0]) / G, ((th + math.pi) % (2 * math.pi)) / (G / R_B)], order=1,
                               mode="grid-wrap")


# ── arbre : points (s, z), rayon effilé, relief, direction, distance de couleur ──
br, nds = A["branches"], A["noeuds"]
enfants = {}
for nom, b in br.items():
    enfants.setdefault(b["depuis"], []).append(nom)


# Cette méthode permet de donner la longueur restante jusqu'à la pointe la plus lointaine depuis le bout d'une branche.
def reste_bout(nom):
    m = 0.0
    for e in enfants.get(nom + ">", []):
        m = max(m, longueur(e) + reste_bout(e))
    return m


# Cette méthode permet de mesurer la longueur d'une branche (depuis son nœud de départ).
def longueur(nom):
    p = np.array([nds[br[nom]["depuis"]][:2]] + [q[:2] for q in br[nom]["pts"]])
    return float(np.hypot(*np.diff(p, axis=0).T).sum())


# distance de couleur au passage de la lèvre : celle de la chair (dist_veines) au point de passage, sur la face
info_c = {}
dist_v = np.load(DC / "dist_veines.npy")
dense = np.load(DC / "bourrelet_dense.npz")
dv, da = dense["verts"], dense["att"]
U0C, V0C = -1.30, -3.30
racines = [n for n in nds if n.endswith("0") and n[:-1] in br]
t0 = {}
for r_ in racines:
    s0, z0, w0 = nds[r_]
    x0 = R_B * math.sin(s0 / R_B)
    u, v = x0 - OC[0], float(ztop(x0)) - 0.03 - OC[2]
    j, i = int(round((v - V0C) / 0.004)), int(round((u - U0C) / 0.004))
    win = dist_v[max(j - 3, 0):j + 4, max(i - 3, 0):i + 4]
    t0[r_] = float(np.median(win[win >= 0])) if (win >= 0).any() else 0.9
    near = (np.abs(dv[:, 0] - u) < 0.012) & (np.abs(dv[:, 1] - v) < 0.012) & (dv[:, 2] > 0.008)
    info_c[r_] = {"t": round(t0[r_], 3), "couleur_chair": da[near, :3].mean(0).round(4).tolist() if near.any() else None}

P, R, H, T, Dp = [], [], [], [], []


# Cette méthode permet de poser les points d'une branche puis de ses enfants : rayon effilé sur la fin (comme chair4 :
# (reste / L_TAPER)^P_TAPER), relief plafonné par la règle des veines, distance de couleur cumulée le long du chemin.
def poser(nom, t_dep):
    b = br[nom]
    pts = np.array([nds[b["depuis"]][:3]] + [q[:3] for q in b["pts"]], float)
    seg = np.r_[0, np.cumsum(np.hypot(*np.diff(pts[:, :2], axis=0).T))]
    rb = reste_bout(nom)
    hh = np.array([b["pts"][0][3]] + [q[3] for q in b["pts"]])
    for k in range(len(pts)):
        reste = seg[-1] - seg[k] + rb
        eff = np.clip(reste / chair4.L_TAPER, 0, 1) ** chair4.P_TAPER
        r = pts[k, 2] / 2 * eff
        d = pts[min(k + 1, len(pts) - 1), :2] - pts[max(k - 1, 0), :2]
        P.append(pts[k, :2])
        R.append(r)
        H.append(min(hh[k], chair4.K_HW * 2 * r))
        T.append(d / (np.linalg.norm(d) + 1e-9))
        Dp.append(t_dep + seg[k])
    for e in enfants.get(nom + ">", []):
        poser(e, t_dep + seg[-1])
    # reprise 9 : filles nées le long de la branche (anneaux), à la distance de couleur de leur point de naissance
    for n_, b_ in A.get("sur_branche", {}).items():
        if b_ == nom:
            k_ = int(np.argmin(np.hypot(*(pts[:, :2] - np.array(nds[n_][:2])).T)))
            for e in enfants.get(n_, []):
                poser(e, t_dep + seg[k_])


for r_ in racines:
    for e in enfants.get(r_, []):
        poser(e, t0[r_])
P, R, H, T, Dp = map(np.array, (P, R, H, T, Dp))
# recouvrement sous la lèvre : un peu plus fin que la veine de chair qui finit là (cachée dedans, sans scintillement)
x_p = R_B * np.sin(P[:, 0] / R_B)
sous = P[:, 1] < ztop(x_p) - 0.012
R[sous] *= 0.96
H[sous] *= 0.94
# ── grille déroulée (périodique en s) : disques posés sur une grille élargie, puis repliée ──
NS = int(round(PER / G))
s_c = -PER / 2 + np.arange(NS) * G
z_c = np.arange(-0.12, 0.60, G)
pad = 0.08
dup = [P + [k * PER, 0] for k in (-1, 0, 1)]
Pd = np.concatenate(dup)
keep = (Pd[:, 0] > -PER / 2 - pad) & (Pd[:, 0] < PER / 2 + pad)
prep = {"uv": Pd[keep], "r": np.tile(R, 3)[keep], "H": np.tile(H, 3)[keep], "t": np.tile(T, (3, 1))[keep],
        "dp": np.tile(Dp, 3)[keep], "dome": np.zeros(keep.sum(), bool), "lparam": np.full(keep.sum(), -1.0)}
npad = int(round(pad / G_T))
sf = -PER / 2 - pad + np.arange(int(round((PER + 2 * pad) / G_T))) * G_T
zf = z_c[0] + np.arange((len(z_c) - 1) * 2 + 1) * G_T
UF, VF = np.meshgrid(sf, zf)
Hf, Ac, Wf, Df, Tx, Ty, Cu, Cv = chair4.cordons(prep, UF, VF, G_T)
sl = slice(npad, npad + 2 * NS)
Hf, Ac, Wf, Df, Tx, Ty, Cu, Cv = (a[:, sl] for a in (Hf, Ac, Wf, Df, Tx, Ty, Cu, Cv))
UF, VF = UF[:, sl], VF[:, sl]
# maillage sur la grille fine (0,002) : les veines du bandage sont fines (0,02 à 0,06), la grille de 0,004 les dentelait
Hc = ndi.gaussian_filter(Hf, 1.2, mode=("nearest", "wrap"))
h = Hc.copy()
SS, ZZ = UF, VF
Wc, Dc = Wf, Df
NS, G, z_c = UF.shape[1], G_T, VF[:, 0]
# ── surface de pose : bandage au-dessus de la lèvre, congé plein sous la lèvre (devant seulement) ──
th = SS / R_B
xc = R_B * np.sin(th)
zt = ztop(xc)
rb_ = rho(th, np.maximum(ZZ, zt)) - 0.001
yb = -rb_ * np.cos(th)
devant = np.abs(th) < 1.1
t_c = np.clip((ZZ - (zt - W_R)) / W_R, 0, 1)
yf = face_y(xc, ZZ)
TOUR = bool(A.get("conge_tour"))  # reprise 9 : congé sur tout le tour (dos : face arrière, symétrique ; côtés : dans
if TOUR:  # l'épaisseur de la lame, la veine descend droit et s'y enfonce)
    yf = np.where(np.cos(th) >= 0, yf, -yf)
    yf = np.where(np.abs(yb) < np.abs(yf), yb, yf)
    devant = np.ones_like(devant)
y_conge = yf + (yb - yf) * t_c * t_c * (3 - 2 * t_c)  # tangent à la face en bas, au bandage en haut
x_conge = (R_B + (rb_ - R_B) * t_c) * np.sin(th)
sur_bande = ZZ >= zt
Px = np.where(sur_bande, rb_ * np.sin(th), x_conge)
Py = np.where(sur_bande, yb, y_conge)
Pz = ZZ.copy()
valide = sur_bande | (devant & (ZZ >= zt - W_R - 0.03))
Pt = np.dstack([Px, Py, Pz])
ds_ = (np.roll(Pt, -1, axis=1) - np.roll(Pt, 1, axis=1))
dz_ = np.gradient(Pt, axis=0)
N = np.cross(ds_, dz_)
N /= np.linalg.norm(N, axis=2, keepdims=True) + 1e-12
# orientation vers l'extérieur (rayon sur le bandage, −Y sur la face)
ext = np.dstack([np.sin(th), -np.cos(th), np.zeros_like(th)])
N = np.where((np.einsum("ijk,ijk->ij", N, ext) < 0)[..., None], -N, N)
h = h * valide
# ── maillage : deux triangles par case, jupe enfoncée au bord (dans la lame sous la lèvre), périodique en s ──
dom0 = h > 0.0015
dom = dom0.copy()
for _ in range(2):  # deux cases de plus autour des veines (périodique en s) : le bord passe sous le bandage
    d_ = dom.copy()
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            d_ |= np.roll(np.roll(dom, di, axis=1), dj, axis=0)
    dom = d_
large = dom & valide
dom &= valide
# décalage continu : hors des veines, la surface passe sous le bandage (−0,005) ; le bord de la veine est la ligne où
# elle ressort, lisse (une jupe coupée au seuil donnait des dents de scie de la taille de la grille)
off = h - 0.016 * (1 - np.clip(h / 0.012, 0, 1))
V3 = Pt + N * off[..., None]
idx = -np.ones(h.shape, int)
idx[large] = np.arange(large.sum())
verts = V3[large]
nxt = np.roll(np.arange(NS), -1)
q = large[:-1, :] & large[1:, :] & large[:-1, nxt] & large[1:, nxt]
q &= dom[:-1, :] | dom[1:, :] | dom[:-1, nxt] | dom[1:, nxt]
jj, ii = np.nonzero(q)
i0, i1, i2, i3 = idx[jj, ii], idx[jj, nxt[ii]], idx[jj + 1, nxt[ii]], idx[jj + 1, ii]
faces = np.r_[np.c_[i0, i1, i2], np.c_[i0, i2, i3]]
# ── couleur (formule des veines de chair4, avant le gain de la matière) ──
t = Dc
c_bras = np.where((t < 0.6)[..., None],
                  chair4.C_COLL + (chair4.C_BORD - chair4.C_COLL) * lisse((t - chair4.FONTE) / (0.6 - chair4.FONTE))[..., None],
                  chair4.C_BORD + (chair4.C_VIOL - chair4.C_BORD) * lisse((t - 0.6) / 0.6)[..., None])
cord = Hc > 0.0015
_, ind = ndi.distance_transform_edt(~cord, return_indices=True)
w_loc = np.where(cord, Wc, Wc[ind[0], ind[1]])
k_bout = lisse((0.03 - w_loc) / 0.02)[..., None]
col = c_bras * (1 - k_bout) + chair4.C_BOUT * k_bout
# recalage sur la chair au point de passage (même formule ; écart dû au fondu de la chair près de la paupière)
rap = []
for r_, ic in info_c.items():
    if ic["couleur_chair"] is None:
        continue
    s0, z0, _ = nds[r_]
    j, i = int(round((float(ztop(R_B * math.sin(s0 / R_B))) - 0.0 - z_c[0]) / G)), int(round((s0 + PER / 2) / G)) % NS
    cf = col[j, i]
    rap.append(np.array(ic["couleur_chair"]) / np.maximum(cf, 1e-4))
k_rap = np.clip(np.median(rap, axis=0), 0.75, 1.33) if rap else np.ones(3)
col = np.clip(col * k_rap, 0, 1)
_, ind = ndi.distance_transform_edt(~dom0, return_indices=True)
colv = col[ind[0], ind[1]][large]
# ── carte de fibres (comme chair4.poser) : stries le long des veines, sillons, crête ──
crete = np.where(Hf > 0, np.clip(1 - np.abs(Ac), 0, 1), 0.0)
C_ = (Hf > 0) * (Tx * Tx - Ty * Ty)
S_ = (Hf > 0) * 2 * Tx * Ty
sig = 0.012 / G_T
C_, S_ = ndi.gaussian_filter(C_, sig, mode=("nearest", "wrap")), ndi.gaussian_filter(S_, sig, mode=("nearest", "wrap"))
thf = 0.5 * np.arctan2(S_, C_)
zone_f = Hf > 0
Tf = chair4.fibres(np.cos(thf), np.sin(thf), zone_f, G_T, 11)
n_s = np.clip(Wf / 0.011, 1.0, 6.5)
a_s = ((UF - Cu) * -np.sin(thf) + (VF - Cv) * np.cos(thf)) / np.maximum(Wf / 2, 1e-4) + 0.08 * chair4.bruit(UF.shape, 0.03, G_T, 31)
f_s = 0.5 + 0.5 * np.cos(np.pi * n_s * a_s)
w_s = ndi.gaussian_filter(((Hf > 0) & (Wf < 0.075) & (Wf > 0.008)).astype(float), 2.0)
Tf = np.where(Hf > 0, Tf + w_s * 0.2 * (0.30 * (f_s - 0.5) * 2 - (Tf - 0.5) * 0.4), Tf)
img = np.dstack([Tf, np.ones_like(Tf), crete])
Image.fromarray((np.clip(img[::-1], 0, 1) * 255).round().astype(np.uint8)).save(D / "veines_manche_fibres.png")
plan = {"u_min": float(UF[0, 0] - G_T / 2), "v_min": float(VF[0, 0] - G_T / 2), "lu": float(UF.shape[1] * G_T),
        "lv": float(UF.shape[0] * G_T)}
uvp = np.c_[(SS[large] - plan["u_min"]) / plan["lu"], (ZZ[large] - plan["v_min"]) / plan["lv"]]
lin = lambda a: np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
fibv = np.c_[SS[large], ZZ[large]]
if A.get("dos_lame"):  # reprise 9 : veines le long du bord haut de la lame au dos (face arrière), même code cordons
    pg_, pd_ = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
    ztop_e = lambda x: np.where(x < HX[0], np.polyval(pg_, x), np.where(x > HX[-1], np.polyval(pd_, x), np.interp(x, HX, HZ)))
    Pq, Rq, Hq, Tq, Dq = [], [], [], [], []
    for pts_ in A["dos_lame"]:
        q_ = np.array(pts_, float)
        sg = np.r_[0, np.cumsum(np.hypot(*np.diff(q_[:, :2], axis=0).T))]
        for k in range(len(q_)):
            eff = np.clip((sg[-1] - sg[k]) / chair4.L_TAPER, 0, 1) ** chair4.P_TAPER
            r = q_[k, 2] / 2 * eff
            d = q_[min(k + 1, len(q_) - 1), :2] - q_[max(k - 1, 0), :2]
            Pq.append(q_[k, :2])
            Rq.append(r)
            Hq.append(min(q_[k, 3], chair4.K_HW * 2 * r))
            Tq.append(d / (np.linalg.norm(d) + 1e-9))
            Dq.append(1.05 + sg[k])
    prep_d = {"uv": np.array(Pq), "r": np.array(Rq), "H": np.array(Hq), "t": np.array(Tq), "dp": np.array(Dq),
              "dome": np.zeros(len(Pq), bool), "lparam": np.full(len(Pq), -1.0)}
    UD, ZD = np.meshgrid(np.arange(-0.36, 0.36, G_T), np.arange(-0.12, 0.16, G_T))
    Hd, _, Wd, Dd, _, _, _, _ = chair4.cordons(prep_d, UD, ZD, G_T)
    hd = ndi.gaussian_filter(Hd, 1.2) * np.clip(1 - (ZD - ztop_e(UD)) / 0.006, 0, 1)  # s'efface juste au-dessus du bord
    yd = -face_y(UD, ZD)  # face arrière (lame symétrique)
    offd = hd - 0.016 * (1 - np.clip(hd / 0.012, 0, 1))
    Vd = np.dstack([UD, yd + offd, ZD])
    domd = ndi.binary_dilation(hd > 0.0015, iterations=2) & (ZD <= ztop_e(UD) + 0.006)
    idd = -np.ones(hd.shape, int)
    idd[domd] = np.arange(domd.sum()) + len(verts)
    qd = domd[:-1, :-1] & domd[1:, :-1] & domd[:-1, 1:] & domd[1:, 1:]
    jj, ii = np.nonzero(qd)
    a0, a1, a2, a3 = idd[jj, ii], idd[jj, ii + 1], idd[jj + 1, ii + 1], idd[jj + 1, ii]
    fd = np.r_[np.c_[a0, a2, a1], np.c_[a0, a3, a2]]  # normale vers +Y (dos)
    td = Dd
    cbd = chair4.C_BORD + (chair4.C_VIOL - chair4.C_BORD) * lisse((td - 0.6) / 0.6)[..., None]
    _, ind_ = ndi.distance_transform_edt(~(hd > 0.0015), return_indices=True)
    wl = Wd[ind_[0], ind_[1]]
    kb = lisse((0.03 - wl) / 0.02)[..., None]
    cold = np.clip((cbd * (1 - kb) + chair4.C_BOUT * kb) * k_rap, 0, 1)[ind_[0], ind_[1]]
    verts = np.r_[verts, Vd[domd]]
    faces = np.r_[faces, fd]
    colv = np.r_[colv, cold[domd]]
    uvp = np.r_[uvp, np.full((domd.sum(), 2), -0.01)]  # hors de la carte de fibres (bord : sans strie)
    fibv = np.r_[fibv, np.c_[UD[domd], ZD[domd]]]
    print("DOS_LAME", int(domd.sum()), "sommets")
np.savez_compressed(D / "veines_manche.npz", v=verts.astype(np.float32), f=faces.astype(np.int32),
                    couleur=lin(colv).astype(np.float32), rugo=np.full(len(verts), chair4.RUG_BRAS, np.float32),
                    fib=fibv.astype(np.float32), uvp=uvp.astype(np.float32))
# mesures : dépassement hors du bandage, plus haut point, triangles
rv = np.hypot(verts[:, 0], verts[:, 1])
th_v = np.arctan2(verts[:, 0], -verts[:, 1])
sur = (verts[:, 2] > ztop(verts[:, 0]) + 0.01) & (np.arange(len(verts)) < int(large.sum()))  # bandage seul (pas le dos de la lame)
dep = rv[sur] - rho(th_v[sur], verts[sur, 2]) if sur.any() else np.zeros(1)
info = {"triangles": int(len(faces)), "z_max": round(float(verts[:int(large.sum())][dom0[large], 2].max()), 3) if dom.any() else None,
        "depassement_max_hors_bandage": round(float(dep.max()), 4), "relief_max": round(float(h.max()), 4),
        "recalage_couleur": np.round(k_rap, 3).tolist(), "passages": info_c,
        "fourches": A["info"]["bande"]["fourches"], "pointes": A["info"]["bande"]["pointes"],
        "tour_s_min_max": [round(float(P[:, 0].min()), 3), round(float(P[:, 0].max()), 3)], "perimetre": round(PER, 3)}
(D / "veines_manche.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
print("VEINES_MANCHE", VAR, json.dumps(info, ensure_ascii=False)[:600])
