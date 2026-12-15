"""Relevé de l'attaque A8 (#694) : rotation de l'arme par image, roulis autour de l'axe de la lame (signé) et cumuls,
position des mains et de la pointe à l'écran. Usage (dossier anim) : uv run --with numpy --with scipy python diag_a8.py [Piste]"""
import math
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
import specs_a8 as sp

name = sys.argv[1] if len(sys.argv) > 1 else "Attaque1Dyn"
fr = motion.build_frames_track(sp.PISTES[name])
cum = cum_roll = 0.0
for i, f in enumerate(fr):
    if i:
        rel = Rotation.from_matrix(fr[i - 1]["R"].T @ f["R"]).as_rotvec()
        ang = math.degrees(np.linalg.norm(rel))
        roll = math.degrees(rel[1])  # composante autour de l'axe de la lame (Y local)
        cum += ang
        cum_roll += abs(roll)
    else:
        ang = roll = 0.0
    H = f["H"]
    u, v, _ = pl.project(H)
    tu, tv, ok = pl.project(pl.apply(f["M"], pl.REP["Pointe"]))
    face = f["R"][:, 2].dot(pl.unit(-pl.apply(f["M"], pl.REP["OeilCentre"])))
    print(f"{i:2d} {f['t']:.2f} rot {ang:5.1f} roulis {roll:6.1f}  cumul {cum:6.1f} roulis_cumul {cum_roll:5.1f}  mains "
          f"({u:.2f},{v:.2f}) pointe ({tu:.2f},{tv:.2f}){'' if ok else '*'} oeil_face {face:5.2f} "
          f"def {sum(len(pl.check_arm(a)) for a in f['arms'].values())}")
