# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Contrôles de l'étape H2 (#694) : ceux de H1 (`controle_h1`), plus ceux de la relecture de H1 :

- bras : part de l'écran couverte par les bras à chaque image (bras et avant-bras vus comme des cylindres de 0,47 stud
  de rayon, rayons tirés sur une grille 64 × 36 de l'écran), max pendant la suspension ; part couverte dans le centre
  (0,25 à 0,75 en largeur et en hauteur) ; plus petite distance entre les bras et l'œil ; coudes dans le cadre ;
- lame pendant l'armé : première et dernière image où elle est dans le cadre, son orientation à l'écran sur ces images
  (angle de la pointe depuis la verticale, signé, et « à plat ») ; roulis hors champ appliqué sur les images où la lame
  se voit (doit être nul).

Usage (dossier anim) : uv run controle_h2.py <sortie.json>
"""

import json
import math
import os
import sys

os.environ.setdefault("S2_SPEC", "specs_h2")  # H3 : controle_h3 le règle sur specs_h3
import numpy as np  # noqa: E402

import controle_h1 as c1  # noqa: E402
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402

sp = c1.sp
FPS = sp.FPS
RAYON = 0.47  # demi-largeur des bras (0,85 stud, section carrée arrondie)
GX, GY = np.meshgrid(np.linspace(-1, 1, 64), np.linspace(-1, 1, 36))
RAYONS = np.stack([GX.ravel() * 16 / 9, -GY.ravel(), -np.ones(GX.size)], 1)
RAYONS /= np.linalg.norm(RAYONS, axis=1)[:, None]
CENTRE = (np.abs(GX.ravel()) <= 0.5) & (np.abs(GY.ravel()) <= 0.5)


# Cette méthode permet de marquer les rayons de l'écran qui touchent un segment de bras (cylindre) lorsqu'on mesure la
# couverture des bras.
def couvre(a, b):
    hit = np.zeros(len(RAYONS), bool)
    for t in np.linspace(0, 1, 30):
        p = a + (b - a) * t
        proj = RAYONS @ p
        d = np.linalg.norm(p[None, :] - RAYONS * proj[:, None], axis=1)
        hit |= (d < RAYON) & (proj > 0.1)
    return hit


# Cette méthode permet de mesurer la plus petite distance entre l'œil (origine) et un segment.
def distance_oeil(a, b):
    ab = b - a
    t = np.clip(-a.dot(ab) / ab.dot(ab), 0, 1)
    return float(np.linalg.norm(a + ab * t))


# Cette méthode permet de mesurer les bras d'une image : couverture de l'écran, du centre, distance à l'œil, coudes
# dans le cadre.
def bras(f):
    hit = np.zeros(len(RAYONS), bool)
    dmin, coudes = 9.0, []
    for s_, a in f["arms"].items():
        hit |= couvre(a["shoulder"], a["elbow"]) | couvre(a["elbow"], a["wrist"])
        dmin = min(dmin, distance_oeil(a["shoulder"], a["elbow"]), distance_oeil(a["elbow"], a["wrist"]))
        uu, vv, ok = pl.project(a["elbow"])
        if ok:
            coudes.append(f"{s_} ({uu:.2f}, {vv:.2f})")
    return round(float(hit.mean()), 3), round(float((hit & CENTRE).sum() / CENTRE.sum()), 3), round(dmin, 2), coudes


# Cette méthode permet de mesurer l'orientation de la lame à l'écran (angle signé de la pointe depuis la verticale, vers
# la droite positif) et « à plat » lorsqu'elle est dans le cadre ; None sinon.
def orientation_ecran(f):
    pts = [pl.project(pl.apply(f["M"], p)) for p in c1.c2.LAME]
    if not any(ok for _, _, ok in pts):
        return None
    (x0, y0, _), (x1, y1, _) = pts[0], pts[-1]
    ang = math.degrees(math.atan2((x1 - x0) * 16 / 9, -(y1 - y0)))
    vis = c1.c2.visibilite(f)
    return {"part_dans_cadre": vis[0], "angle_pointe_depuis_verticale_deg": round(ang, 1), "a_plat": vis[2]}


# Cette méthode permet de contrôler une voie (H2 par défaut ; H3 la réutilise) : mesures de H1 et de la relecture.
def controler(nom="H2"):
    out = c1.controler(nom)
    info = sp.INFOS[nom]
    tp = info["temps"]
    frames = motion.build_frames_track(sp.PISTES["Lourd" + nom])
    i_som, i_sus = (int(round(tp[k][1] * FPS)) for k in ("arme", "suspension"))
    mesures = {i: bras(frames[i]) for i in range(len(frames))}
    dans = [i for i in range(i_sus + 1) if orientation_ecran(frames[i])]
    # arme entière (de la pointe au bout du pommeau, marge de 0,2 stud vers le bas) hors du cadre pendant la suspension
    arme = [np.array([0.0, y, 0.0]) for y in np.linspace(-5.76, 1.9, 40)]
    arme_visible = [i for i in range(i_som, i_sus + 1)
                    if any(pl.project(pl.apply(frames[i]["M"], p) - np.array([0.0, 0.2, 0.0]))[2] for p in arme)]
    # roulis appliqué hors champ : part du roulis à chaque image où la lame se voit pendant l'armé
    roulis_visible = {i: round(sp.part_roulis(i / FPS, tp) * tp["roulis_hors_champ_deg"], 2) for i in dans}
    out["7_bras"] = {
        "couverture_max_suspension": max(mesures[i][0] for i in range(i_som, i_sus + 1)),
        "centre_couvert_max_suspension": max(mesures[i][1] for i in range(i_som, i_sus + 1)),
        "distance_oeil_min_suspension_studs": min(mesures[i][2] for i in range(i_som, i_sus + 1)),
        "coudes_dans_le_cadre_suspension": sorted({c for i in range(i_som, i_sus + 1) for c in mesures[i][3]}),
        "arme_dans_le_cadre_suspension": arme_visible,
        "couverture_par_image": {i: m[0] for i, m in mesures.items()},
        "centre_par_image": {i: m[1] for i, m in mesures.items()},
        "distance_oeil_par_image": {i: m[2] for i, m in mesures.items()},
    }
    out["8_lame_arme"] = {
        "premiere_image_dans_le_cadre": dans[0] if dans else None,
        "derniere_image_dans_le_cadre_avant_chute": max((i for i in dans if i <= i_som), default=None),
        "images_dans_le_cadre": dans,
        "orientation_ecran": {i: orientation_ecran(frames[i]) for i in dans},
        "roulis_applique_sur_images_visibles_deg": roulis_visible,
        "roulis_hors_champ_total_deg": tp["roulis_hors_champ_deg"],
    }
    return out


if __name__ == "__main__":
    res = {"H2": controler()}
    json.dump(res, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=float)
    r = res["H2"]
    for k in ("1_tranchant", "2_poids", "3_plan_vertical", "4_vue", "5_degats", "6_temps", "armé", "7_bras", "8_lame_arme"):
        print(" ", k, {a: b for a, b in r[k].items() if not isinstance(b, dict)})
    print("    couverture", {i: v for i, v in r["7_bras"]["couverture_par_image"].items() if i <= 30})
    print("    centre", {i: v for i, v in r["7_bras"]["centre_par_image"].items() if i <= 30})
    print("    distance œil", {i: v for i, v in r["7_bras"]["distance_oeil_par_image"].items() if i <= 30})
    print("    orientation lame", r["8_lame_arme"]["orientation_ecran"], r["8_lame_arme"]["roulis_applique_sur_images_visibles_deg"])
    print("    °/s", r["2_poids"]["vitesse_deg_s"])
    print("    mains u", r["3_plan_vertical"]["mains_u_par_image"])
