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
- `Idle` : boucle A de 8 s (`specs_ie1.py`, piste `IdleA`), bouclée et en priorité Idle : l'image 240 (= image 0) est
  rajoutée pour que la boucle dure 8 s ;
- `Equip` : sortie A4 « Soulevée », 1,20 s, arme en R2 à 0,93 s (`specs_ie1b.py <d> A4`, piste `EquipA4`). Elle
  remplace la sortie provisoire d'E1 (R2 montée du bas du cadre en 0,6 s).

La pose de repos du rig (Transform identité) est la tenue R2, première image de l'attaque 1 : sans piste, le viewmodel
y reste. La vue (rotation de la caméra avec le coup, secousses) ne va pas dans une KeyframeSequence : elle est écrite
par image dans `vue_<Nom>.json` pour le code caméra, en angles de `CFrame.fromEulerAnglesYXZ(rx, ry, rz)` composés à
droite de la caméra du joueur. C'est la matrice du rendu validé (`studio_poses.luau` : `camCF * vue`), donc l'ordre
des angles du rendu, pas celui des tables `VUE` des specs (piège de la reprise). L'Idle et l'Equip n'ont pas de vue.

Usage (racine du worktree), seules les pistes données sont réécrites (les autres gardent leur export) :
  uv run assets/miasma_viewmodel/export_anims.py <sortie> [Shoot=<poses_s1.json>] [Stab=<poses_h3.json>]
      [Inspect=<poses_i3.json>] [Idle=<poses_ie1.json>] [Equip=<poses_ie1b.json>]
Produire les poses, depuis `assets/concepts/couteau-miasma/anim/` : `uv run motion.py specs_s1.py <d> SecousseB`,
`uv run motion.py specs_h3.py <d> LourdH3` (≈ 15 min), `uv run specs_i3.py <d>`, `uv run specs_ie1.py <d>` (≈ 20 s),
`uv run specs_ie1b.py <d> A4` (≈ 35 s).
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

# piste des poses.json à garder quand le fichier en contient plusieurs (specs_ie1 : IdleA, IdleB, EquipA… ;
# specs_ie1b : EquipA4, RaccordA4)
PISTE_SOURCE = {"Idle": "IdleA", "Equip": "EquipA4"}
BOUCLES = {"Idle"}  # pistes bouclées, en priorité Idle (les autres : priorité Action)
VUES = ("Shoot", "Stab", "Inspect")  # pistes qui tournent la vue (WeaponViewTables)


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


# Cette méthode permet de lire une piste de poses.json (une image tous les 1/30 s) en images de piste et en vue,
# lorsque le fichier ne contient que cette piste ou qu'on la désigne par son nom (`piste`). Une piste bouclée reçoit sa
# première image à la fin (t = durée), pour que la boucle dure le temps de la source.
def lire(chemin, piste=None, boucle=False):
    poses = json.load(open(chemin, encoding="utf-8"))
    if piste is not None:
        poses = [p for p in poses if p["meta"]["track"] == piste]
        assert poses, f"piste {piste} absente de {chemin}"
    if boucle:
        poses = poses + [poses[0]]
    frames = [image(p, i / FPS) for i, p in enumerate(poses)]
    vues = [np.eye(4) if p.get("vue") is None else np.asarray(p["vue"], float) for p in poses]
    return poses, frames, vues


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
    out = sys.argv[1]
    sources = dict(a.split("=", 1) for a in sys.argv[2:])
    inconnues = set(sources) - {"Shoot", "Stab", "Inspect", "Idle", "Equip"}
    assert not inconnues, f"pistes inconnues : {sorted(inconnues)}"
    os.makedirs(out, exist_ok=True)
    rig_path = os.path.join(out, "rig_miasma.json")
    # pose de repos du rig : première image de l'attaque 1, ou celle de l'export existant
    rig = None
    if "Shoot" not in sources:
        rig = json.load(open(rig_path, encoding="utf-8"))
    pistes = {}
    lues = {nom: lire(chemin, PISTE_SOURCE.get(nom), nom in BOUCLES) for nom, chemin in sources.items()}
    repos = lues["Shoot"][1][0] if "Shoot" in lues else rig["repos"]
    if "Shoot" in lues:
        _, fr_s1, vue_s1 = lues["Shoot"]
        stab = {"name": "Stab Sound", "t": DEGATS_ATTAQUE}
        pistes["Shoot"] = (fr_s1, vue_s1, [stab])
        pistes["Shoot2"] = (fr_s1, vue_s1, [stab])
    if "Stab" in lues:
        pistes["Stab"] = (lues["Stab"][1], lues["Stab"][2], [{"name": "Stab Sound", "t": DEGATS_LOURD}])
    if "Inspect" in lues:
        murm = [{"name": "Murmure1", "t": 0.0}] + [
            {"name": f"Murmure{k + 2}", "t": round(MURMURES[k + 1] - AVANCE_SON, 4)} for k in range(2)]
        fins = [{"name": f"Murmure{k + 1}Fin", "t": t} for k, t in enumerate(EXTINCTIONS[:2])]
        pistes["Inspect"] = (lues["Inspect"][1], lues["Inspect"][2], murm + fins + [{"name": "Sursaut", "t": SURSAUT}])
    for nom in ("Idle", "Equip"):
        if nom in lues:
            poses, frames, vues = lues[nom]
            assert all(np.allclose(V, np.eye(4)) for V in vues), f"{nom} : la vue ne doit pas bouger"
            pistes[nom] = (frames, vues, [])
            # poses du rendu validé, pour la preuve d'identité (preuve/serveur.py) ; sans l'image de bouclage
            json.dump(poses[:-1] if nom in BOUCLES else poses,
                      open(os.path.join(out, f"poses_{nom}.json"), "w", encoding="utf-8"))

    controle_path = os.path.join(out, "controle.json")
    controle = json.load(open(controle_path, encoding="utf-8")) if os.path.isfile(controle_path) else {}
    controle.pop("descente_equip_studs", None)  # sortie provisoire d'E1, remplacée par A4
    echelles = sorted({round(f["scale"], 6) for p in pistes.values() for f in p[0]}
                      | ({round(rig["scale"], 6)} if rig else set()))
    assert len(echelles) == 1, f"échelle de l'arme non constante : {echelles}"
    for nom, (frames, vues, marqueurs) in pistes.items():
        duree = frames[-1]["t"]
        json.dump({"name": nom, "loop": nom in BOUCLES, "priority": "Idle" if nom in BOUCLES else "Action",
                   "duree": duree, "frames": frames, "markers": marqueurs},
                  open(os.path.join(out, f"anim_{nom}.json"), "w", encoding="utf-8"))
        if nom in VUES or nom == "Shoot2":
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
        if nom in BOUCLES:
            controle[nom]["boucle"] = True
            controle[nom]["ecart_max_vs_repos"] = list(np.max([ecart(f, repos) for f in frames], axis=0).tolist())
    # tables de vue du code caméra, relues des vue_<Nom>.json (pistes réécrites ou export existant)
    tables = {nom: json.load(open(os.path.join(out, f"vue_{nom}.json"), encoding="utf-8"))["rxryrz"] for nom in VUES}
    ecrire_luau(tables, os.path.join(HERE, "..", "..", "src", "shared", "WeaponViewTables.luau"))
    if "Shoot" in lues:
        json.dump({"scale": echelles[0], "repos": repos, "fps": FPS}, open(rig_path, "w", encoding="utf-8"))
    json.dump(controle, open(controle_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps({nom: controle[nom] for nom in pistes}, ensure_ascii=False))
