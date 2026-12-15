"""Relevé A10 (#694) : par image, largeur apparente des deux avant-bras (fraction de la largeur d'écran, mesure
analytique), saut des épaules depuis l'image précédente et défauts des bras ; résumé par piste.
Usage (dossier anim) : uv run --with numpy --with scipy python diag_a10.py [v]   (A10_CORRIGER=0 : épaules d'A9)"""
import sys

import numpy as np

import motion
import pose_lib as pl
import specs_a10 as sp

for name in sp.PISTES:
    fr = motion.build_frames_track(sp.PISTES[name])
    prev, rows = None, []
    for i, f in enumerate(fr):
        a = f["arms"]
        d = [x for s in a.values() for x in pl.check_arm(s)]
        sh = np.r_[a["Right"]["shoulder"], a["Left"]["shoulder"]]
        j = 0.0 if prev is None else float(np.abs(sh - prev).max())
        prev = sh
        w = {s: pl.apparent_width(a[s]) or 0.0 for s in a}
        rows.append((i, w["Right"], w["Left"], j, d))
        if len(sys.argv) > 1:
            print(f"{name} {i:3d} droit {w['Right']:.3f} gauche {w['Left']:.3f} saut {j:.2f}",
                  np.round(a["Right"]["shoulder"], 2), np.round(a["Left"]["shoulder"], 2), d)
    print(name, "max droit", round(max(r[1] for r in rows), 3), "max gauche", round(max(r[2] for r in rows), 3),
          "saut max", round(max(r[3] for r in rows), 2), "images avec défaut", [r[0] for r in rows if r[4]])
