# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Étape E1b (#694) : Equip « Soulevée » de MIASMA refait (A2, A3), d'après la relecture de l'étape 1.

Retours sur A : écran vide jusqu'à 0,30 s, geste visible en 9 images, aucun poids (la lame ne pend jamais, coup de
fouet à 352 °/s, dépassement de 4,4° invisible). Voulu :
- mains et manche visibles dès 0,10 s, entrés par le bas droit ;
- montée avec effort (0,10 → ≈ 0,50 s), départ lent ; la lame pend : aux deux tiers de la course des mains, son axe
  est encore à ≥ 40° sous R2 (pointe vers le bas gauche), face à l'œil vers le joueur ;
- relevé de la lame (≈ 0,50 → 0,85 s) par son élan, ≤ 250 °/s ;
- dépassement franc au-delà de R2 (A2 : 8°, A3 : 12°), elle retombe, les mains accusent le poids (−0,05 à −0,08 stud)
  puis reviennent ; R2 (0,05 stud, 1°) atteinte entre 1,05 et 1,15 s ; piste ≤ 1,5 s, dernière image R2 exacte ;
- réveil de l'œil inchangé (specs_ie1).

La lame tourne dans le plan qui va de R2 vers le bas gauche (axe proche de celui de la caméra) : la face à l'œil reste
tournée vers le joueur. Construction, bras, pupille et mesures : specs_ie1.equip.

