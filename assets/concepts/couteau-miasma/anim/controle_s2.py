# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Contrôles de l'étape S2 (#694), dans l'ordre du brief, sur les images bâties par motion (vue dynamique) :

1. tranchant : pendant la chute (lame à plus de 60°/s), image par image, le fil (-X) en tête et l'angle entre le fil et la vitesse du milieu de
   la lame (0° = le fil fend l'air droit devant lui) ; angle à l'image des dégâts ;
2. poids : vitesse angulaire de la lame (°/s) de la suspension au bas, plus forte décélération d'une image à l'autre,
   sens de rotation de la lame autour de la normale de sa face (une inversion = poignet qui retourne la lame) ; roulis
   sur l'axe de la lame entre la tenue et le sommet de l'armé ;
3. lame visible à l'impact : part de la lame (20 points du talon à la pointe) dans le cadre 16:9, longueur visible à
   l'écran (part de la hauteur), distance de la lame au réticule (largeurs d'écran), et « à plat » = |normale de la face · rayon de vue| (0 = sur la tranche, 1 = à plat).

Plus : temps (dégâts, durée), défauts des bras, épaisseur max des avant-bras ; S2 bis : part de la lame dans le cadre et
largeur des avant-bras pendant l'armé et la suspension, angle du fil sur les trois images autour des dégâts.

