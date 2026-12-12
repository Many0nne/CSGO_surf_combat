"""Relevé de la simulation A6 (#694) : angles, vitesses, vitesse des mains, position des mains et de la lame à l'écran,
roulis, vue. Usage (dossier anim) : uv run --with numpy --with scipy python diag_a6.py [Piste]"""
import math
import sys

import numpy as np

import motion
import pose_lib as pl
import specs_a6 as sp

name = sys.argv[1] if len(sys.argv) > 1 else "VueFixeMainsBasses"
fr = motion.build_frames_track(sp.PISTES[name])
et = sp.SIMS[name][1]
prev = None
for i, (f, e) in enumerate(zip(fr, et)):
    H = f["H"]
    v = 0.0 if prev is None else float(np.linalg.norm(H - prev) * 30)
    prev = H
    c = pl.apply(f["M"], [0, -2.9, 0])
    hu, cu = pl.project(H), pl.project(c)
    face = math.degrees(math.asin(min(1, abs(f["R"][:, 2].dot(pl.unit(-c))))))
    w = [pl.apparent_width(a) or 0 for a in f["arms"].values()]
    el = min(pl.elbow_angle(a) for a in f["arms"].values())
    d = sum(len(pl.check_arm(a)) for a in f["arms"].values())
    print(f"{i:2d} {e['t']:.2f} buste {math.degrees(e['buste']):5.0f} lame {math.degrees(e['lame']):5.0f} "
          f"wb {e['w_bras']:5.1f} wl {e['w_lame']:5.1f} mains {v:5.1f} ({hu[0]:.2f},{hu[1]:.2f}) lame ({cu[0]:.2f},{cu[1]:.2f}) "
          f"face {face:3.0f} roulis {e['roulis']:4.0f} bras {max(w):.2f} coude {el:3.0f} def {d}")
