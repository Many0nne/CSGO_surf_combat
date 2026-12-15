# /// script
# dependencies = ["numpy", "scipy", "scikit-image", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 2 : mesures sur le maillage final décimé de Racines (jonction2_rendu.py) et sur le
# squelette (jonction2r2_graphe.py). Cartes de profondeur par rastérisation des triangles (face : Y min, dos : Y max,
# autour du manche : rayon max), comparées au support (lame, col 0,148, bague 0,212, bande 0,168).
#   uv run jonction2r2_mesures.py [variante]
# Sorties : jonction/J2/<v>/mesures.json, controle/jonction2<v>_silhouettes.png.
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from skimage import morphology

ICI = Path(__file__).parent
VAR = sys.argv[1] if len(sys.argv) > 1 else "R2"
D = ICI / "jonction" / "J2" / VAR
M = np.load(D / "racines_finale.npz")
V, F = M["v"].astype(float), M["f"]
G = json.loads((D / "graphe.json").read_text(encoding="utf-8"))
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
INFO = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
Z_PB = INFO["empties"]["PriseBasse"]["loc"][2]
PAS = 0.004
GX = np.arange(-0.70, 0.66, PAS)
GZ = np.arange(-0.72, 0.66, PAS)


# Cette méthode permet de rastériser des triangles projetés sur (a, b) et de garder la valeur c min (ou max) par pixel.
def zbuffer(A, B, C, ga, gb, mode="min"):
    out = np.full((len(gb), len(ga)), np.inf if mode == "min" else -np.inf)
    pa, pb = ga[1] - ga[0], gb[1] - gb[0]
    for t in F:
        a, b, c = A[t], B[t], C[t]
        i0, i1 = int(np.floor((a.min() - ga[0]) / pa)), int(np.ceil((a.max() - ga[0]) / pa)) + 1
        j0, j1 = int(np.floor((b.min() - gb[0]) / pb)), int(np.ceil((b.max() - gb[0]) / pb)) + 1
        i0, j0 = max(i0, 0), max(j0, 0)
        i1, j1 = min(i1, len(ga)), min(j1, len(gb))
        if i1 <= i0 or j1 <= j0:
            continue
        xx, zz = np.meshgrid(ga[i0:i1], gb[j0:j1])
        den = (b[1] - b[2]) * (a[0] - a[2]) + (a[2] - a[1]) * (b[0] - b[2])
        if abs(den) < 1e-14:
            continue
        l1 = ((b[1] - b[2]) * (xx - a[2]) + (a[2] - a[1]) * (zz - b[2])) / den
        l2 = ((b[2] - b[0]) * (xx - a[2]) + (a[0] - a[2]) * (zz - b[2])) / den
        ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (1 - l1 - l2 >= -1e-6)
        val = l1 * c[0] + l2 * c[1] + (1 - l1 - l2) * c[2]
        sub = out[j0:j1, i0:i1]
        if mode == "min":
            sub[ins] = np.minimum(sub[ins], val[ins])
        else:
            sub[ins] = np.maximum(sub[ins], val[ins])
    return out


# support de face et de dos : lame (cartes) et manche (rayon réel selon Z)
LV, LF = SUP["Lame_v"].astype(float), SUP["Lame_f"]
Vs, Fs = V, F
V, F = LV, LF
LAME_AV = zbuffer(V[:, 0], V[:, 2], V[:, 1], GX, GZ, "min")
LAME_AR = zbuffer(V[:, 0], V[:, 2], V[:, 1], GX, GZ, "max")
V, F = Vs, Fs
ZZ, XX = np.meshgrid(GZ, GX, indexing="ij")


# Cette méthode permet de donner le rayon réel du manche à la hauteur Z (0 sous le col).
def r_reel(z):
    return np.where(z < -0.29, 0.0, np.where(z < -0.055, 0.148, np.where(z < 0.062, 0.212, 0.168)))


