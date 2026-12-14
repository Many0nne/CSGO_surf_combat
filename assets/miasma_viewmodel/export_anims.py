# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Export des pistes validées de MIASMA (#694) vers le rig du viewmodel : poses image par image (espace caméra) → JSON
lus par `build.luau`, qui écrit le viewmodel et les KeyframeSequence.

Sources (poses.json de `motion.to_json`, à 30 i/s, celles des rendus validés) :
- `Shoot` et `Shoot2` : attaque 1 A10 avec la secousse B (`specs_s1.py`, piste `SecousseB`) ;
- `Stab` : coup lourd H3 (`specs_h3.py`, piste `LourdH3`) ;
- `Inspect` : B3 (`specs_i3.py`) ;
- `Equip` : sortie provisoire (décision du relecteur, 14/12) : la tenue R2 monte depuis le bas du cadre en 0,6 s, sans
  autre mouvement ; elle sera remplacée.

La pose de repos du rig (Transform identité) est la tenue R2, première image de l'attaque 1 : sans piste, le viewmodel
y reste. La vue (rotation de la caméra avec le coup, secousses) ne va pas dans une KeyframeSequence : elle est écrite
par image dans `vue_<Nom>.json` pour le code caméra, en angles de `CFrame.fromEulerAnglesYXZ(rx, ry, rz)` composés à
droite de la caméra du joueur. C'est la matrice du rendu validé (`studio_poses.luau` : `camCF * vue`), donc l'ordre
des angles du rendu, pas celui des tables `VUE` des specs (piège de la reprise).

Usage (racine du worktree) :
  uv run assets/miasma_viewmodel/export_anims.py <poses_s1.json> <poses_h3.json> <poses_i3.json> <sortie>
