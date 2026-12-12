# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Mesures de l'attaque A8 (#694) : rotation de l'arme et roulis autour de l'axe de la lame entre le repos et le départ
de la levée (par image et cumulés), fil en tête pendant la levée, image des dégâts, et pour la vue dynamique l'écart
entre le centre de l'écran et la visée réelle du joueur (à l'image des dégâts et au maximum) avec la position de la lame
par rapport au réticule réel.

Usage (dossier anim) : uv run mesures_a8.py <sortie.json>
"""

import json
import math
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
import specs_a8 as sp

CENTRE = [0, -2.9, 0]


# Cette méthode permet de trouver l'image des dégâts : centre de la lame au plus près du réticule pendant la levée
# (réticule de l'écran ; avec `V`, le réticule réel de la visée du joueur).
def image_degats(frames, vues=None):
    best, idx = 9.0, 0
    for i, f in enumerate(frames):
        if not (sp.T_LEVEE <= f["t"] <= 1.0):
            continue
        c = pl.apply(f["M"], CENTRE)
        if vues is not None:
            c = vues[i] @ c
        u, v, ok = pl.project(c)
        d = math.hypot(u - 0.5, (v - 0.5) * 9 / 16) if ok else 9.0
        if d < best:
            best, idx = d, i
    return idx


# Cette méthode permet de mesurer une version de la piste (rotation, roulis, fil en tête, dégâts).
def mesurer(name):
    frames = motion.build_frames_track(sp.PISTES[name])
    i_lev = int(round(sp.T_LEVEE * sp.FPS))
    rot, roll = [], []
    for a, b in zip(frames, frames[1:]):
        rel = Rotation.from_matrix(a["R"].T @ b["R"]).as_rotvec()
        rot.append(math.degrees(np.linalg.norm(rel)))
        roll.append(math.degrees(rel[1]))
    tranche = motion.tranche_report(frames)
    levee = [r for r in tranche if i_lev <= r["image"] <= 29]
    signes = {int(np.sign(r)) for r in roll[:i_lev] if abs(r) > 0.05}
    return frames, {
        "images_repos_a_levee": [0, i_lev],
        "rotation_par_image_deg": [round(x, 1) for x in rot[:i_lev]],
        "rotation_cumulee_deg": round(sum(rot[:i_lev]), 1),
        "roulis_par_image_deg": [round(x, 2) for x in roll[:i_lev]],
        "roulis_cumule_deg": round(sum(abs(x) for x in roll[:i_lev]), 1),
        "roulis_changement_de_signe": len(signes) > 1,
        "levee_fil_en_tete": f"{sum(r['fil_en_tete'] for r in levee)}/{len(levee)}",
        "levee_angle_plan_max": max(r["angle_plan"] for r in levee),
        "roulis_max_par_image_toute_la_piste": round(max(abs(x) for x in roll), 1),
        "rotation_max_par_image_toute_la_piste": round(max(rot), 1),
        "image_degats": image_degats(frames),
    }


if __name__ == "__main__":
    res = {}
    for name in sp.PISTES:
        frames, m = mesurer(name)
        res[name] = m
    # vue dynamique : écart entre le centre de l'écran et la visée réelle, lame par rapport au réticule réel
    frames, _ = mesurer("Attaque1Dyn")
    V = [Rotation.from_euler("yxz", f["vue"], degrees=True).as_matrix() for f in sp.FRAMES]
    ecart = [math.degrees(math.acos(np.clip((Vi @ [0, 0, -1]).dot([0, 0, -1]), -1, 1))) for Vi in V]
    i_d = res["Attaque1Dyn"]["image_degats"]
    c = V[i_d] @ pl.apply(frames[i_d]["M"], CENTRE)
    u, v, _ = pl.project(c)
    dirc = pl.unit(c)
    res["vue_dynamique"] = {
        "ecart_visee_a_l_image_des_degats_deg": round(ecart[i_d], 1),
        "lacet_tangage_roulis_a_l_image_des_degats": [round(x, 1) for x in sp.FRAMES[i_d]["vue"]],
        "ecart_visee_max_deg": round(max(ecart), 1),
        "image_ecart_max": int(np.argmax(ecart)),
        "lame_centre_par_rapport_au_reticule_reel_uv": [round(u - 0.5, 3), round(v - 0.5, 3)],
        "lame_centre_angle_au_reticule_reel_deg": round(math.degrees(math.acos(np.clip(dirc.dot([0, 0, -1]), -1, 1))), 1),
        "image_degats_selon_reticule_reel": image_degats(frames, V),
    }
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(res, ensure_ascii=False))