RR = r_reel(ZZ)
CYL = np.where(np.abs(XX) < RR, np.sqrt(np.clip(RR ** 2 - XX ** 2, 0, None)), np.nan)
SUP_AV = np.fmin(np.where(np.isfinite(LAME_AV), LAME_AV, np.nan), -CYL)
SUP_AR = np.fmax(np.where(np.isfinite(LAME_AR), LAME_AR, np.nan), CYL)
cy = V[F].mean(1)[:, 1]
Fa, Fd = F[cy < 0], F[cy >= 0]
F = Fa
AV = zbuffer(V[:, 0], V[:, 2], V[:, 1], GX, GZ, "min")
F = Fd
AR = zbuffer(V[:, 0], V[:, 2], V[:, 1], GX, GZ, "max")
F = Fs
REL_AV = np.where(np.isfinite(AV), SUP_AV - AV, np.nan)  # relief côté œil au-dessus du support
REL_AR = np.where(np.isfinite(AR), AR - SUP_AR, np.nan)
mes = {"variante": VAR, "triangles": int(len(Fs))}
sel = (np.abs(XX) < 0.15) & (ZZ > -0.22) & (ZZ < 0.0) & np.isfinite(REL_AV) & (REL_AV > 0.015)  # hors fenêtres
mes["relief_au_pied_median_max"] = [round(float(np.nanmedian(REL_AV[sel])), 3), round(float(np.nanmax(REL_AV[sel])), 3)]
mes["relief_max_au_dessus_de_la_lame_hors_manche"] = round(float(np.nanmax(np.where(np.abs(XX) > 0.2, REL_AV, np.nan))), 3)
iz0 = np.argmin(np.abs(GZ - 0.0))
xs = GX[np.isfinite(AV[iz0])]
mes["largeur_au_pied_Z0_face"] = round(float(xs.max() - xs.min()), 3)


