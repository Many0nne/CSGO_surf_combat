# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Analyse des relevés de `sonde_jeu.luau` (#694, Idle et Equip E2) : la pose jouée en jeu contre les pistes exportées,
et les raccords entre une action et l'Idle.

- Écart à l'export : pour chaque relevé où une seule piste se voit (poids ≥ 0,999, l'Idle dessous ne compte pas quand
  une action est à poids plein, sa priorité étant plus basse), pose attendue = image de `anim_<Piste>.json` interpolée
  au temps de la piste ; écarts du manche, de la pointe (stud), de l'arme et de la pupille (°), des avant-bras.
- Raccords : pointe de la lame à l'écran, déplacement d'un relevé au suivant (px, et px/s), de 0,5 s avant la fin de
  chaque action à 0,6 s après (fondu de fin naturel de Roblox vers l'Idle), comparé au plus grand pas de l'Idle seule.

Usage : uv run sonde_analyse.py <releves.txt> <repos_rig.json> <export> <sortie.json>
"""

import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

BANDE_CENTRE = np.array([-0.0016, 0.7155, 0.0065])
PIVOT_OEIL = np.array([-0.066, -1.365, 0.02])
POINTE = np.array([0.2106, -5.7588, 0.0])
FPS = 30


# Cette méthode permet de convertir 12 composantes (position, rotation par lignes) en matrice 4x4.
def m4(c):
    M = np.eye(4)
    M[:3, 3] = c[:3]
    M[:3, :3] = np.asarray(c[3:12], float).reshape(3, 3)
    return M


# Cette méthode permet de construire une translation pure.
def tr(v):
    M = np.eye(4)
    M[:3, 3] = v
    return M


# Cette méthode permet de mesurer l'angle (°) entre deux orientations.
def ang(A, B):
    return math.degrees(Rotation.from_matrix(A[:3, :3].T @ B[:3, :3]).magnitude())


# Cette méthode permet d'interpoler une suite de matrices rigides au temps t (position linéaire, rotation sphérique)
# lorsqu'on lit une piste exportée entre deux images.
def interp(ms, t):
    x = min(max(t * FPS, 0.0), len(ms) - 1.0)
    i = min(int(math.floor(x)), len(ms) - 2)
    a = x - i
    A, B = ms[i], ms[i + 1]
    R = Slerp([0, 1], Rotation.from_matrix([A[:3, :3], B[:3, :3]]))([a]).as_matrix()[0]
    M = np.eye(4)
    M[:3, :3] = R
    M[:3, 3] = A[:3, 3] * (1 - a) + B[:3, 3] * a
    return M


# Cette méthode permet de lire une ligne de relevé.
def lire_ligne(l):
    f = l.split(";")
    pistes = []
    if f[1]:
        for p in f[1].split(","):
            n, t, w = p.rsplit(":", 2)
            pistes.append((n, float(t), float(w)))
    nums = [[float(v) for v in f[k].split(",")] for k in range(2, 6)]
    return {"clock": float(f[0]), "pistes": pistes, "handle": m4(nums[0]), "iris": m4(nums[1]),
            "Right": m4(nums[2]), "Left": m4(nums[3]), "px": np.array([float(v) for v in f[6].split(",")]),
            "vue": [float(v) for v in f[7].split(",")]}


if __name__ == "__main__":
    src, repos_path, export, sortie = sys.argv[1:5]
    rel = [lire_ligne(l) for l in open(src, encoding="utf-8").read().splitlines() if l and not l.startswith("total=")]
    repos = json.load(open(repos_path, encoding="utf-8"))
    rig = json.load(open(os.path.join(export, "rig_miasma.json"), encoding="utf-8"))
    S = rig["scale"]
    W_rest = m4(rig["repos"]["W"])
    P_rest = np.eye(4)
    P_rest[:3, :3] = np.asarray(rig["repos"]["P"], float).reshape(3, 3)
    piv = tr(PIVOT_OEIL * S)
    # iris dans le repère de l'arme, sans la rotation de pupille du repos
    l_iris = np.linalg.inv(piv @ P_rest @ np.linalg.inv(piv)) @ np.linalg.inv(W_rest) @ m4(repos["OeilIris"])
    off = tr(BANDE_CENTRE * S)
    controle_handle = np.abs(W_rest @ off - m4(repos["Handle"])).max()

    attendu = {}
    for nom in ("Idle", "Equip", "Shoot", "Stab", "Inspect"):
        a = json.load(open(os.path.join(export, f"anim_{nom}.json"), encoding="utf-8"))
        fr = a["frames"]
        Ws = [m4(f["W"]) for f in fr]
        Ps = []
        for f in fr:
            P = np.eye(4)
            P[:3, :3] = np.asarray(f["P"], float).reshape(3, 3)
            Ps.append(P)
        iris = [W @ piv @ P @ np.linalg.inv(piv) @ l_iris for W, P in zip(Ws, Ps)]
        arms = {s: [m4(f["arms"][s]["lower"]) for f in fr] for s in ("Right", "Left")}
        attendu[nom] = {"W": Ws, "iris": iris, "arms": arms, "duree": a["duree"]}

    ecarts = {}
    for r in rel:
        pleines = [p for p in r["pistes"] if p[2] >= 0.999]
        actions = [p for p in pleines if p[0] != "Idle"]
        autres = [p for p in r["pistes"] if p[0] != "Idle" and p[2] < 0.999]
        if actions and len(actions) == 1 and not autres:
            nom, t, _ = actions[0]
        elif not actions and not autres and pleines:
            nom, t, _ = pleines[0]
        else:
            continue
        nom = "Shoot" if nom == "Shoot2" else nom
        if nom not in attendu:
            continue
        e = attendu[nom]
        W = interp(e["W"], t)
        H = W @ off
        tip_att = (W @ np.append(POINTE * S, 1))[:3]
        tip_jeu = (r["handle"] @ np.linalg.inv(off) @ np.append(POINTE * S, 1))[:3]
        m = {"pointe": float(np.linalg.norm(tip_att - tip_jeu)),
             "manche": float(np.linalg.norm(H[:3, 3] - r["handle"][:3, 3])),
             "arme_deg": ang(H, r["handle"]),
             "pupille_deg": ang(interp(e["iris"], t), r["iris"]),
             "avant_bras": max(float(np.linalg.norm(interp(e["arms"][s], t)[:3, 3] - r[s][:3, 3]))
                               for s in ("Right", "Left")),
             "avant_bras_deg": max(ang(interp(e["arms"][s], t), r[s]) for s in ("Right", "Left"))}
        d = ecarts.setdefault(nom, {"releves": 0, "t_min": t, "t_max": t, **{k: 0.0 for k in m}})
        d["releves"] += 1
        d["t_min"], d["t_max"] = min(d["t_min"], t), max(d["t_max"], t)
        for k, v in m.items():
            d[k] = max(d[k], v)

    # pas de la pointe à l'écran
    pas = [0.0] + [float(np.linalg.norm(rel[i]["px"] - rel[i - 1]["px"])) for i in range(1, len(rel))]
    dts = [0.0] + [rel[i]["clock"] - rel[i - 1]["clock"] for i in range(1, len(rel))]
    seule_idle = [i for i in range(1, len(rel)) if [p[0] for p in rel[i]["pistes"]] == ["Idle"]
                  and [p[0] for p in rel[i - 1]["pistes"]] == ["Idle"]]
    idle_pas = max((pas[i] for i in seule_idle), default=0.0)
    idle_vit = max((pas[i] / dts[i] for i in seule_idle if dts[i] > 0), default=0.0)
    raccords = []
    for i in range(1, len(rel)):
        avant = {p[0]: p for p in rel[i - 1]["pistes"]}
        apres = {p[0]: p for p in rel[i]["pistes"]}
        for nom, p in avant.items():
            # fin de piste : poids plein avant, en baisse ou absente après (fondu de fin naturel)
            if nom != "Idle" and p[2] >= 0.999 and (nom not in apres or apres[nom][2] < 0.999):
                c0 = rel[i]["clock"]
                fen = [k for k in range(1, len(rel)) if c0 - 0.5 <= rel[k]["clock"] <= c0 + 0.6]
                apres_fin = [k for k in fen if rel[k]["clock"] >= c0]
                avant_fin = [k for k in fen if rel[k]["clock"] < c0]
                raccords.append({
                    "piste": nom, "temps_piste_fin": round(p[1], 3), "clock": round(c0, 3),
                    "pas_max_apres_px": round(max(pas[k] for k in apres_fin), 2),
                    "vitesse_max_apres_px_s": round(max(pas[k] / dts[k] for k in apres_fin if dts[k] > 0), 1),
                    "pas_max_avant_px": round(max((pas[k] for k in avant_fin), default=0.0), 2),
                    "dt_moyen_s": round(float(np.mean([dts[k] for k in fen])), 4),
                    "pistes_apres": [f"{q[0]}:{q[2]:.2f}" for q in rel[apres_fin[-1]]["pistes"]],
                })
    resultat = {"releves": len(rel), "duree_s": round(rel[-1]["clock"] - rel[0]["clock"], 2),
                "images_par_s": round((len(rel) - 1) / (rel[-1]["clock"] - rel[0]["clock"]), 1),
                "viewport": rel[-1]["vue"], "controle_manche_repos": float(controle_handle),
                "ecarts_export": {k: {kk: (round(vv, 4) if isinstance(vv, float) else vv) for kk, vv in v.items()}
                                  for k, v in ecarts.items()},
                "idle_seule_pas_max_px": round(idle_pas, 2), "idle_seule_vitesse_max_px_s": round(idle_vit, 1),
                "raccords": raccords}
    json.dump(resultat, open(sortie, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(resultat, ensure_ascii=False, indent=1))
