# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 7 : mesures de la souche J7 (sillons, F1-F3, tronc) retouchée à vue dans Blender (jonction/J7/souche.npz,
# exportée de la session) : largeur au bord de lame en diamètres, fenêtres vues de face, relief, dépassement hors de la
# silhouette du manche, sommets de lambeaux (voile mince à plus de 0,03 de la pierre).
#   uv run jonction7_mesures.py   → jonction/J7/mesures.json
import json
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

ICI = Path(__file__).parent
D = ICI / "jonction" / "J7"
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


# Cette méthode permet de rastériser la surface vue de face (sg = 1) ou de dos (sg = -1) en carte de profondeur : pour
# chaque case (X, Z), la coordonnée Y la plus proche de l'observateur.
def zbuf(sg):
    zb = np.full((len(gz), len(gx)), np.nan)
    for t in F:
        p = V[t]
        if sg * p[:, 1].mean() > -0.02:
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
        l3 = 1 - l1 - l2
        ins = (l1 >= 0) & (l2 >= 0) & (l3 >= 0)
        yy = sg * (l1 * p[0, 1] + l2 * p[1, 1] + l3 * p[2, 1])
        sub = zb[j0:j1, i0:i1]
        sub[ins] = np.fmin(sub[ins], yy[ins])
    return zb


# Cette méthode permet de mesurer la profondeur d'un sillon : le long de la courbe (Catmull-Rom des points posés), écart
# entre le fond (Y au centre) et la moyenne des deux crêtes (point le plus saillant de part et d'autre, à 0,8 à 2,8 hw).
def profondeurs(zb, courbe, hw):
    p = np.array(courbe, float)
    q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    pts = []
    for i in range(1, len(q) - 2):
        p0, p1, p2, p3 = q[i - 1:i + 3]
        for t in np.linspace(0, 1, 12, endpoint=False):
            pts.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    pts = np.array(pts)
    out = []
    for k in range(int(0.3 * len(pts)), int(0.7 * len(pts))):  # partie centrale (bouts effilés exclus)
        a, b = pts[max(k - 1, 0)], pts[min(k + 1, len(pts) - 1)]
        tg = (b - a) / (np.linalg.norm(b - a) + 1e-12)
        nr = np.array([-tg[1], tg[0]])

        def y_en(o):
            x_, z_ = pts[k] + nr * o
            i, j = int(round((x_ - gx[0]) / G)), int(round((z_ - gz[0]) / G))
            return zb[j, i] if 0 <= j < zb.shape[0] and 0 <= i < zb.shape[1] else np.nan
        fond = y_en(0.0)
        cretes = [np.nanmin([y_en(s * o) for o in np.linspace(0.8 * hw, 2.8 * hw, 6)]) for s in (-1, 1)]
        if np.isfinite(fond) and all(np.isfinite(cretes)):
            out.append(fond - np.mean(cretes))
    return out


zf, zd = zbuf(1), zbuf(-1)
# fenêtres visibles : la souche a aussi de la matière cachée dans la lame (Y > -0,10), que la silhouette compte ; ici
# une case est pleine seulement si la souche passe devant le plan de la face (Y < -0,103)
lab2, n2 = ndi.label(~(np.isfinite(zf) & (zf < -0.103)))
bords2 = set(np.unique(np.r_[lab2[0], lab2[-1], lab2[:, 0], lab2[:, -1]]))
fv = {}
for nom, (X0, Z0) in {"F1": (0.031, -0.131), "F2": (-0.092, -0.18), "F3": (0.150, -0.07),
                      "jour_tronc_gauche": (-0.072, -0.447), "jour_tronc_droit": (0.071, -0.553)}.items():
    L_ = lab2[int(round((Z0 - gz[0]) / G)), int(round((X0 - gx[0]) / G))]
    jj, ii = np.nonzero(lab2 == L_)
    fv[nom] = {"fermee": bool(L_ and L_ not in bords2), "largeur": round(float(np.ptp(gx[ii]) + G), 3),
               "hauteur": round(float(np.ptp(gz[jj]) + G), 3)} if L_ else "pleine"
m["fenetres_visibles_face"] = fv
sil = {}
for nom, fich, zb, hw in (("souche", "sillons_souche.json", zf, 0.0115), ("tronc", "sillons_tronc.json", zf, 0.0125),
                          ("dos", "sillons_dos.json", zd, 0.012)):
    cs = json.loads((D / fich).read_text(encoding="utf-8"))
    cs = list(cs.values()) if isinstance(cs, dict) else cs
    if nom == "tronc":  # le haut du tronc a été resserré en X après le creusement : même transformation sur les courbes
        cs = [[(-0.02 + (px + 0.02) * (1 - 0.21 * np.interp(pz, [-0.62, -0.42, -0.30, -0.22], [0, 1, 1, 0])), pz)
               for px, pz in c] for c in cs]
    pr = [profondeurs(zb, c, hw) for c in cs]
    sil[nom] = {"nombre": len(pr), "profondeur_mediane": round(float(np.median(np.concatenate(pr))), 4),
                "par_sillon": [round(float(np.median(x)), 4) if len(x) else None for x in pr]}
m["sillons"] = sil
for z0 in (-0.33, -0.36, -0.45):
    s = (np.abs(z - z0) < 0.008) & (y < -0.11)
    m[f"tronc_largeur_Z_{z0}"] = round(float(np.ptp(x[s])), 3)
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