# Cette méthode permet de lister les fenêtres d'une vue : zones minces (relief < 0,015) ou vides, fermées par la souche.
def fenetres(rel):
    mince = ~np.isfinite(rel) | (rel < 0.015)
    lab, n = ndi.label(mince)
    bord = set(np.unique(np.r_[lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
    out = []
    for i in range(1, n + 1):
        if i in bord:
            continue
        jj, ii = np.nonzero(lab == i)
        aire = len(ii) * PAS * PAS
        if aire < 0.0008:
            continue
        out.append({"centre_XZ": [round(float(GX[ii].mean()), 3), round(float(GZ[jj].mean()), 3)],
                    "hauteur": round(float(np.ptp(GZ[jj]) + PAS), 3), "largeur": round(float(np.ptp(GX[ii]) + PAS), 3),
                    "aire": round(aire, 4)})
    return sorted(out, key=lambda f: -f["aire"])


mes["fenetres_face"] = fenetres(REL_AV)
mes["fenetres_dos"] = fenetres(REL_AR)
# col et bague nus : part de la surface du manche (Z de −0,29 à 0,06, hors fenêtres de face) couverte par la souche,
# vue de face, de dos et autour (carte du rayon max par θ / Z)
TH = np.radians(np.arange(-180, 180, 2.0))
ZC = np.arange(-0.29, 0.50, PAS)
ang = np.arctan2(V[:, 0], -V[:, 1])
rho = np.hypot(V[:, 0], V[:, 1])
F = Fs
# rayon max par (θ, Z) : déroulé autour du manche (triangles près du manche seulement, sans couture à ±180°)
proche = (rho[F].max(1) < 0.30) & (np.ptp(ang[F], axis=1) < math.pi)
F = Fs[proche]
RMAX = zbuffer(ang, V[:, 2], rho, TH, ZC, "max")
F = Fs
ZC2, TH2 = np.meshgrid(ZC, TH, indexing="ij")
r_sup = r_reel(ZC2)
# sur la lame, le manche est noyé : seul compte ce qui dépasse de la lame (|y| > 0,10) ou est au-dessus du haut de lame
xg, yg = r_sup * np.sin(TH2), -r_sup * np.cos(TH2)
ztop = np.interp(xg, GX, np.array([GZ[np.nonzero(np.isfinite(LAME_AV[:, i]))[0].max()] if np.isfinite(LAME_AV[:, i]).any()
                                     else -9 for i in range(len(GX))]))
visible = (r_sup > 0) & ((np.abs(yg) > 0.10) | (ZC2 > ztop))
couvert = np.isfinite(RMAX) & (RMAX > r_sup + 0.004)
fen_face = np.zeros_like(visible)
for f in mes["fenetres_face"]:
    fx, fz = f["centre_XZ"]
    fen_face |= (np.abs(xg - fx) < f["largeur"] / 2) & (np.abs(ZC2 - fz) < f["hauteur"] / 2) & (yg < 0)
zone_col = visible & (ZC2 < 0.062) & ~fen_face & (np.abs(np.degrees(TH2)) < 176)  # couture ±180° exclue
mes["col_et_bague_couverts_hors_fenetres"] = round(float(couvert[zone_col].mean()), 3)
nus = zone_col & ~couvert
mes["col_et_bague_nus_aire"] = round(float(nus.sum() * (2 * math.pi / len(TH)) * 0.17 * PAS), 4)
jj, ii = np.nonzero(nus)
mes["col_et_bague_nus_ou"] = sorted({(int(round(math.degrees(TH[i]) / 30)) * 30, round(float(ZC[j]), 1)) for j, i in
                                     zip(jj, ii)})[:12]
# gaine : par secteur, Z le plus haut couvert sur ≥ 50 % du secteur (cordons et lanières compris)
gaine = {}
for nom, (a0, a1) in {"face": (-45, 45), "droite": (45, 135), "dos": (135, 225), "gauche": (225, 315)}.items():
    th_d = (np.degrees(TH) + 360) % 360
    s_ = ((th_d - a0) % 360) < (a1 - a0)
    cov = couvert[:, s_].mean(1)
    zs = ZC[cov >= 0.5]
    gaine[nom] = round(float(zs.max()), 3) if len(zs) else None
mes["gaine_haut_Z_couverture_50pc"] = gaine
# relief au-dessus de la bande dans la zone des lanières (Z > 0,40) et dans la prise
bande = SUP["Bande_v"]
kb = cKDTree(np.c_[np.arctan2(bande[:, 0], -bande[:, 1]) * 0.168, bande[:, 2]])
rb = np.hypot(bande[:, 0], bande[:, 1])
haut = ZC2 > 0.40
rel_b = []
for j, i in zip(*np.nonzero(haut & np.isfinite(RMAX))):
    idx = kb.query_ball_point([TH[i] * 0.168, ZC[j]], 0.01)
    if idx:
        rel_b.append(RMAX[j, i] - rb[idx].max())
mes["relief_max_au_dessus_de_la_bande_Z_sup_0_40"] = round(float(max(rel_b)), 3) if rel_b else 0.0
mes["plus_haut_brin_Z"] = round(float(V[rho < 0.26, 2].max()), 3)
mes["plus_haut_brin_sous_PriseBasse"] = round(Z_PB - mes["plus_haut_brin_Z"], 3)
# squelette : branches, rayons, griffes, lanières, raccords
B = G["branches"]
GV, GR = np.array(G["V"]), np.array(G["R"])
mes["branches"] = {r: sum(1 for b in B.values() if b["role"] == r) for r in sorted(set(b["role"] for b in B.values()))}
mes["branches_cote_oeil_hors_lanieres_raccords"] = sum(1 for b in B.values() if b["role"] in ("cordon", "contrefort", "griffe"))
mes["rayons_par_role_min_max"] = {r: [round(float(min(GR[i] for b in B.values() if b["role"] == r for i in b["idx"][1:-1] or b["idx"])), 3),
                                      round(float(max(GR[i] for b in B.values() if b["role"] == r for i in b["idx"])), 3)]
                                  for r in mes["branches"]}
gr = {}
for nom, b in B.items():
    if b["role"] != "griffe":
        continue
    P, R = GV[b["idx"]], GR[b["idx"]]
    seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
    libre = R[:-1] <= 0.042  # partie dégagée du corps (rayon de griffe, plus de contrefort)
    air = sum(1 for p in P if not np.isfinite(LAME_AV[int(round((p[2] - GZ[0]) / PAS)), int(round((p[0] - GX[0]) / PAS))])
              and math.hypot(p[0], p[1]) > 0.2)
    gr[nom] = {"longueur": round(float(seg.sum()), 3), "partie_libre": round(float(seg[libre].sum()), 3),
               "rayon_de_bout": round(float(R[-1]), 3), "points_en_l_air": air}
mes["griffes"] = gr
lan = {}
for nom, b in B.items():
    if b["role"] != "laniere":
        continue
    P, R = GV[b["idx"]], GR[b["idx"]]
    T_ = np.diff(P, axis=0)
    ang_ = np.degrees(np.arccos(np.clip(np.abs(T_[:, 2]) / np.linalg.norm(T_, axis=1), 0, 1)))
    rp = np.hypot(P[:, 0], P[:, 1])
    relief = R - (0.168 - rp)  # rayon effectif − enfoncement de l'axe
    lan[nom] = {"longueur": round(float(np.linalg.norm(T_, axis=1).sum()), 3),
                "angle_sur_axe_min_max": [round(float(ang_[2:].min()), 1), round(float(ang_.max()), 1)],
                "relief_axe_min_max": [round(float(relief[3:].min()), 4), round(float(relief[3:].max()), 4)],
                "pointe_Z": round(float(P[:, 2].max()), 3), "prolonge": b.get("depart")}
mes["lanieres"] = lan
mes["raccords_chair"] = G["raccords"]
# sillons : entre deux cordons côte à côte (vue de face), profil en travers du relief : (crête basse − creux) / crête
noms = [n for n, b in B.items() if b["role"] in ("cordon", "contrefort")]
sill = []
for i, n1 in enumerate(noms):
    P1 = GV[B[n1]["idx"]]
    R1 = GR[B[n1]["idx"]]
    for n2 in noms[i + 1:]:
        P2 = GV[B[n2]["idx"]]
        R2 = GR[B[n2]["idx"]]
        d, j = cKDTree(P2[:, [0, 2]]).query(P1[:, [0, 2]])
        bouts1 = np.minimum(np.linalg.norm(P1 - P1[0], axis=1), np.linalg.norm(P1 - P1[-1], axis=1)) > 0.05
        bouts2 = np.minimum(np.linalg.norm(P2[j] - P2[0], axis=1), np.linalg.norm(P2[j] - P2[-1], axis=1)) > 0.05
        ok = (d < 1.1 * (R1 + R2[j])) & (d > 0.8 * np.maximum(R1, R2[j])) & bouts1 & bouts2 & (P1[:, 1] < 0)
        for a in np.nonzero(ok)[0]:
            p, q = P1[a, [0, 2]], P2[j[a], [0, 2]]
            t = np.linspace(0, 1, 15)
            pts = p[None] + t[:, None] * (q - p)[None]
            r_ = ndi.map_coordinates(np.nan_to_num(REL_AV, nan=0.0), [(pts[:, 1] - GZ[0]) / PAS, (pts[:, 0] - GX[0]) / PAS],
                                     order=1)
            c1, c2, cr = r_[:5].max(), r_[10:].max(), r_[4:11].min()
            cm = min(c1, c2)
            if cm > 0.02:
                sill.append({"paire": f"{n1} / {n2}", "rapport": round(float((cm - cr) / cm), 3)})
rap = np.array([s["rapport"] for s in sill]) if sill else np.array([0.0])
mes["sillons"] = {"points": len(sill), "median": round(float(np.median(rap)), 3), "p25_p75": [round(float(np.percentile(rap, 25)), 3),
                  round(float(np.percentile(rap, 75)), 3)], "part_30_50pc": round(float(((rap >= 0.3) & (rap <= 0.5)).mean()), 3),
                  "part_sous_30pc": round(float((rap < 0.3).mean()), 3)}
pp = {}
for s in sill:
    pp.setdefault(s["paire"], []).append(s["rapport"])
mes["sillons_par_paire_median"] = {k: round(float(np.median(v)), 3) for k, v in pp.items()}


# Cette méthode permet de compter les pointes d'une silhouette (ouverture de rayon 0,03 : résidu de plus de 0,04).
def pointes(m):
    op = morphology.opening(m, morphology.disk(int(round(0.03 / PAS))))
    res = m & ~op
    lab, n = ndi.label(res)
    out = []
    for i in range(1, n + 1):
        jj, ii = np.nonzero(lab == i)
        if math.hypot(np.ptp(ii), np.ptp(jj)) * PAS >= 0.04:
            out.append((int(round(ii.mean())), int(round(jj.mean()))))
    return out, res


manche_fz = (np.abs(XX) <= RR) & (RR > 0)
GY = np.arange(-0.40, 0.40, PAS)
F = Fs
PROF = np.isfinite(zbuffer(V[:, 1], V[:, 2], V[:, 0], GY, GZ, "max"))
ZY, YY = np.meshgrid(GZ, GY, indexing="ij")
manche_p = (np.abs(YY) <= r_reel(ZY)) & (r_reel(ZY) > 0)
zl = INFO["info"]["Z_lame_axe"]
sil = {}
ims = []
for nom, m, mm, axe in (("face", np.isfinite(AV), manche_fz, GX), ("dos", np.isfinite(AR), manche_fz, GX),
                        ("profil", PROF, manche_p, GY)):
    p1, res = pointes(m)
    p2, res2 = pointes(m | mm)
    if nom == "profil":
        p1 = [p for p in p1 if GZ[p[1]] > zl]
        p2 = [p for p in p2 if GZ[p[1]] > zl]
    sil[nom] = {"racines_seules": len(p1), "avec_manche": len(p2),
                "avec_manche_ou": [[round(float(axe[i]), 3), round(float(GZ[j]), 3)] for i, j in p2]}
    rgb = np.full(m.shape + (3,), 255, np.uint8)
    rgb[mm] = [200, 200, 215]
    rgb[m] = [0, 0, 0]
    rgb[res2] = [220, 30, 30]
    ims.append(Image.fromarray(np.flipud(rgb)))
mes["silhouettes_pointes"] = sil
try:
    FT = ImageFont.truetype("arialbd.ttf", 15)
except OSError:
    FT = ImageFont.load_default()
pl = Image.new("RGB", (sum(i.width for i in ims) + 20, max(i.height for i in ims) + 30), (60, 60, 60))
x_ = 0
for im, (nom, v) in zip(ims, sil.items()):
    pl.paste(im, (x_, 30))
    ImageDraw.Draw(pl).text((x_ + 4, 6), f"{nom} : {v['avec_manche']} pointes (manche en bleu-gris)", fill=(255, 230, 0),
                            font=FT)
    x_ += im.width + 10
pl.save(ICI / "controle" / f"jonction2{VAR.lower()}_silhouettes.png")
(D / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(mes, ensure_ascii=False))
