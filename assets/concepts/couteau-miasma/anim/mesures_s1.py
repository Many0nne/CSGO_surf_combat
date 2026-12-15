# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow"]
# ///
"""Mesures de l'étape S1 (#694) : par variante de secousse (0, A, B, C), amplitude crête et durée, angle par image, écart
de la vue au repère de la piste sans secousse (degrés et pixels à 1280×720, FOV 90°), et pointe de la lame à l'écran
de 0,5 à 0,9 s comparée à la variante 0 (calcul : `pose_lib.project` sur les images de motion).

Avec un dossier de rendus sur fond uni (Secousse0_xxxx.png, SecousseC_xxxx.png recadrés), contrôle pixel : silhouette
de l'arme et des bras (écart au fond > 60), différence de silhouette et déplacement de son centre entre 0 et chaque
variante.

Usage (dossier anim) : uv run mesures_s1.py <sortie.json> [dossier_fond_uni]
"""

import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
import specs_s1 as sp

PX_PAR_DEGRE = 360 / math.tan(math.radians(45)) * math.tan(math.radians(1))  # près du centre, 720 px de haut


# Cette méthode permet de lire la rotation de vue d'une image (format de motion.build_frames_track).
def rot_vue(v):
    yaw, roll, pitch = (list(v) + [0.0])[:3]
    return Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True)


# Cette méthode permet de mesurer une variante contre la piste sans secousse lorsqu'on rédige le compte rendu.
def mesurer(nom, ref_frames, ref_track):
    track = sp.PISTES["Secousse" + nom]
    frames = motion.build_frames_track(track)
    amp, dur = sp.VARIANTES[nom]
    ecarts, pointes = [], []
    for i, (f, g) in enumerate(zip(frames, ref_frames)):
        e = math.degrees((rot_vue(ref_track["frames"][i]["vue"]).inv() * rot_vue(track["frames"][i]["vue"])).magnitude())
        ecarts.append(round(e, 3))
        if 0.5 <= f["t"] <= 0.9 + 1e-6:
            u, v, _ = pl.project(pl.apply(f["M"], pl.REP["Pointe"]))
            u0, v0, _ = pl.project(pl.apply(g["M"], pl.REP["Pointe"]))
            pointes.append({"image": i, "pointe_px": [round(u * 1280, 1), round(v * 720, 1)],
                            "ecart_px": round(math.hypot((u - u0) * 1280, (v - v0) * 720), 4)})
    actives = [i for i, e in enumerate(ecarts) if e > 0.01]
    return {"amplitude_deg": amp, "duree_s": dur, "images_secouees": actives,
            "duree_mesuree_s": round(len(actives) / sp.FPS, 3) if actives else 0.0,
            "angle_par_image_deg": {i: ecarts[i] for i in actives},
            "decor_crete_px": round(max(ecarts) * PX_PAR_DEGRE, 1),
            "pointe_ecart_max_px": max(p["ecart_px"] for p in pointes), "pointe": pointes}


# Cette méthode permet de lire la silhouette (bras et lame) d'un rendu sur fond uni lorsqu'on fait le contrôle pixel :
# peau (rouge > bleu) et lame sombre ; le fond bleu-gris n'est pas uni (bords du plan et du ciel qui suivent la vue),
# un simple écart au fond le compterait.
def silhouette(path):
    from PIL import Image

    a = np.asarray(Image.open(path).convert("RGB")).astype(float)
    lum = a @ np.array([0.299, 0.587, 0.114])
    return (a[..., 0] - a[..., 2] > 15) | (lum < 70)


# Cette méthode permet de comparer les silhouettes de chaque variante rendue à celles de la variante 0, image par image.
def controle_pixel(dossier):
    out = {}
    for nom in ("A", "B", "C"):
        lignes = []
        for i in range(15, 28):
            p0 = os.path.join(dossier, f"Secousse0_{i:04d}.png")
            p1 = os.path.join(dossier, f"Secousse{nom}_{i:04d}.png")
            if not (os.path.exists(p0) and os.path.exists(p1)):
                continue
            m0, m1 = silhouette(p0), silhouette(p1)
            ys0, xs0 = np.nonzero(m0)
            ys1, xs1 = np.nonzero(m1)
            dc = math.hypot(xs1.mean() - xs0.mean(), ys1.mean() - ys0.mean()) if len(xs0) and len(xs1) else None
            lignes.append({"image": i, "diff_silhouette": round(float((m0 ^ m1).sum() / max(m0.sum(), 1)), 4),
                           "centre_px": None if dc is None else round(dc, 2)})
        if lignes:
            out[nom] = lignes
    return out


if __name__ == "__main__":
    ref_track = sp.PISTES["Secousse0"]
    ref = motion.build_frames_track(ref_track)
    res = {nom: mesurer(nom, ref, ref_track) for nom in sp.VARIANTES}
    if len(sys.argv) > 2:
        res["pixel"] = controle_pixel(sys.argv[2])
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for nom in sp.VARIANTES:
        r = res[nom]
        print(nom, {k: v for k, v in r.items() if k != "pointe"})
    if "pixel" in res:
        for nom, lignes in res["pixel"].items():
            print("pixel", nom, "diff max", max(x["diff_silhouette"] for x in lignes), "centre max",
                  max(x["centre_px"] or 0 for x in lignes))
