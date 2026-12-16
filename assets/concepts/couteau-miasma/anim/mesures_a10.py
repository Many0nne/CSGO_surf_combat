# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Mesures de l'étape A10 (#694), pour la vue dynamique et la vue fixe : temps des phases, instant des dégâts, roulis
sur l'axe de la lame entre la tenue et le départ de la levée, fil en tête pendant la levée, largeur des avant-bras par
image (analytique), et pour la vue dynamique l'écart entre le centre de l'écran et la visée réelle (direction de la
vue) à l'image des dégâts et au maximum. Avec A10_CORRIGER=0 : les mêmes mesures sur les épaules d'A9 (avant).

Usage (dossier anim) : uv run mesures_a10.py <sortie.json>
"""

import json
import math
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
import specs_a10 as sp

CENTRE = [0, -2.9, 0]
T_LEV = sp.a8.T_LEVEE * sp.VITESSE
FIN_LEV = sp.a9.FIN_LEVEE * sp.VITESSE


# Cette méthode permet de trouver l'image des dégâts lorsque le centre de la lame passe au plus près du centre de
# l'écran pendant la levée (même règle qu'A9).
def image_degats(frames):
    best, deg = 9.0, 0
    for i, f in enumerate(frames):
        if T_LEV <= f["t"] <= FIN_LEV + 0.05:
            u, v, ok = pl.project(pl.apply(f["M"], CENTRE))
            d = math.hypot(u - 0.5, (v - 0.5) * 9 / 16) if ok else 9.0
            if d < best:
                best, deg = d, i
    return deg


# Cette méthode permet de mesurer une piste (dynamique ou fixe) lorsqu'on rend le compte rendu de l'étape.
def mesurer(nom):
    track = sp.PISTES[nom]
    frames = motion.build_frames_track(track)
    i_lev = int(math.ceil(T_LEV * sp.a9.FPS))
    roll, rot = [], []
    for a, b in zip(frames, frames[1:]):
        rel = Rotation.from_matrix(a["R"].T @ b["R"]).as_rotvec()
        rot.append(math.degrees(np.linalg.norm(rel)))
        roll.append(math.degrees(rel[1]))
    signes = {int(np.sign(r)) for r in roll[:i_lev] if abs(r) > 0.05}
    tr = [r for r in motion.tranche_report(frames) if i_lev <= r["image"] <= int(FIN_LEV * sp.a9.FPS)]
    deg = image_degats(frames)
    largeurs = [{s: round(pl.apparent_width(f["arms"][s]) or 0.0, 3) for s in ("Right", "Left")} for f in frames]
    out = {"temps": sp.TEMPS, "image_degats": deg, "t_degats": round(deg / sp.a9.FPS, 3),
           "tenue_a_levee_roulis_cumule_deg": round(sum(abs(x) for x in roll[:i_lev]), 2),
           "tenue_a_levee_roulis_change_de_signe": len(signes) > 1,
           "levee_fil_en_tete": f"{sum(r['fil_en_tete'] for r in tr)}/{len(tr)}",
           "avant_bras_max": {s: max(w[s] for w in largeurs) for s in ("Right", "Left")},
           "defauts_bras": [i for i, f in enumerate(frames) if any(pl.check_arm(a) for a in f["arms"].values())],
           "avant_bras_par_image": largeurs}
    vues = [track["frames"][i]["vue"] for i in range(len(frames))]
    # visée réelle = axe de la caméra tournée (lacet, roulis, tangage) ; écart au centre de l'écran du joueur = angle
    # entre cet axe et l'axe de la caméra au repos
    ecarts = []
    for v in vues:
        yaw, roll_v, pitch = (list(v) + [0.0])[:3]  # convention de motion.build_frames_track
        V = Rotation.from_euler("yxz", [yaw, pitch, roll_v], degrees=True).as_matrix()
        ecarts.append(math.degrees(math.acos(np.clip(-V[:, 2].dot([0, 0, -1]), -1, 1))))
    out["ecart_visee_degats_deg"] = round(ecarts[deg], 1)
    out["ecart_visee_max_deg"] = round(max(ecarts), 1)
    return out


if __name__ == "__main__":
    res = {nom: mesurer(nom) for nom in sp.PISTES}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for nom, r in res.items():
        print(nom, {k: v for k, v in r.items() if k != "avant_bras_par_image"})
