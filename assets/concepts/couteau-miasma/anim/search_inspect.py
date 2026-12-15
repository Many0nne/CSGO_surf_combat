# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Balayage de la tenue rapprochée de l'inspect (A3) : position et inclinaison de la lame, point de soutien de la main
gauche sous la lame ; garde les tenues sans défaut `check`, avec la taille de l'œil (diamètre apparent, part de la
hauteur d'écran), la largeur des avant-bras et l'angle demandé à la pupille pour regarder le joueur.

Usage : uv run search_inspect.py
"""

import itertools
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
from specs_a2bis import POMMEAU, REST, pos  # noqa: E402

S = REST["scale"]


# Cette méthode permet d'estimer la hauteur apparente de l'œil (globe de 0,74 de diamètre) en part de la hauteur d'écran.
def eye_size(M):
    c = pl.apply(M, pl.REP["PivotOeil"])
    return 0.74 * S / (2 * -c[2])


res = []
for u, v, d, bz, sous, dy in itertools.product(
    [0.55, 0.62, 0.7], [0.68, 0.74, 0.8], [1.5, 1.7, 1.9], [-0.1, -0.3, -0.5], [-3.0, -3.8, -4.4], [-0.35, -0.6]
):
    spec = {"H": pos(u, v, d), "b": [-1, 0.05, bz], "f": "gaze", "scale": S, "grip_Right": POMMEAU,
            "grip_Left": [0.0, sous, 0.0]}
    f = pl.gaze_face(spec["H"], spec["b"], S, 0.0)
    M = pl.weapon_matrix(spec["H"], spec["b"], f, S)
    arms = {}
    bad = False
    for side in ("Right", "Left"):
        wrist = pl.apply(M, spec["grip_" + side]) + (np.array([0, dy, 0.1]) if side == "Left" else 0)
        a = pl.solve_arm(side, wrist)
        if pl.check_arm(a):
            a = pl.search_shoulder(side, wrist) or a
        if pl.check_arm(a):
            bad = True
        arms[side] = a
    if bad:
        continue
    w = max(pl.apparent_width(a) or 0 for a in arms.values())
    eye = pl.apply(M, pl.REP["PivotOeil"])
    R = M[:3, :3] / S
    asked = np.degrees(np.arccos(np.clip(R[:, 2].dot(pl.unit(-eye)), -1, 1)))
    eu, ev, vis = pl.project(eye)
    if not vis or ev < 0.55:
        continue
    res.append((round(w, 3), round(eye_size(M), 3), round(asked, 0), (u, v, d, bz, sous, dy), (round(eu, 2), round(ev, 2))))
res.sort(key=lambda r: (r[0] > 0.2, -r[1]))
print(len(res), "tenues")
for r in res[:15]:
    print(f"avant-bras {r[0]}  oeil {r[1]}  regard {r[2]}  u,v,prof,bz,sous,dy {r[3]}  oeil a l'ecran {r[4]}")
