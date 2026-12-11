# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 5 : mesures du tronc (carte de hauteur de la chair J5) et de la souche (maillage
# jonction/J5/souche.npz) : largeurs en diamètres de manche (0,33), relief au départ / mi-chemin / pied, hauteur gainée,
# dépassement hors de la silhouette du manche, fenêtres, griffes.
#   uv run jonction5_mesures.py   → jonction/J5/mesures.json
import json
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi

ICI = Path(__file__).parent
D = ICI / "jonction" / "J5"
G, U0, V0 = 0.004, -1.30, -3.30
OC = (-0.066, -0.1, -1.365)
DIAM = 0.33
H = np.load(ICI / "chair" / "J5" / "hauteur.npy")
S = np.load(D / "souche.npz")
Vs = S["v"].astype(float)
mes = {}


# Cette méthode permet de mesurer, à la hauteur v du plan de la chair, la largeur de chair continue autour du tronc et
# le relief maximal du tronc.
def tronc(v, u_c):
    j = int(round((v - V0) / G))
    uu = np.arange(u_c - 0.45, u_c + 0.45, G)
    row = ndi.map_coordinates(H, [np.full(len(uu), (v - V0) / G), (uu - U0) / G], order=1)
    dans = row > 0.0015
    c = len(uu) // 2
    g, d = c, c
    while g > 0 and dans[g - 1]:
        g -= 1
    while d < len(uu) - 1 and dans[d + 1]:
        d += 1
    return (d - g + 1) * G, float(row[g:d + 1].max()) if d > g else 0.0


for nom, v, uc in (("depart (epaules, v 0,42)", 0.42, 0.0), ("mi_chemin (v 0,75)", 0.75, 0.0),
                   ("pied du tronc (v 1,08)", 1.08, 0.035)):
    w, h = tronc(v, uc)
    mes[f"tronc_{nom}"] = {"largeur": round(w, 3), "en_diametres": round(w / DIAM, 2), "relief": round(h, 4)}
# souche : largeur au bord de lame (Z 0,00 à 0,06, côté œil, griffes comprises / sans griffes |X| < 0,30)
bande_z = (Vs[:, 2] > 0.0) & (Vs[:, 2] < 0.06) & (Vs[:, 1] < 0.0)
xs = Vs[bande_z, 0]
corps = xs[np.abs(xs) < 0.30]
mes["souche_bord_de_lame"] = {"largeur_sans_griffes": round(float(corps.max() - corps.min()), 3),
                              "en_diametres": round(float(corps.max() - corps.min()) / DIAM, 2),
                              "emprise_avec_griffes": round(float(xs.max() - xs.min()), 3)}
# relief de la souche au-dessus de la face (côté œil, sous le haut de lame, hors manche |X| > 0,17 ou Z < −0,02)
face = (Vs[:, 1] < 0) & (Vs[:, 2] < -0.02) & (Vs[:, 2] > -0.30)
mes["souche_relief_max_au_dessus_de_la_face_pied"] = round(float(-Vs[face, 1].min() - 0.10), 3)
mid = (Vs[:, 1] < 0) & (Vs[:, 2] < -0.15) & (Vs[:, 2] > -0.30)
mes["souche_relief_bas_de_souche"] = round(float(-Vs[mid, 1].min() - 0.10), 3)
# gaine et dépassement : rayon autour de l'axe du manche au-dessus du haut de lame
rho = np.hypot(Vs[:, 0], Vs[:, 1])
sur_manche = Vs[:, 2] > 0.06
gaine = sur_manche & (rho > 0.168 + 0.025)
mes["hauteur_gainee_Z_max_epaisseur_sup_0_025"] = round(float(Vs[gaine, 2].max()), 3) if gaine.any() else None
for z0 in (0.20, 0.30, 0.40):
    sel = (Vs[:, 2] > z0) & (rho < 0.30)
    mes[f"depassement_hors_bande_Z_sup_{z0}"] = round(float(rho[sel].max() - 0.168), 3) if sel.any() else 0.0
mes["plus_haut_Z"] = round(float(Vs[rho < 0.30, 2].max()), 3)
mes["fenetres"] = {"F1": "amande centrale sous le manche, intérieur ≈ 0,10 × 0,20 (construction)",
                   "F2": "gauche, sur le manche vers Z 0,10, petite (≈ 0,04 × 0,07)",
                   "F3": "droite, plus haute (Z 0,15-0,21), fente (≈ 0,02 × 0,08)"}
mes["griffes"] = {"haute": {"longueur": 0.33, "epaisseur_naissance": 0.12, "pointe": 0.018},
                  "basse": {"longueur": 0.29, "epaisseur_naissance": 0.12, "pointe": 0.018},
                  "empattement": {"longueur": 0.27, "epaisseur_naissance": 0.12, "pointe": 0.018}}
mes["triangles_souche"] = int(len(S["f"]))
(D / "mesures.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print(json.dumps(mes, ensure_ascii=False))
