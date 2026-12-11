# /// script
# dependencies = ["numpy"]
# ///
# Jonction (#694), étape 2 reprise 4 : la paupière s'étire en une LANGUE de chair jusqu'au pied du manche, puis se
# disperse. Axes dans le plan de la chair (u = X − X_œil, v = Z − Z_œil), lus par chair4.py (CHAIR_JONCTION).
# - langue : part des deux épaules de la paupière (v 0,40, u ±0,24 : relief du liseré 0,06 mesuré sur G_E1), largeur
#   0,49 → 0,31 à mi-chemin → 0,19 au pied du manche, relief 0,060 → 0,042 → 0,030, section bombée pleine
#   (drapeau « dome »), couleur du liseré qui glisse au bordeaux (drapeau « param ») ;
# - ses deux bords en bourrelet (« arcade gauche/droite » : les 11 bras latéraux coupés s'y rattachent) ;
# - F1 : fente en amande pointue 0,11 × 0,20 creusée dans la langue près du manche ;
# - dispersion au pied du manche : griffe haute, griffe basse, empattement (les brins sur la bande : jonction4_brins.py).
# Largeur et relief décroissent le long de chaque chemin (chair4.py le garantit en plus : aucune remontée).
#   uv run jonction4_axes.py   → jonction/J4/axes.json
import json
from pathlib import Path

import numpy as np

ICI = Path(__file__).parent
D = ICI / "jonction" / "J4"
D.mkdir(parents=True, exist_ok=True)

# langue : (v, u centre, largeur, relief) du départ (épaules) au pied du manche (haut de lame au centre : Z +0,046,
# v 1,41) ; le centre glisse doucement vers l'axe du manche (u 0,066)
LANGUE = [(0.40, 0.000, 0.490, 0.060), (0.52, 0.005, 0.440, 0.056), (0.64, 0.012, 0.390, 0.051),
          (0.76, 0.020, 0.350, 0.047), (0.88, 0.030, 0.310, 0.042), (1.00, 0.040, 0.280, 0.038),
          (1.12, 0.050, 0.255, 0.035), (1.24, 0.058, 0.230, 0.032), (1.36, 0.064, 0.190, 0.030)]
L = np.array(LANGUE)


# Cette méthode permet de donner le centre, la largeur et le relief de la langue à la hauteur v.
def langue(v):
    return tuple(float(np.interp(v, L[:, 0], L[:, j])) for j in (1, 2, 3))


elements = {"langue": [[u, v, w, h] for v, u, w, h in LANGUE]}
# bords en bourrelet : à 0,022 du bord, largeur 0,060 → 0,042, relief 0,75 × le centre (au-dessus du bombé à cet
# endroit), bombés vers l'extérieur avec la langue
VB = np.r_[np.arange(0.40, 1.36, 0.06), 1.36]
for nom, sg in (("arcade gauche", -1), ("arcade droite", 1)):
    pts = []
    for v in VB:
        u, w, h = langue(v)
        t = (v - 0.40) / 0.96
        pts.append([u + sg * (w / 2 - 0.022), float(v), 0.060 - 0.018 * t, 0.75 * h])
    elements[nom] = pts
# nœuds de dispersion (sur la langue et ses bords : mêmes coordonnées qu'un point de bord → soudés)
ug, _, _ = langue(1.24)
noeuds = {"N": [0.064, 1.36, 0.19]}
bg = next(p for p in elements["arcade gauche"] if abs(p[1] - 1.24) < 1e-6)
bd = next(p for p in elements["arcade droite"] if abs(p[1] - 1.30) < 0.031)
noeuds["Ng"] = [bg[0], bg[1], 0.058]
noeuds["Nd"] = [bd[0], bd[1], 0.058]
branches = {
    "griffe haute": {"depuis": "N", "pts": [[0.010, 1.385, 0.060, 0.028], [-0.080, 1.410, 0.055, 0.026],
                                            [-0.180, 1.425, 0.048, 0.023], [-0.280, 1.425, 0.040, 0.020],
                                            [-0.370, 1.415, 0.031, 0.016], [-0.450, 1.395, 0.022, 0.012],
                                            [-0.505, 1.365, 0.015, 0.008], [-0.530, 1.330, 0.010, 0.005]]},
    "griffe basse": {"depuis": "Ng", "pts": [[bg[0] - 0.06, 1.220, 0.052, 0.024], [bg[0] - 0.15, 1.185, 0.044, 0.021],
                                             [bg[0] - 0.24, 1.140, 0.035, 0.017], [bg[0] - 0.31, 1.090, 0.025, 0.012],
                                             [bg[0] - 0.35, 1.045, 0.016, 0.008], [bg[0] - 0.37, 1.010, 0.010, 0.005]]},
    "empattement": {"depuis": "Nd", "pts": [[bd[0] + 0.06, bd[1] - 0.050, 0.054, 0.024],
                                            [bd[0] + 0.12, bd[1] - 0.110, 0.045, 0.020],
                                            [bd[0] + 0.18, bd[1] - 0.170, 0.035, 0.016],
                                            [bd[0] + 0.24, bd[1] - 0.225, 0.025, 0.012],
                                            [bd[0] + 0.28, bd[1] - 0.265, 0.016, 0.008],
                                            [bd[0] + 0.30, bd[1] - 0.295, 0.010, 0.005]]},
}
uf, wf, _ = langue(1.17)
out = {"elements": elements, "branches": branches, "noeuds": noeuds,
       "drapeaux": {"langue": {"dome": True, "param": True}, "arcade gauche": {"param": True},
                    "arcade droite": {"param": True}},
       "F1_fente": [uf, 1.17, 0.11, 0.20], "langue_largeur_a_F1": wf}
(D / "axes.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
print("AXES J4", {k: len(v) for k, v in elements.items()}, "F1 bords", round((wf - 0.11) / 2, 3))
