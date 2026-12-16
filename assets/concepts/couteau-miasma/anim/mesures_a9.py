# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Mesures de l'étape A9 (#694) : pour les tenues R0 à R3, roulis, angle entre la face de l'œil et la caméra, angle
demandé à la pupille pour regarder le joueur ; pour les vitesses V0 à V2, temps des phases, pic de vitesse de la pointe,
instant des dégâts, contrôle du roulis entre la tenue et le départ de la levée, fil en tête pendant la levée.

Usage (dossier anim) : uv run mesures_a9.py <sortie.json>
"""

import json
import math
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
import specs_a9 as sp

CENTRE = [0, -2.9, 0]


# Cette méthode permet de mesurer une tenue (première image de la piste de respiration).
def mesure_tenue(nom):
    f = motion.build_frames_track(sp.PISTES["Tenue" + nom])[0]
    eye = pl.apply(f["M"], pl.REP["OeilCentre"])
    return {"roulis_deg": sp.TENUES[nom], "face_oeil_camera": round(float(f["R"][:, 2].dot(pl.unit(-eye))), 2),
            "angle_face_camera_deg": round(math.degrees(math.acos(np.clip(f["R"][:, 2].dot(pl.unit(-eye)), -1, 1))), 1),
            "pupille_demandee_deg": round(f["asked"], 1), "pupille_tient": f["asked"] <= pl.PUPIL_MAX,
            "fil_vers_le_fond": round(float((-f["R"][:, 0]).dot([0, 0, -1])), 2)}


# Cette méthode permet de mesurer une vitesse : temps, pic de pointe, dégâts, roulis tenue → levée, fil en tête.
def mesure_vitesse(nom):
    s = sp.VITESSES[nom]
    frames = motion.build_frames_track(sp.PISTES["Attaque" + nom])
    t_lev = sp.a8.T_LEVEE * s
    i_lev = int(math.ceil(t_lev * sp.FPS))
    roll, rot = [], []
    for a, b in zip(frames, frames[1:]):
        rel = Rotation.from_matrix(a["R"].T @ b["R"]).as_rotvec()
        rot.append(math.degrees(np.linalg.norm(rel)))
        roll.append(math.degrees(rel[1]))
    tip = np.array([pl.apply(f["M"], pl.REP["Pointe"]) for f in frames])
    v = np.linalg.norm(np.diff(tip, axis=0), axis=1) * sp.FPS
    best, deg = 9.0, 0
    for i, f in enumerate(frames):
        if t_lev <= f["t"] <= sp.FIN_LEVEE * s + 0.05:
            u, vv, ok = pl.project(pl.apply(f["M"], CENTRE))
            dd = math.hypot(u - 0.5, (vv - 0.5) * 9 / 16) if ok else 9.0
            if dd < best:
                best, deg = dd, i
    tr = [r for r in motion.tranche_report(frames) if i_lev <= r["image"] <= int(sp.FIN_LEVEE * s * sp.FPS)]
    signes = {int(np.sign(r)) for r in roll[:i_lev] if abs(r) > 0.05}
    return {"facteur_duree": s, "temps": sp.TEMPS[nom], "image_degats": deg, "t_degats": round(deg / sp.FPS, 3),
            "pointe_pic_studs_s": round(float(v.max()), 1), "t_pic": round((int(np.argmax(v)) + 1) / sp.FPS, 3),
            "tenue_a_levee_images": [0, i_lev], "tenue_a_levee_rotation_cumulee_deg": round(sum(rot[:i_lev]), 1),
            "tenue_a_levee_roulis_cumule_deg": round(sum(abs(x) for x in roll[:i_lev]), 1),
            "tenue_a_levee_roulis_change_de_signe": len(signes) > 1,
            "levee_fil_en_tete": f"{sum(r['fil_en_tete'] for r in tr)}/{len(tr)}",
            "rotation_max_par_image_deg": round(max(rot), 1), "duree_totale_s": round(frames[-1]["t"], 3)}


if __name__ == "__main__":
    res = {"tenue_recommandee": sp.TENUE_RECO,
           "tenues": {n: mesure_tenue(n) for n in sp.TENUES},
           "vitesses": {n: mesure_vitesse(n) for n in sp.VITESSES}}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(res, ensure_ascii=False, indent=1))