Produire les poses : `uv run motion.py specs_s1.py <d> SecousseB`, `uv run motion.py specs_h3.py <d> LourdH3`
(≈ 15 min), `uv run specs_i3.py <d>`, depuis `assets/concepts/couteau-miasma/anim/`.
"""

import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation

FPS = 30
HERE = os.path.dirname(os.path.abspath(__file__))
MIASMA = json.load(open(os.path.join(HERE, "..", "concepts", "couteau-miasma", "roblox", "export", "miasma.json"),
                        encoding="utf-8"))

# instants (s) des repères des pistes validées
DEGATS_ATTAQUE = 19 / FPS  # specs_s1.IMAGE_DEGATS (0,633 s)
DEGATS_LOURD = 27 / FPS  # specs_h3 : image des dégâts 27 (0,90 s)
MURMURES = [2.0, 2.8, 3.5]  # specs_i3.MURMURES (pivots de la lame)
SURSAUT = 4.2  # specs_i3.TS
# son de l'Inspect (reprise, « Inspect (validé le 14/12) ») : la 1re occurrence part à l'appui, les deux autres 0,22 s
# avant leur repère ; extinctions exponentielles qui commencent à 2,4 / 3,6 / 4,2 s
AVANCE_SON = 0.22
EXTINCTIONS = [2.4, 3.6, SURSAUT]

EQUIP_DUREE = 0.6
EQUIP_MARGE = 0.15  # studs sous le bas du cadre à la première image


# Cette méthode permet de convertir une matrice 4x4 (rotation éventuellement mise à l'échelle) en 12 composantes de
# CFrame (position, puis rotation par lignes) et en échelle, lorsqu'on écrit une pose pour Lune.
def cframe(M):
    M = np.asarray(M, float)
    s = float(np.linalg.norm(M[:3, 0]))
    R = M[:3, :3] / s
    return [float(v) for v in M[:3, 3]] + [float(v) for v in R.reshape(-1)], s


# Cette méthode permet de convertir une rotation 3x3 en angles (rx, ry, rz) de CFrame.fromEulerAnglesYXZ (radians) :
# Ry(ry)·Rx(rx)·Rz(rz), l'ordre intrinsèque « YXZ » de scipy.
def yxz(R):
    ry, rx, rz = Rotation.from_matrix(np.asarray(R, float)[:3, :3]).as_euler("YXZ")
    return [float(rx), float(ry), float(rz)]


# Cette méthode permet de convertir une image de poses.json en image de piste (repère de l'arme, pupille, bras).
def image(p, t):
    W, s = cframe(p["M"])
    arms = {side: {"upper": cframe(a["upper"])[0], "lower": cframe(a["lower"])[0], "upper_len": a["upper_len"],
                   "lower_len": a["lower_len"]} for side, a in p["arms"].items()}
    return {"t": round(t, 6), "W": W, "scale": s, "P": [float(v) for v in np.asarray(p["pupil"], float).reshape(-1)],
            "arms": arms}


# Cette méthode permet de lire une piste de poses.json (une image tous les 1/30 s) en images de piste et en vue.
def lire(chemin):
    poses = json.load(open(chemin, encoding="utf-8"))
    frames = [image(p, i / FPS) for i, p in enumerate(poses)]
    vues = [np.eye(4) if p.get("vue") is None else np.asarray(p["vue"], float) for p in poses]
    return poses, frames, vues


# Cette méthode permet de déplacer toute une image (arme et bras) dans l'espace caméra lorsqu'on construit l'Equip.
def decaler(fr, d, t):
    out = json.loads(json.dumps(fr))
    out["t"] = round(t, 6)
    out["W"][1] += d
    for a in out["arms"].values():
        a["upper"][1] += d
        a["lower"][1] += d
    return out


# Cette méthode permet de calculer de combien descendre la tenue R2 pour qu'arme et avant-bras soient sous le bas du
# cadre (FOV 90° vertical, 16:9) : boîtes des pièces de l'arme et des avant-bras, points le long des arêtes.
def descente_hors_cadre(pose):
    M = np.asarray(pose["M"], float)
    pts = []
    for pc in MIASMA["pieces"].values():
        c, h = np.asarray(pc["centre_boite_roblox"], float), np.asarray(pc["taille_studs_roblox"], float) / 2
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    pts.append(M[:3, :3] @ (c + h * [sx, sy, sz]) + M[:3, 3])
    for a in pose["arms"].values():
        L = np.asarray(a["lower"], float)
        for k in np.linspace(-0.5, 0.5, 21):
            for sx in (-1, 1):
                for sz in (-1, 1):
                    pts.append(L[:3, :3] @ np.array([0.425 * sx, a["lower_len"] * k, 0.425 * sz]) + L[:3, 3])
    need = 0.0
    for p in pts:
        depth = -p[2]
        if depth <= 0.1 or abs(p[0]) > depth * 16 / 9 * 1.05:
            continue  # derrière la caméra, ou hors du cadre sur le côté
        need = max(need, p[1] + depth)  # il faut y + d < -profondeur
    return need + EQUIP_MARGE


# Cette méthode permet de construire la sortie provisoire : la tenue R2 monte depuis le bas du cadre en 0,6 s
# (décélération jusqu'à l'arrêt, départ franc), sans rotation ni rotation de vue ; renvoie aussi ces images au format
# poses.json, pour le rendu de contrôle.
def equip(repos_pose, repos):
    D = descente_hors_cadre(repos_pose)
    n = int(round(EQUIP_DUREE * FPS))
    frames = []
    poses = []
    for i in range(n + 1):
        u = i / n
        d = -D * (1 - u) ** 3
        frames.append(decaler(repos, d, i / FPS))
        # même image au format poses.json (rendu de contrôle par studio_poses.luau)
        p = json.loads(json.dumps(repos_pose))
        p["name"], p["meta"], p["vue"] = f"Equip_{i:04d}", {"track": "Equip", "t": i / FPS}, None
        for M in [p["M"]] + [a[k] for a in p["arms"].values() for k in ("upper", "lower")]:
            M[1][3] += d
        poses.append(p)
    return frames, D, poses


# Cette méthode permet de mesurer l'écart entre deux images (position de la pointe et des poignets en studs, angle de
# l'arme en degrés) lorsqu'on vérifie qu'une piste part de R2 et y revient.
def ecart(a, b):
    def pts(fr):
        W = np.asarray(fr["W"], float)
        R, o = W[3:].reshape(3, 3), W[:3]
        pointe = R @ (fr["scale"] * np.asarray(MIASMA["reperes"]["Pointe"]["roblox"], float)) + o
        return pointe, R

    pa, Ra = pts(a)
    pb, Rb = pts(b)
    ang = math.degrees(Rotation.from_matrix(Ra.T @ Rb).magnitude())
    return round(float(np.linalg.norm(pa - pb)), 4), round(ang, 3)


# Cette méthode permet d'écrire le module Luau des tables de vue (src/shared/WeaponViewTables.luau) lorsque les pistes
# sont exportées : angles (rx, ry, rz) à plat, trois images par ligne, arrondis au millionième de radian.
def ecrire_luau(vues, chemin):
    lignes = [
        "-- Généré par assets/miasma_viewmodel/export_anims.py (#694) : ne pas modifier à la main.",
        "-- Rotation de vue des pistes d'arme, image par image : angles (rx, ry, rz) de CFrame.fromEulerAnglesYXZ, à composer",
        "-- à droite de la caméra du joueur (ViewKick), secousse comprise. Une table = rx, ry, rz de chaque image, à la suite.",
        "-- Une piste peut reprendre la table d'une autre (même nom de piste dans `alias`).",
        "-- stylua: ignore",
        "return {",
        "\tMiasma = {",
        f"\t\tfps = {FPS},",
        '\t\talias = { Shoot2 = "Shoot" },',
        "\t\ttracks = {",
    ]
    for nom, angles in vues.items():
        lignes.append(f"\t\t\t{nom} = {{")
        flat = [f"{v:.6f}".rstrip("0").rstrip(".") for a in angles for v in a]
        flat = ["0" if x == "-0" else x for x in flat]
        for k in range(0, len(flat), 9):
            lignes.append("\t\t\t\t" + ", ".join(flat[k:k + 9]) + ",")
        lignes.append("\t\t\t},")
    lignes += ["\t\t},", "\t},", "}", ""]
    open(chemin, "w", encoding="utf-8", newline="\n").write("\n".join(lignes))


if __name__ == "__main__":
    src_s1, src_h3, src_i3, out = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    pistes = {}
    poses_s1, fr_s1, vue_s1 = lire(src_s1)
    poses_h3, fr_h3, vue_h3 = lire(src_h3)
    poses_i3, fr_i3, vue_i3 = lire(src_i3)
    repos_pose, repos = poses_s1[0], fr_s1[0]
    fr_eq, descente, poses_eq = equip(repos_pose, repos)
    json.dump(poses_eq, open(os.path.join(out, "poses_Equip.json"), "w", encoding="utf-8"))
    stab = {"name": "Stab Sound", "t": DEGATS_ATTAQUE}
    pistes["Equip"] = (fr_eq, [np.eye(4)] * len(fr_eq), [])
    pistes["Shoot"] = (fr_s1, vue_s1, [stab])
    pistes["Shoot2"] = (fr_s1, vue_s1, [stab])
    pistes["Stab"] = (fr_h3, vue_h3, [{"name": "Stab Sound", "t": DEGATS_LOURD}])
    murm = [{"name": "Murmure1", "t": 0.0}] + [
        {"name": f"Murmure{k + 2}", "t": round(MURMURES[k + 1] - AVANCE_SON, 4)} for k in range(2)]
    fins = [{"name": f"Murmure{k + 1}Fin", "t": t} for k, t in enumerate(EXTINCTIONS[:2])]
    pistes["Inspect"] = (fr_i3, vue_i3, murm + fins + [{"name": "Sursaut", "t": SURSAUT}])

    tables = {nom: [yxz(V) for V in pistes[nom][1]] for nom in ("Shoot", "Stab", "Inspect")}
    ecrire_luau(tables, os.path.join(HERE, "..", "..", "src", "shared", "WeaponViewTables.luau"))
    controle = {"descente_equip_studs": round(descente, 3)}
    echelles = sorted({round(f["scale"], 6) for p in pistes.values() for f in p[0]})
    assert len(echelles) == 1, f"échelle de l'arme non constante : {echelles}"
    for nom, (frames, vues, marqueurs) in pistes.items():
        duree = frames[-1]["t"]
        json.dump({"name": nom, "loop": False, "duree": duree, "frames": frames, "markers": marqueurs},
                  open(os.path.join(out, f"anim_{nom}.json"), "w", encoding="utf-8"))
        if nom != "Equip":
            json.dump({"piste": nom, "fps": FPS, "duree": duree,
                       "note": "rotation de vue par image, composée à droite de la caméra du joueur : "
                               "camera.CFrame * CFrame.fromEulerAnglesYXZ(rx, ry, rz) ; secousse comprise",
                       "rxryrz": [yxz(V) for V in vues]},
                      open(os.path.join(out, f"vue_{nom}.json"), "w", encoding="utf-8"), indent=0)
        controle[nom] = {"images": len(frames), "duree_s": round(duree, 3),
                         "depart_vs_repos": ecart(frames[0], repos), "fin_vs_repos": ecart(frames[-1], repos),
                         "vue_max_deg": round(max(math.degrees(Rotation.from_matrix(V[:3, :3]).magnitude())
                                                  for V in vues), 2),
                         "vue_fin_deg": round(math.degrees(Rotation.from_matrix(vues[-1][:3, :3]).magnitude()), 3),
                         "marqueurs": marqueurs}
    json.dump({"scale": echelles[0], "repos": repos, "fps": FPS}, open(os.path.join(out, "rig_miasma.json"), "w",
                                                                       encoding="utf-8"))
    json.dump(controle, open(os.path.join(out, "controle.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(controle, ensure_ascii=False))
