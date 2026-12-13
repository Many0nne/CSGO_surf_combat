# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Contrôles de l'étape H3 (#694) : ceux de H2 (`controle_h2`), plus, à chaque image, pour les bras :
- haut de bras (épaule → coude) ou coude dans le cadre (oui / non, par bras, contrôle du rig `pose_lib.check_arm`) ;
- largeur max de chaque avant-bras à l'écran (part de la largeur d'écran, sur la partie dans le cadre) ;
- couverture des bras (calcul de `controle_h2`, cylindres) ; la couverture mesurée sur le rendu Studio à fond uni est
  ajoutée par `videos_h3.py`.
Résumés : max sur la montée (jusqu'au sommet) et sur la chute (fin de suspension → fin de l'élan).

Usage (dossier anim) : uv run controle_h3.py <sortie.json>
"""

import json
import os
import sys

os.environ["S2_SPEC"] = "specs_h3"
import numpy as np  # noqa: E402

import controle_h2 as c2h  # noqa: E402
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402

sp = c2h.sp
FPS = sp.FPS


# Cette méthode permet de mesurer la largeur max d'un avant-bras à l'écran (part de la largeur d'écran) sur sa partie
# dans le cadre ; 0 s'il est hors du cadre.
def largeur_avant_bras(a):
    best = 0.0
    for t in np.linspace(0, 1, 40):
        p = a["wrist"] + (a["elbow"] - a["wrist"]) * t
        if pl.project(p)[2]:
            best = max(best, 0.85 / (-p[2] * 2 * 16 / 9))
    return round(best, 3)


# Cette méthode permet de dire si le haut d'un bras ou son coude se voit (défauts « visible » du contrôle du rig).
def haut_de_bras_vu(a):
    return any("visible" in d for d in pl.check_arm(a))


# Cette méthode permet de contrôler la voie H3 (mesures de H2 et bras image par image).
def controler():
    out = c2h.controler("H3")
    tp = sp.INFOS["H3"]["temps"]
    frames = motion.build_frames_track(sp.PISTES["LourdH3"])
    i_som, i_sus, i_elan = (int(round(tp[k][1] * FPS)) for k in ("arme", "suspension", "elan"))
    par_image = {}
    for i, f in enumerate(frames):
        par_image[i] = {
            "couverture_calcul": out["7_bras"]["couverture_par_image"][i],
            "largeur_droit": largeur_avant_bras(f["arms"]["Right"]), "largeur_gauche": largeur_avant_bras(f["arms"]["Left"]),
            "haut_de_bras_droit": haut_de_bras_vu(f["arms"]["Right"]), "haut_de_bras_gauche": haut_de_bras_vu(f["arms"]["Left"]),
        }
    montee, chute = range(0, i_som + 1), range(i_sus, i_elan + 1)

    # Cette méthode permet de résumer une plage d'images.
    def resume(r):
        return {"couverture_calcul_max": max(par_image[i]["couverture_calcul"] for i in r),
                "largeur_max_droit": max(par_image[i]["largeur_droit"] for i in r),
                "largeur_max_gauche": max(par_image[i]["largeur_gauche"] for i in r),
                "images_avant_bras_plus_de_0_12": [i for i in r if max(par_image[i]["largeur_droit"], par_image[i]["largeur_gauche"]) > 0.12],
                "images_haut_de_bras_ou_coude": [i for i in r if par_image[i]["haut_de_bras_droit"] or par_image[i]["haut_de_bras_gauche"]]}

    out["9_bras_style_jeu"] = {"montee": resume(montee), "chute": resume(chute), "piste": resume(range(len(frames))),
                               "par_image": par_image}
    return out


if __name__ == "__main__":
    res = {"H3": controler()}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=float)
    r = res["H3"]
    for k in ("1_tranchant", "2_poids", "3_plan_vertical", "4_vue", "5_degats", "6_temps", "7_bras", "8_lame_arme"):
        print(" ", k, {a: b for a, b in r[k].items() if not isinstance(b, dict)})
    for k in ("montee", "chute", "piste"):
        print("  9", k, r["9_bras_style_jeu"][k])