Usage (dossier anim) : [S2_SPEC=specs_s2b] uv run controle_s2.py <sortie.json> [voie ...]
"""

import importlib
import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation

import motion
import pose_lib as pl
sp = importlib.import_module(os.environ.get("S2_SPEC", "specs_s2"))  # S2 bis : S2_SPEC=specs_s2b

LAME = [np.array([0.0, 0.0, 0.0]) * (1 - a) + pl.REP["Pointe"] * a for a in np.linspace(0, 1, 20)]


# Cette méthode permet de mesurer la lame d'une image à l'écran lorsqu'on contrôle sa visibilité : part des points dans
# le cadre, longueur visible (part de la hauteur de l'écran), « à plat ».
def visibilite(f):
    pts = [pl.project(pl.apply(f["M"], p)) for p in LAME]
    dedans = [(x, y) for x, y, ok in pts if ok]
    long = sum(math.hypot((a[0] - b[0]) * 16 / 9, a[1] - b[1]) for a, b in zip(dedans, dedans[1:]))
    c = pl.apply(f["M"], sp.CENTRE)
    plat = abs(pl.unit(f["R"][:, 2]).dot(pl.unit(c)))
    return round(len(dedans) / len(pts), 2), round(long, 2), round(float(plat), 2)


# Cette méthode permet de contrôler une voie lorsqu'on prépare sa livraison (trois points du brief, temps, bras).
def controler(nom):
    info = sp.INFOS[nom]
    frames = motion.build_frames_track(sp.PISTES["Lourd" + nom])
    tp, deg = info["temps"], info["image_degats"]
    face = np.array(info["face"])
    tr = {r["image"]: r for r in motion.tranche_report(frames)}
    i_sus, i_chute, i_elan, i_bas = (int(round(tp[k][0] * sp.FPS)) for k in ("suspension", "chute", "elan", "bas"))
    i_fin_bas = int(round(tp["bas"][1] * sp.FPS))
    # 1. tranchant
    lignes, angles_fil = [], {}
    for i in range(i_chute, i_bas + 1):
        a, b = frames[i - 1], frames[i]
        v = pl.apply(b["M"], sp.CENTRE) - pl.apply(a["M"], sp.CENTRE)
        fil = -b["R"][:, 0]
        ang = math.degrees(math.acos(np.clip(pl.unit(v).dot(fil), -1, 1))) if np.linalg.norm(v) > 1e-6 else None
        angles_fil[i] = None if ang is None else round(ang, 1)
    # le fil ne « tranche » que si la lame bouge : images de la chute où elle tourne à plus de 60°/s
    # 2. poids : vitesse angulaire de la direction de la lame, et son sens autour de la normale de la face au sommet
    dirs = [-f["R"][:, 1] for f in frames]
    vit, sens = [0.0], [0.0]
    for a, b in zip(dirs, dirs[1:]):
        vit.append(math.degrees(math.acos(np.clip(a.dot(b), -1, 1))) * sp.FPS)
        sens.append(float(np.cross(a, b).dot(face)))
    fen = range(i_sus, i_fin_bas + 1)
    chute = [i for i in range(i_chute + 1, i_elan + 1) if vit[i] > 60]
    decel = max((vit[i - 1] - vit[i]) for i in range(i_chute + 1, i_fin_bas + 1))
    signes = [int(np.sign(sens[i])) for i in range(i_chute + 1, i_bas + 1) if vit[i] > 30]
    roulis = []
    i_som = int(round(tp["arme"][1] * sp.FPS))
    for a, b in zip(frames[:i_som], frames[1:i_som + 1]):
        roulis.append(abs(math.degrees(Rotation.from_matrix(a["R"].T @ b["R"]).as_rotvec()[1])))
    # 3. visibilité
    vis = {i: visibilite(frames[i]) for i in range(i_chute, i_bas + 1)}
    largeurs = [pl.apparent_width(a) or 0.0 for f in frames for a in f["arms"].values()]
    # S2 bis : la lame levée doit se voir pendant la suspension, sans que les avant-bras couvrent l'écran
    sus = {i: visibilite(frames[i])[0] for i in range(i_sus, i_chute + 1)}
    # la lame ne doit jamais frôler la caméra (un aplat qui couvre l'écran) : plus petite distance caméra-lame
    degagement = min(min(float(np.linalg.norm(pl.apply(f["M"], p))) for p in LAME[3:]) for f in frames)
    larg_arme = {i: {s_: round(pl.apparent_width(a) or 0.0, 3) for s_, a in frames[i]["arms"].items()}
                 for i in range(0, i_chute + 1)}
    out = {
        "temps": tp, "image_degats": deg, "t_degats": round(deg / sp.FPS, 3), "duree": tp["releve"][1],
        "tranchant": {"fil_en_tete_chute": f"{sum(tr[i]['fil_en_tete'] for i in chute)}/{len(chute)}",
                      "angle_fil_vitesse_degats": angles_fil.get(deg),
                      "angle_fil_vitesse_autour_degats": [angles_fil.get(i) for i in (deg - 1, deg, deg + 1)], "angle_fil_vitesse_par_image": angles_fil},
        "poids": {"vitesse_angulaire_par_image": {i: round(vit[i]) for i in fen},
                  "decel_max_deg_s_par_image": round(decel), "sens_constant_chute_elan": len(set(signes)) <= 1,
                  "roulis_axe_lame_tenue_sommet_max_deg": round(max(roulis), 2) if roulis else 0.0},
        "visible": {"degats": {**dict(zip(("part_dans_cadre", "longueur_ecran", "a_plat"), vis[deg])),
                               "distance_reticule": round(sp.distance_reticule(frames[deg]), 3)},
                    "par_image": {i: vis[i] for i in vis}},
        "degagement_camera_min_studs": round(degagement, 2),
        "suspension": {"part_lame_dans_cadre_min": min(sus.values()), "part_lame_par_image": sus,
                       "avant_bras_max_arme_suspension": max(max(w.values()) for w in larg_arme.values()),
                       "avant_bras_par_image": larg_arme},
        "bras": {"defauts": [i for i, f in enumerate(frames) if any(pl.check_arm(a) for a in f["arms"].values())],
                 "avant_bras_max": round(max(largeurs), 3)},
        "mains_ecran": {i: [round(x, 2) for x in pl.project(np.asarray(f["H"]))[:2]] for i, f in enumerate(frames)
                        if i % 3 == 0 or i == deg},
        "pointe_ecran": {i: [round(x, 2) for x in pl.project(pl.apply(f["M"], pl.REP["Pointe"]))[:2]]
                         for i, f in enumerate(frames) if i % 3 == 0 or i == deg},
    }
    return out


if __name__ == "__main__":
    voies = sys.argv[2:] or list(sp.INFOS)
    res = {nom: controler(nom) for nom in voies}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for nom, r in res.items():
        print(f"== {nom} dégâts image {r['image_degats']} ({r['t_degats']} s), durée {r['duree']} s")
        print("  1 tranchant", {k: v for k, v in r["tranchant"].items() if k != "angle_fil_vitesse_par_image"})
        print("    angle fil/vitesse", r["tranchant"]["angle_fil_vitesse_par_image"])
        print("  2 poids", {k: v for k, v in r["poids"].items() if k != "vitesse_angulaire_par_image"})
        print("    °/s", r["poids"]["vitesse_angulaire_par_image"])
        print("  3 visible aux dégâts", r["visible"]["degats"], " par image", r["visible"]["par_image"])
        print("  suspension", {k: v for k, v in r["suspension"].items() if k != "avant_bras_par_image"})
        print("  bras", r["bras"], "dégagement caméra", r["degagement_camera_min_studs"])
        print("  mains", r["mains_ecran"])
        print("  pointe", r["pointe_ecran"])
