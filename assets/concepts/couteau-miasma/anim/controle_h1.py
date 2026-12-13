# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Contrôles de l'étape H1 (#694), dans l'ordre du brief, sur les images bâties par motion (vue dynamique, secousse B) :

1. tranchant : angle fil / trajectoire du milieu de la lame sur les 3 images autour des dégâts (≤ 15°) ;
2. poids : vitesse angulaire de la lame par image, plus forte décélération d'une image à l'autre hors impact (≤ 60°/s ;
   impact = les images que la cible ralentit, 0,1 s après les dégâts, où la lame la traverse), sens de rotation constant de la
   suspension au bas (pas d'inversion du poignet), rotation et descente de la pointe après l'impact ;
3. plan vertical : inclinaison de la lame à l'écran (max, de la fin de l'armé à la fin de l'élan, images où la lame se
   voit), position des mains en largeur quand elles sont dans le cadre, écart des poignets et des coudes ;
4. vue : tangage max pendant l'armé (≤ 3°) ;
5. lame aux dégâts : distance au réticule (largeurs d'écran), part dans le cadre ;
6. temps : armé, suspension, chute (fin de suspension → dégâts), dégâts, durée.
Plus : avant-bras (largeur max, défauts), angle de la pointe en arrière pendant l'armé, écart de la face au sommet.

Usage (dossier anim) : uv run controle_h1.py <sortie.json> [voie ...]
"""

import json
import math
import os
import sys

os.environ.setdefault("S2_SPEC", "specs_h1")  # H2 : controle_h2 le règle sur specs_h2
import numpy as np  # noqa: E402

import controle_s2 as c2  # noqa: E402
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402

sp = c2.sp
FPS = sp.FPS


# Cette méthode permet de mesurer l'inclinaison de la lame à l'écran (degrés depuis la verticale) lorsqu'au moins deux
# points de la lame sont dans le cadre et que la lame y mesure au moins 8 % de la hauteur (en deçà, un bout de lame
# vu de près donne un angle sans signification) ; None sinon.
def inclinaison(f):
    pts = [pl.project(pl.apply(f["M"], p)) for p in c2.LAME]
    dedans = [(x, y) for x, y, ok in pts if ok]
    if len(dedans) < 2:
        return None
    (x0, y0), (x1, y1) = dedans[0], dedans[-1]
    dx, dy = (x1 - x0) * 16 / 9, y1 - y0
    if math.hypot(dx, dy) < 0.08:
        return None
    return round(math.degrees(math.atan2(abs(dx), abs(dy))), 1)


# Cette méthode permet de contrôler une voie lorsqu'on prépare sa livraison (six points du brief, bras).
def controler(nom):
    base = c2.controler(nom)
    info = sp.INFOS[nom]
    frames = motion.build_frames_track(sp.PISTES["Lourd" + nom])
    tp, deg = info["temps"], info["image_degats"]
    i_som, i_sus = (int(round(tp[k][1] * FPS)) for k in ("arme", "suspension"))
    i_fin_elan, i_fin_bas = (int(round(tp[k][1] * FPS)) for k in ("elan", "bas"))
    # 2. poids
    dirs = [-f["R"][:, 1] for f in frames]
    face = np.array(info["face"])
    vit, sens = [0.0], [0.0]
    for a, b in zip(dirs, dirs[1:]):
        vit.append(math.degrees(math.acos(np.clip(a.dot(b), -1, 1))) * FPS)
        sens.append(float(np.cross(a, b).dot(face)))
    f0, f1 = tp.get("frein", [deg / FPS, deg / FPS + 0.1])
    impact = set(range(int(round(f0 * FPS)) + 1, int(round(f1 * FPS)) + 1))  # images que la résistance de la cible ralentit
    decels = {i: round(vit[i - 1] - vit[i]) for i in range(i_sus + 1, i_fin_bas + 1)}
    hors = {i: d for i, d in decels.items() if i not in impact}
    signes = {i: int(np.sign(sens[i])) for i in range(i_sus + 1, i_fin_bas + 1) if vit[i] > 30}
    elev = [round(math.degrees(math.asin(np.clip(d[1], -1, 1))), 1) for d in dirs]  # pointe au-dessus (+) de l'horizon
    pointe_v = [round(pl.project(pl.apply(f["M"], pl.REP["Pointe"]))[1], 2) for f in frames]
    # 3. plan vertical
    incl = {i: inclinaison(frames[i]) for i in range(i_som, i_fin_elan + 1)}
    mains_u = {}
    for i in range(i_som - 6, i_fin_bas + 1):
        uu, vv, ok = pl.project(np.asarray(frames[i]["H"]))
        if ok:
            mains_u[i] = round(uu, 3)
    poignets = [np.linalg.norm(f["arms"]["Right"]["wrist"] - f["arms"]["Left"]["wrist"]) for f in frames]
    coudes = {i: round(float(np.linalg.norm(frames[i]["arms"]["Right"]["elbow"] - frames[i]["arms"]["Left"]["elbow"])), 2)
              for i in range(0, i_fin_bas + 1)}
    largeurs = {i: {s_: round(pl.apparent_width(a) or 0.0, 3) for s_, a in frames[i]["arms"].items()}
                for i in range(len(frames))}
    # 4. vue (sans la secousse, qui ne joue qu'après les dégâts)
    tangage = [v[2] for v in info["vues_sans_secousse"]]
    vis = c2.visibilite(frames[deg])
    out = {
        "1_tranchant": {"angle_fil_trajectoire_autour_degats": base["tranchant"]["angle_fil_vitesse_autour_degats"],
                        "par_image": base["tranchant"]["angle_fil_vitesse_par_image"]},
        "2_poids": {"decel_max_hors_impact_deg_s": max(hors.values()), "decel_max_impact_deg_s": max(decels[i] for i in impact),
                    "sens_constant_suspension_bas": len(set(signes.values())) <= 1,
                    "vitesse_deg_s": {i: round(vit[i]) for i in range(i_sus - 2, i_fin_bas + 1)},
                    "decel_par_image": decels,
                    "pointe_elevation_deg": {i: elev[i] for i in range(i_sus - 2, i_fin_bas + 1)},
                    "rotation_apres_impact_deg": round(elev[deg] - min(elev[deg:i_fin_bas + 1]), 1),
                    "pointe_v_ecran": {i: pointe_v[i] for i in range(deg - 2, i_fin_bas + 1)}},
        "3_plan_vertical": {"inclinaison_ecran_max_deg": max((x for x in incl.values() if x is not None), default=None),
                            "inclinaison_par_image": incl,
                            "mains_u_min_max": [min(mains_u.values()), max(mains_u.values())] if mains_u else None,
                            "mains_u_par_image": mains_u,
                            "ecart_poignets_studs": round(float(np.mean(poignets)), 2),
                            "ecart_coudes_studs_min_max_armé_chute": [min(coudes[i] for i in range(i_som - 6, i_fin_elan + 1)),
                                                                     max(coudes[i] for i in range(i_som - 6, i_fin_elan + 1))]},
        "4_vue": {"tangage_max_arme_deg": round(max(tangage[:i_sus + 1]), 2),
                  "tangage_min_deg": round(min(tangage), 2)},
        "5_degats": {"distance_reticule": round(sp.distance_reticule(frames[deg]), 3), "part_dans_cadre": vis[0],
                     "longueur_ecran": vis[1], "a_plat": vis[2]},
        "6_temps": {"arme_s": tp["arme"][1], "suspension_s": round(tp["suspension"][1] - tp["suspension"][0], 3),
                    "chute_s": round(deg / FPS - tp["suspension"][1], 3), "degats_s": round(deg / FPS, 3),
                    "image_degats": deg, "duree_s": tp["releve"][1]},
        "bras": {"defauts": base["bras"]["defauts"], "avant_bras_max": base["bras"]["avant_bras_max"],
                 "avant_bras_par_image": largeurs},
        "armé": {"pointe_arriere_deg": tp["pointe_arriere_deg"], "ecart_face_sommet_deg": tp["ecart_face_fin_suspension_deg"],
                 "degagement_camera_min_studs": base["degagement_camera_min_studs"]},
        "mains_ecran": base["mains_ecran"], "pointe_ecran": base["pointe_ecran"],
    }
    return out


if __name__ == "__main__":
    voies = sys.argv[2:] or list(sp.INFOS)
    res = {nom: controler(nom) for nom in voies}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=float)
    for nom, r in res.items():
        print(f"== {nom}")
        for k in ("1_tranchant", "2_poids", "3_plan_vertical", "4_vue", "5_degats", "6_temps", "armé"):
            print(" ", k, {a: b for a, b in r[k].items() if not isinstance(b, dict)})
        p = r["2_poids"]
        print("    °/s", p["vitesse_deg_s"])
        print("    élévation", p["pointe_elevation_deg"])
        print("    inclinaison", r["3_plan_vertical"]["inclinaison_par_image"])
        print("    mains u", r["3_plan_vertical"]["mains_u_par_image"])
        print("  bras", r["bras"]["defauts"], r["bras"]["avant_bras_max"])
        print("  mains", r["mains_ecran"])
        print("  pointe", r["pointe_ecran"])
