# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Balayage d'une pose d'armé (A2 bis) : position des mains (u, v, profondeur) et direction de la lame, pour une
échelle et des prises données ; garde les poses sans défaut `check`, avant-bras ≤ 0,15, la moitié de la lame à l'écran.

Usage : uv run search_arme.py <cote: droite|gauche> <echelle> <prises: gauche|droite>
"""

import itertools
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402

COTE, SCALE, PRISES = sys.argv[1], float(sys.argv[2]), sys.argv[3]
LAME, POMMEAU = [0.0, 0.12, 0.0], [0.0, 1.38, 0.0]
GR = {"grip_Right": POMMEAU, "grip_Left": LAME} if PRISES == "gauche" else {"grip_Right": LAME, "grip_Left": POMMEAU}
sx = 1 if COTE == "droite" else -1


# Cette méthode permet de placer un point par sa position à l'écran et sa profondeur lorsqu'on balaie les poses.
def pos(u, v, depth):
    return [(2 * u - 1) * depth * 16 / 9, (1 - 2 * v) * depth, -depth]


# Cette méthode permet de mesurer la part visible de la lame (points le long de l'axe, de la garde à la pointe) lorsqu'on
# trie les armés : l'armé doit montrer la lame venir.
def blade_visible(M):
    pts = [pl.apply(M, [0.0, -5.76 * t, 0.0]) for t in np.linspace(0, 1, 21)]
    return np.mean([pl.project(p)[2] for p in pts])


res = []
for u, v, d, bx, bz in itertools.product(
    [0.62, 0.72, 0.84, 0.94], [0.68, 0.76, 0.84], [3.4, 3.9], [0.25], [0.45, 0.7]
):
    uu = u if sx > 0 else 1 - u
    spec = {"H": pos(uu, v, d), "b": [-sx * bx, 0.75, bz], "f": [sx * 0.4, 0.1, 1], "scale": SCALE, **GR}
    p = pl.build_pose(spec)
    w = max(x or 0 for x in p["arm_width"].values())
    vis = blade_visible(p["M"])
    if p["defects"] or w > 0.15 or vis < 0.5:
        continue
    res.append((w, -vis, u, v, d, bx, bz, [round(a["shoulder_shift"], 2) for a in p["arms"].values()]))
res.sort()
print(len(res), "poses tenables")
for r in res[:12]:
    print(f"largeur {r[0]:.3f} lame visible {-r[1]:.2f} u {r[2]} v {r[3]} prof {r[4]} b.x {r[5]} b.z {r[6]} épaules {r[7]}")
