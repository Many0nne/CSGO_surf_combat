# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Mesures de l'attaque 1 (#694, A7), image par image : profondeur et distance des mains contre le repos, part d'écran
de l'arme et des bras (aperçu Blender), fil en tête et angle avec le plan de la lame, rotation de vue, vitesse de la
pointe, image des dégâts (centre de la lame au plus près du réticule pendant la levée), durées des quatre temps.

Usage (dossier anim) : uv run mesures_a7.py <mesures.json Blender> <sortie.json>
"""

import json
import math
import sys

import numpy as np

import motion
import pose_lib as pl
import specs_a7 as sp


# Cette méthode permet de mesurer l'attaque image par image et d'en tirer les chiffres du compte rendu.
def mesurer(blender):
    frames = motion.build_frames_track(sp.PISTES["Attaque1"])
    tranche = {r["image"]: r for r in motion.tranche_report(frames)}
    rest = np.asarray(sp.REST["H"], float)
    rows, best, degats = [], 9.0, 0
    for i, (f, e) in enumerate(zip(frames, sp.ETATS)):
        H = f["H"]
        c = pl.apply(f["M"], [0, -2.9, 0])
        u, v, ok = pl.project(c)
        if 0.5 <= e["t"] <= 1.1 and ok:
            d = math.hypot(u - 0.5, (v - 0.5) * 9 / 16)
            if d < best:
                best, degats = d, i
        m = blender[f"Attaque1_{i:04d}"]
        r = tranche.get(i, {})
        rows.append({"image": i, "t": round(e["t"], 3), "prof_mains": round(float(-H[2]), 2),
                     "prof_rapport_repos": round(float(-H[2] / -rest[2]), 2), "arme": round(m["arme"], 3),
                     "bras": round(m["bras"], 3), "vue": [round(x, 1) for x in sp.FRAMES[i]["vue"]],
                     "v_pointe": round(e["v_pointe"], 1), "fil_en_tete": r.get("fil_en_tete"),
                     "angle_plan": r.get("angle_plan"), "tenue_poignet": round(e["tenue"], 2)})
    levee = [r for r in rows if 0.55 <= r["t"] <= 1.0]
    return {
        "temps": {"descente": [0.0, 0.40], "bas_tenu": [0.40, 0.52], "levee": [0.52, 0.95], "chute": [0.95, 1.35],
                  "releve": [1.35, sp.T_FIN]},
        "image_degats": degats,
        "t_degats": round(degats / sp.FPS, 3),
        "prof_mains_min_max": [min(r["prof_mains"] for r in rows), max(r["prof_mains"] for r in rows)],
        "prof_rapport_repos_max": max(r["prof_rapport_repos"] for r in rows),
        "arme_part_ecran": {"repos": rows[0]["arme"], "levee_moy": round(float(np.mean([r["arme"] for r in levee])), 3),
                            "levee_max": max(r["arme"] for r in levee)},
        "bras_part_ecran_max": max(r["bras"] for r in rows),
        "levee_fil_en_tete": sum(1 for r in levee if r["fil_en_tete"]) / len(levee),
        "levee_angle_plan_max": max(r["angle_plan"] or 0 for r in levee),
        "vue_lacet_min_max": [min(r["vue"][0] for r in rows), max(r["vue"][0] for r in rows)],
        "vue_tangage_min_max": [min(r["vue"][1] for r in rows), max(r["vue"][1] for r in rows)],
        "pointe_pic_studs_s": max(r["v_pointe"] for r in rows),
        "images": rows,
    }


if __name__ == "__main__":
    res = mesurer(json.load(open(sys.argv[1], encoding="utf-8")))
    json.dump(res, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps({k: v for k, v in res.items() if k != "images"}, ensure_ascii=False, indent=1))
