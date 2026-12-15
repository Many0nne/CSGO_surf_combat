# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "matplotlib"]
# ///
"""Mesures des voies A6 (#694) : rotation de vue, part d'écran des bras et de l'arme (aperçu Blender, mesures.json),
angle du coude, vitesse et décélération des mains, image des dégâts (la lame passe devant le joueur), fil en tête et
angle avec le plan de la lame pendant la frappe, balayage de la pointe à l'écran ; plus les courbes de la simulation.

Usage (dossier anim) : uv run mesures_a6.py <mesures.json Blender> <sortie.json> <courbes.png>
"""

import json
import math
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import specs_a6 as sp  # noqa: E402


# Cette méthode permet de trouver l'image des dégâts lorsque la lame passe devant le joueur : centre de la lame le plus
# proche du réticule entre le lancer et 0,8 s.
def image_degats(frames):
    best, idx = 9.0, 0
    for i, f in enumerate(frames):
        if not (sp.PARAM["t_lance"] <= f["t"] <= 0.8):
            continue
        u, v, ok = pl.project(pl.apply(f["M"], [0, -2.9, 0]))
        d = math.hypot(u - 0.5, (v - 0.5) * 9 / 16) if ok else 9.0
        if d < best:
            best, idx = d, i
    return idx


# Cette méthode permet de mesurer une voie (images construites, mesures Blender) lorsqu'on écrit le compte rendu.
def mesurer(name, blender):
    frames = motion.build_frames_track(sp.PISTES[name])
    etats = sp.SIMS[name][1]
    H = np.array([f["H"] for f in frames])
    v = np.r_[0, np.linalg.norm(np.diff(H, axis=0), axis=1) * sp.FPS]
    acc = np.diff(v) * sp.FPS
    i_l = int(round(sp.PARAM["t_lance"] * sp.FPS))
    tranche = motion.tranche_report(frames)
    strike = [r for r in tranche if abs(etats[r["image"]]["w_lame"]) > 6]
    tips = [pl.project(pl.apply(f["M"], pl.REP["Pointe"])) for f in frames]
    sweep = sum(math.hypot(b[0] - a[0], (b[1] - a[1]) * 9 / 16) for a, b in zip(tips, tips[1:]) if a[2] and b[2])
    m = [blender[f"{name}_{i:04d}"] for i in range(len(frames))]
    return {
        "image_degats": image_degats(frames),
        "t_degats": round(image_degats(frames) / sp.FPS, 3),
        "vue_lacet_max_deg": round(max(abs(f["vue"][0]) for f in sp.SIMS[name][0]), 1),
        "bras_part_ecran_max": round(max(x["bras"] for x in m), 3),
        "bras_part_ecran_moy_frappe": round(float(np.mean([x["bras"] for x in m[i_l:i_l + 12]])), 3),
        "arme_part_ecran_max": round(max(x["arme"] for x in m), 3),
        "arme_part_ecran_moy_frappe": round(float(np.mean([x["arme"] for x in m[i_l:i_l + 12]])), 3),
        "coude_min_deg": round(min(pl.elbow_angle(a) for f in frames for a in f["arms"].values()), 0),
        "avant_bras_largeur_max": round(max(pl.apparent_width(a) or 0 for f in frames for a in f["arms"].values()), 3),
        "mains_pic_armé_studs_s": round(float(v[:i_l + 1].max()), 1),
        "mains_pic_frappe_studs_s": round(float(v[i_l:].max()), 1),
        "mains_decel_max_studs_s2": round(float(-acc[i_l:].min()), 1),
        "frappe_images": [r["image"] for r in strike],
        "frappe_angle_plan_max_deg": max((r["angle_plan"] for r in strike), default=None),
        "frappe_fil_en_tete": all(r["fil_en_tete"] for r in strike),
        "balayage_pointe_ecran": round(sweep, 2),
    }


# Cette méthode permet de tracer les vitesses angulaires (buste, bras, lame) et la vitesse des mains de la voie B.
def courbes(out):
    et = sp.SIMS["VueFixeMainsBasses"][1]
    t = [e["t"] for e in et]
    fig, ax = plt.subplots(2, 1, figsize=(10, 7), sharex=True)
    for k, lab in (("w_buste", "buste"), ("w_bras", "bras"), ("w_lame", "lame")):
        ax[0].plot(t, [e[k] for e in et], label=lab)
    for a in ax:
        a.axvline(0.6, color="k", ls=":")
        a.axvline(sp.PARAM["t_lance"], color="g", ls=":")
    ax[0].set_ylabel("vitesse angulaire (rad/s)")
    ax[0].legend(title="pointillé vert : lancer, noir : verrou 0,6 s")
    for name in sp.VOIES:
        H = np.array([f["H"] for f in sp.SIMS[name][0]])
        ax[1].plot(t, np.r_[0, np.linalg.norm(np.diff(H, axis=0), axis=1) * sp.FPS], label=name)
    ax[1].set_ylabel("vitesse des mains (studs/s)")
    ax[1].set_xlabel("temps (s)")
    ax[1].legend()
    fig.tight_layout()
    fig.savefig(out, dpi=110)


if __name__ == "__main__":
    blender = json.load(open(sys.argv[1], encoding="utf-8"))
    res = {name: mesurer(name, blender) for name in sp.VOIES}
    json.dump(res, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    courbes(sys.argv[3])
    print(json.dumps(res, ensure_ascii=False, indent=1))
