# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 6 : mesures de la souche retouchée à vue dans Blender (jonction/J6/souche.npz,
# exportée de la session) : largeur au bord de lame en diamètres, fenêtres vues de face, relief, dépassement hors de la
# silhouette du manche, sommets de lambeaux (voile mince à plus de 0,03 de la pierre).
#   uv run jonction6_mesures.py   → jonction/J6/mesures.json
import json
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

ICI = Path(__file__).parent
D = ICI / "jonction" / "J6"
S = np.load(D / "souche.npz")
V, F = S["v"].astype(float), S["f"]
x, y, z = V.T
rho = np.hypot(x, y)
m = {"triangles": int(len(F))}
band = (z > 0.0) & (z < 0.06) & (y < 0) & (np.abs(x) < 0.30)
m["souche_bord_de_lame"] = round(float(x[band].max() - x[band].min()), 3)
m["souche_bord_de_lame_diametres"] = round(m["souche_bord_de_lame"] / 0.33, 2)
for nom, (z0, z1) in {"pied (Z -0,30 à -0,02)": (-0.30, -0.02), "mi_chemin (Z -0,70 à -0,55)": (-0.70, -0.55),
                      "depart (Z -0,95 à -0,85)": (-0.95, -0.85)}.items():
    s = (z > z0) & (z < z1) & (y < 0)
    m[f"relief_{nom}"] = round(float(-y[s].min() - 0.10), 3)
for z0 in (0.15, 0.25, 0.35):
    s = (z > z0) & (rho < 0.30)
    m[f"depassement_hors_bande_Z_sup_{z0}"] = round(float(rho[s].max() - 0.168), 3) if s.any() else 0.0
m["gaine_Z_max_epaisseur_sup_0_02"] = round(float(z[(z > 0.06) & (rho > 0.188)].max()), 3)
# fenêtres : silhouette de face de la moitié avant (triangles rastérisés), trous fermés
G = 0.003
gx, gz = np.arange(-0.40, 0.40, G), np.arange(-1.0, 0.45, G)
occ = np.zeros((len(gz), len(gx)), bool)
for t in F:
    p = V[t]
    if p[:, 1].mean() > -0.02:
        continue
    i0, i1 = np.searchsorted(gx, p[:, 0].min()), np.searchsorted(gx, p[:, 0].max(), "right")
    j0, j1 = np.searchsorted(gz, p[:, 2].min()), np.searchsorted(gz, p[:, 2].max(), "right")
    if i1 <= i0 or j1 <= j0:
        continue
    xx, zz = np.meshgrid(gx[i0:i1], gz[j0:j1])
    a, b, c = p[:, [0, 2]]
    den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
    if abs(den) < 1e-14:
        continue
    l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
    l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
    occ[j0:j1, i0:i1] |= (l1 >= 0) & (l2 >= 0) & (1 - l1 - l2 >= 0)
lab, n = ndi.label(~occ)
bords = set(np.unique(np.r_[lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
fen = []
for i in range(1, n + 1):
    if i in bords:
        continue
    jj, ii = np.nonzero(lab == i)
    if len(jj) * G * G < 0.0002:
        continue
    fen.append({"centre_XZ": [round(float(gx[ii].mean()), 3), round(float(gz[jj].mean()), 3)],
                "largeur": round(float(np.ptp(gx[ii]) + G), 3), "hauteur": round(float(np.ptp(gz[jj]) + G), 3)})
m["fenetres_face"] = sorted(fen, key=lambda f: -f["hauteur"])
# lambeaux : épaisseur locale (distance au point opposé le long de -normale, estimée par le plus proche sommet de la
# face opposée) < 0,012 et à plus de 0,03 de la lame
nv = np.zeros_like(V)
for t in F:
    a, b, c = V[t]
    nn = np.cross(b - a, c - a)
    nv[t] += nn
nv /= np.linalg.norm(nv, axis=1, keepdims=True) + 1e-12
kd = cKDTree(V)
sond = V - nv * 0.012  # point 0,012 sous la surface : s'il est hors de la pièce (plus proche d'une face dont la normale le regarde), voile
d, j = kd.query(sond)
mince = np.einsum("ij,ij->i", nv[j], sond - V[j]) > 0.0  # le point sondé est devant une autre face : la pièce est plus fine que 0,012
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
kl = cKDTree(SUP["Lame_v"])
dl, _ = kl.query(V)
m["sommets_de_lambeaux"] = int((mince & (dl > 0.03) & (np.abs(y) > 0.0)).sum())
(D / "mesures.json").write_text(json.dumps(m, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(m, ensure_ascii=False))
