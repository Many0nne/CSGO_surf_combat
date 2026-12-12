"""Relevé image par image de la taille A5 (#694) : angles simulés, mains, pointe et centre de la lame à l'écran, angle
de la face vue de la caméra, coude, défauts des bras. Usage (dossier anim) : uv run --with numpy --with scipy python diag_a5.py"""
import sys, math, numpy as np
sys.path.insert(0, '.')
import importlib
import specs_a5 as sp, pose_lib as pl, motion
fr = motion.build_frames_track(sp.PISTES["ClicGauche"])
for i,(f,e) in enumerate(zip(fr, sp.ETATS)):
    tip = pl.project(pl.apply(f["M"], pl.REP["Pointe"])); h = pl.project(f["H"])
    cen = pl.project(pl.apply(f["M"], [0,-2.9,0]))
    face = abs(f["R"][:,2].dot(pl.unit(-pl.apply(f["M"],[0,-2.9,0]))))
    el = [pl.elbow_angle(a) for a in f["arms"].values()]
    d = [x for a in f["arms"].values() for x in pl.check_arm(a)]
    print(f"{i:2d} {e['t']:.2f} b{math.degrees(e['buste']):6.0f} a{math.degrees(e['bras']):6.0f} l{math.degrees(e['lame']):6.0f} | main ({h[0]:.2f},{h[1]:.2f}){'' if h[2] else '*'} pointe ({tip[0]:.2f},{tip[1]:.2f}){'' if tip[2] else '*'} centre ({cen[0]:.2f},{cen[1]:.2f}) face {math.degrees(math.asin(min(1,face))):3.0f} coude {min(el):3.0f} {d[:2]}")