Usage (dossier anim) : uv run specs_ie1b.py <dossier_sortie>  → poses.json (EquipA2, RaccordA2, EquipA3, RaccordA3),
rapport.json ; uv run specs_ie1b.py --grille A2|A3 : réglage du poignet sans bras.
"""

import itertools
import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import specs_ie1 as ie  # noqa: E402

B_R2, H_R2, FPS = ie.B_R2, ie.H_R2, ie.FPS
PENDUE = 65.0  # direction de référence du plan de la levée : 65° sous R2, vers le bas gauche
SOUS = ie.unit(ie.s1.tourne(B_R2, [0.0, 0.0, 1.0], PENDUE))
N_PLAN = ie.unit(np.cross(B_R2, SOUS))
DEPASSEMENTS = {"A2": 8.0, "A3": 12.0}
# mains (t, décalage depuis R2) : sous le cadre à 0, visibles dès 0,08 s, montée lente puis effort, arrivée ≈ 0,55 s ;
# elles accusent le poids au retour de la lame (enfoncement), puis reviennent
Y0 = -0.8  # mains juste sous le bas du cadre (le cadre coupe à −0,54 de R2 à cette profondeur)
MONTEE = [(0.00, [0.3, Y0, 0.04]), (0.10, [0.28, -0.47, 0.03]), (0.30, [0.14, -0.26, 0.01]), (0.46, [0.03, -0.05, 0.0]),
          (0.56, [0.0, 0.0, 0.0])]


# Cette méthode permet de donner la direction de la lame à `deg` degrés sous R2 dans le plan de la levée (négatif :
# au-delà de R2, pointe plus haute).
def sous_r2(deg):
    return ie.glisser(B_R2, SOUS, deg / PENDUE)


# Cette méthode permet de mesurer l'angle signé de la lame sous R2 dans le plan de la levée (degrés, négatif au-delà).
def angle_sous(d):
    return math.degrees(math.atan2(np.cross(B_R2, d).dot(N_PLAN), B_R2.dot(d)))


# Cette méthode permet de construire les clés d'une variante : mains, intention du poignet (pendue, relevée, cible
# au-delà de R2 qui rend le dépassement franc), enfoncement des mains au retour.
def cles(p):
    t_lev, k_lev, z_lev, cible, t_cible, enf = (p["t_lev"], p["k_lev"], p["z_lev"], p["cible"], p["t_cible"], p["enf"])
    duree = p.get("duree", 1.40)
    t_enf = t_cible + 0.24  # les mains s'enfoncent quand la lame retombe après le dépassement
    # E1c (A4) : entrée en diagonale depuis le coin bas droit au lieu de la montée verticale
    entree = p.get("entree", MONTEE)
    t_haut = 0.68 if "entree" not in p else (entree[-1][0] + t_enf - 0.12) / 2
    mains = entree + [(t_haut, [0.0, 0.015, 0.0]), (t_enf - 0.12, [0.0, 0.0, 0.0]), (t_enf, [0.0, -enf, 0.0]),
                      (t_enf + 0.12, [0.0, -0.012, 0.0]), (t_enf + 0.2, [0.0, 0.0, 0.0]), (duree, [0.0, 0.0, 0.0])]
    inten = [(0.00, sous_r2(p["pendue"]), 400.0, p["porte"], 0.7), (t_lev, sous_r2(p["pendue"]), 400.0, p["porte"], 0.7),
             (t_lev + 0.14, sous_r2(p["pendue"] * 0.4), k_lev, 1.0, z_lev),
             (t_cible, sous_r2(-cible), k_lev, 1.0, z_lev),
             # au sommet, le poignet relâche : la lame retombe par son poids, puis il la rattrape sur R2
             (t_cible + p["t_lache"], B_R2, p["k_lache"], p["lache"], 0.3),
             (t_cible + p["t_lache"] + p["t_rattrape"], B_R2, 3000.0, 1.0, p["z_fin"]),
             (duree, B_R2, 3000.0, 1.0, p["z_fin"])]
    return {"titre": p["titre"], "mains": mains, "intention": inten,
            "vue": [(0.0, 0.0, 0.0, 0.0), (duree, 0.0, 0.0, 0.0)], "d0": sous_r2(p["pendue"] + 8.0), "duree": duree}


# réglages retenus par la grille (voir --grille)
REGLAGES = {
    "A2": {"titre": "A2 : soulevée, dépassement 8°", "pendue": 58.0, "porte": 0.7, "t_lev": 0.34, "k_lev": 2100.0,
           "z_lev": 0.55, "cible": 4.0, "t_cible": 0.70, "enf": 0.065, "z_fin": 1.1, "t_lache": 0.26, "k_lache": 900.0,
           "lache": 0.3, "t_rattrape": 0.18},
    "A3": {"titre": "A3 : soulevée, dépassement 12°", "pendue": 58.0, "porte": 0.7, "t_lev": 0.32, "k_lev": 2300.0,
           "z_lev": 0.55, "cible": 9.0, "t_cible": 0.68, "enf": 0.075, "z_fin": 1.1, "t_lache": 0.30, "k_lache": 900.0,
           "lache": 0.15, "t_rattrape": 0.14},
    # E1c : A3 sans temps mort (seconde moitié décalée de ≈ 0,22 s), entrée en diagonale depuis le coin bas droit,
    # départ lent qui accélère ; la lame pendue se balance sous les mains (pendule entraîné), dépassement de 10°
    "A4": {"titre": "A4 : soulevée, entrée en diagonale, dépassement 10°", "pendue": 52.0, "porte": 0.7, "t_lev": 0.12,
           "k_lev": 1700.0, "z_lev": 0.7, "cible": 16.0, "t_cible": 0.48, "enf": 0.07, "z_fin": 0.9, "t_lache": 0.28,
           "k_lache": 1500.0, "lache": 0.3, "t_rattrape": 0.16, "duree": 1.20, "pic_des": 12,
           # départ hors du coin bas droit (le coin est à +2,66 / −0,54 de R2 à cette profondeur) : la base de la lame,
           # large de 2,6 studs, dépasse de ≈ 1,2 stud au-dessus des mains, d'où un départ loin du coin pour que
           # l'image 0 soit vide
           "entree": [(0.00, [3.2, -2.2, 0.05]), (0.10, [2.6, -1.5, 0.04]), (0.20, [1.4, -0.6, 0.02]),
                      (0.32, [0.33, -0.1, 0.01]), (0.46, [0.0, 0.01, 0.0])]},
}
DEPASSEMENTS["A4"] = 10.0


# Cette méthode permet de simuler une variante sans les bras et d'en tirer les mesures de réglage (angle sous R2 aux
# deux tiers de la montée, vitesse max, dépassement, arrivée en R2).
def essai(p):
    c = cles(p)
    T = c["duree"]
    ts = [k[0] for k in c["mains"]]
    f = PchipInterpolator(ts, np.array([H_R2 + np.asarray(k[1], float) for k in c["mains"]]), axis=0)
    acc = f.derivative(2)
    sim = ie.simuler(lambda t: acc(min(t, T)), ie.lire_intention(c["intention"]), lambda t: (0, 0, 0), T, c["d0"])
    a = [angle_sous(d) for d, _ in sim]
    w = [math.degrees(math.acos(np.clip(sim[i][0].dot(sim[i - 1][0]), -1, 1))) * FPS for i in range(1, len(sim))]
    i23 = int(round(deux_tiers() * FPS))
    H = [f(i / FPS) for i in range(len(sim))]
    ok = [abs(x) <= 1.0 and np.linalg.norm(h - H_R2) <= 0.05 for x, h in zip(a, H)]
    arr = next((i for i in range(len(a)) if all(ok[i:])), None)
    d0 = p.get("pic_des", 15)
    pk = int(np.argmin(a[d0:])) + d0
    return {"a23": a[i23], "wmax": max(w[:40]), "depasse": -a[pk], "t_pic": pk / FPS,
            "arrivee": None if arr is None else arr / FPS, "a": a,
            "a_entree_min": min(a[:int(round(0.25 * FPS)) + 1])}


# Cette méthode permet de donner l'instant où les mains ont fait les deux tiers de leur course verticale (montée).
def deux_tiers():
    ts = [k[0] for k in MONTEE]
    y = PchipInterpolator(ts, [k[1][1] for k in MONTEE])
    cible = Y0 * (1 - 2 / 3)
    tt = np.linspace(0, ts[-1], 2000)
    return float(tt[np.argmax(y(tt) >= cible)])


# Cette méthode permet de chercher les réglages du poignet d'une variante (dépassement visé, arrivée 1,05-1,15 s,
# ≤ 250 °/s, lame ≥ 40° sous R2 aux deux tiers de la montée).
def grille(var):
    vis = DEPASSEMENTS[var]
    res = []
    base = dict(REGLAGES[var])
    for pend, porte, t_lev, k, z, cible, t_c, zf in itertools.product(
            [50.0, 58.0], [0.7, 0.82], [0.34, 0.40], [1500.0, 2200.0], [0.4, 0.55], [vis * 0.5, vis], [0.62, 0.70],
            [0.8, 1.0]):
        p = {**base, "pendue": pend, "porte": porte, "t_lev": t_lev, "k_lev": k, "z_lev": z, "cible": cible,
             "t_cible": t_c, "z_fin": zf}
        m = essai(p)
        arr = m["arrivee"]
        cout = (abs(m["depasse"] - vis) * 2 + max(m["wmax"] - 250, 0) * 0.2 + max(42 - m["a23"], 0) * 2
                + (10 if arr is None else max(1.05 - arr, arr - 1.15, 0) * 60) + abs(m["t_pic"] - 0.85) * 10)
        res.append((round(cout, 2), pend, porte, t_lev, k, z, round(cible, 1), t_c, zf, round(m["a23"], 1),
                    round(m["wmax"]), round(m["depasse"], 1), round(m["t_pic"], 2), arr))
    res.sort()
    for r in res[:8]:
        print(r)


if __name__ == "__main__":
    if sys.argv[1] == "--grille":
        grille(sys.argv[2])
        sys.exit(0)
    out = sys.argv[1]
    variantes = sys.argv[2:] or ["A2", "A3"]  # E1c : uv run specs_ie1b.py <sortie> A4
    os.makedirs(out, exist_ok=True)
    idle_a, _ = ie.idle("A")
    poses, rapport = [], {}
    for var in variantes:
        ie.EQUIPS[var] = lambda v=var: cles(REGLAGES[v])
        frames, interne = ie.equip(var)
        mes = ie.mesurer(frames)
        r = ie.resume_equip(frames, mes, interne)
        m = essai(REGLAGES[var])
        i23 = int(round(deux_tiers() * FPS))
        r.update({"deux_tiers_montee_s": round(i23 / FPS, 3), "lame_sous_R2_deux_tiers_deg": round(m["a23"], 1),
                  "depassement_deg": round(m["depasse"], 1), "depassement_t_s": round(m["t_pic"], 3),
                  "enfoncement_mains_studs": REGLAGES[var]["enf"],
                  "face_vers_joueur_min_cos_visible": round(min(
                      float(f["R"][:, 2].dot(ie.unit(-pl.apply(f["M"], ie.s1.OEIL)))) for f, mm in zip(frames, mes)
                      if mm["visible"]), 3)})
        for k, mm in enumerate(mes):
            mm["angle_sous_R2_deg"] = round(m["a"][k], 2)
        # E1c : déplacement à l'écran entre deux images (pointe, centre des mains), de la première image visible au
        # dépassement ; l'image ne doit jamais sembler figée
        mains_px = [ie.px(f["H"]) for f in frames]
        i0, ipk = next(k for k, mm in enumerate(mes) if mm["visible"]), int(round(m["t_pic"] * FPS))
        dp = [float(np.linalg.norm(np.subtract(mes[k]["pointe_px"], mes[k - 1]["pointe_px"]))) for k in range(i0 + 1, ipk)]
        dm = [float(np.linalg.norm(mains_px[k] - mains_px[k - 1])) for k in range(i0 + 1, ipk)]
        r.update({"lame_sous_R2_entree_min_deg": round(m["a_entree_min"], 1),
                  "deplacement_min_px": {"pointe": round(min(dp), 2), "mains": round(min(dm), 2),
                                         "plus_grand_des_deux": round(min(max(a, b) for a, b in zip(dp, dm)), 2),
                                         "images": [i0 + 1, ipk - 1]},
                  "images_pointe_moins_3px": [i0 + 1 + k for k, x in enumerate(dp) if x < 3],
                  "images_mains_moins_3px": [i0 + 1 + k for k, x in enumerate(dm) if x < 3]})
        rapport["Equip" + var] = {"resume": r, "par_image": mes}
        poses += motion.to_json("Equip" + var, frames)
        poses += motion.to_json("Raccord" + var, ie.raccord_idle(idle_a, frames[-1]["t"]))
        print(var, json.dumps({k: v for k, v in r.items() if k != "defauts"}, default=float))
    json.dump(poses, open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(rapport, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1,
              default=float)
