"""Attaque 1 finale de l'étape A10 (#694) : tenue R2 (roulis 35°), vitesse V1 (dégâts à 0,63 s), bloc des avant-bras
corrigé, en vue dynamique et en vue fixe (le viewmodel porte 70 % de la rotation de vue, comme en A8).

Cause du bloc (fin de la levée, mains en haut à droite, x ≈ 3 à 4,3) : les épaules d'A9 (nominales + 20 % du
déplacement des mains) sont trop loin ; le rig retombe alors sur `pose_lib.search_shoulder`, qui choisit pour chaque
image une épaule indépendante. L'épaule saute d'une image à l'autre (jusqu'à 1 stud), l'avant-bras droit sort de côté,
à plat vers le bord droit, et le bras gauche, trop court, montre son coude et son bras en bas de l'écran.

Correction : les épaules deviennent une trajectoire continue, le buste accompagne le geste. Image par image, on cherche
autour de l'épaule de l'image précédente (pas de 0,125, ±0,375) celle qui garde le bras valide (allonge, coude et bras
hors champ, rien contre la caméra) et l'avant-bras fin, au plus près de l'épaule d'A9 ; l'épaule droite peut descendre
et reculer pour que l'avant-bras arrive par le bas. La trajectoire est ensuite lissée. Elle est calculée séparément
pour la vue dynamique et la vue fixe. Rien d'autre ne change : mains, lame, temps, tenue, orientation.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
import specs_a9 as a9  # noqa: E402

TENUE, VITESSE = a9.TENUES["R2"], a9.VITESSES["V1"]
PART_VUE_FIXE = 0.7
CORRIGER = os.environ.get("A10_CORRIGER", "1") == "1"  # 0 = épaules d'A9 (relevé « avant »)
LARGEUR_MAX = float(os.environ.get("A10_LARGEUR", 0.11))  # largeur visée de l'avant-bras (mesure analytique)
GM = (pl.GRIP["Right"] + pl.GRIP["Left"]) / 2


# Cette méthode permet de calculer les poignets d'une image (même calcul que motion.build_frames_track, sans corps).
def poignets(fr):
    R = np.asarray(fr["R"], float)
    M = np.eye(4)
    M[:3, :3] = R * a9.S
    M[:3, 3] = np.asarray(fr["H"], float) - a9.S * R @ GM
    return {s: pl.apply(M, a7.GRIPS[s]) for s in ("Right", "Left")}


# décalages possibles de l'épaule par rapport à celle d'A9 (buste qui accompagne : vers la droite surtout, plus bas,
# plus en arrière ou plus en avant)
GRILLE = {
    "Right": [np.array([dx, dy, dz]) for dx in np.arange(-0.5, 1.51, 0.25) for dy in np.arange(-1.0, 0.51, 0.25)
              for dz in np.arange(-1.0, 0.76, 0.25)],
    # bras gauche : quand les mains sont en haut à droite (x ≈ 4), il ne les atteint qu'avec le buste tourné, épaule
    # portée jusqu'à 5 studs vers la droite (toujours hors champ)
    "Left": [np.array([dx, dy, dz]) for dx in np.arange(-0.5, 5.01, 0.5) for dy in np.arange(-1.0, 1.51, 0.5)
             for dz in np.arange(-1.5, 1.01, 0.5)],
}
LIEN = float(os.environ.get("A10_LIEN", 3.0))  # poids de la continuité d'une image à l'autre (carré du saut)


# Cette méthode permet de noter une épaule candidate lorsqu'on cherche la trajectoire : bras invalide exclu (None),
# avant-bras plus large que LARGEUR_MAX pénalisé, écart à l'épaule d'A9 compté.
def cout(side, poignet, sh, base):
    if np.linalg.norm(poignet - sh) > (pl.UPPER + pl.LOWER) * pl.MAX_REACH:
        return None
    bras = pl.solve_arm(side, poignet, sh, pl.POLE[side])
    if pl.check_arm(bras):
        return None
    w = pl.apparent_width(bras) or 0.0
    return 0.3 * np.linalg.norm(sh - base) + 40 * max(0.0, w - LARGEUR_MAX)


# Cette méthode permet de construire la trajectoire continue des épaules d'une piste lorsque les épaules d'A9 font
# retomber le rig sur une recherche image par image : chemin de coût minimal sur la grille (Viterbi), puis lissage.
def epaules_continues(frames):
    for s in ("Right", "Left"):
        G = np.array(GRILLE[s])
        saut = LIEN * ((G[:, None, :] - G[None, :, :]) ** 2).sum(-1)  # coût de transition entre décalages
        couts, retours = [], []
        for fr in frames:
            wr, base = poignets(fr)[s], np.asarray(fr["epaules"][s], float)
            c = [cout(s, wr, base + d, base) for d in G]
            c = np.array([1e3 + 5 * np.linalg.norm(d) if x is None else x for x, d in zip(c, G)], float)
            if couts:
                tot = couts[-1][None, :] + saut  # [courant, précédent]
                arg = tot.argmin(axis=1)
                retours.append(arg)
                c = c + tot[np.arange(len(G)), arg]
            couts.append(c)
        k = int(couts[-1].argmin())
        chemin = [k]
        for arg in reversed(retours):
            k = int(arg[k])
            chemin.append(k)
        chemin.reverse()
        brut = G[chemin]
        p = np.pad(brut, ((2, 2), (0, 0)), mode="edge")
        noyau = np.array([1, 4, 6, 4, 1], float) / 16
        lisse = sum(noyau[j] * p[j:j + len(brut)] for j in range(5))
        for fr, dl, db in zip(frames, lisse, brut):
            base = np.asarray(fr["epaules"][s], float)
            wr = poignets(fr)[s]
            # le lissage ne doit pas rendre un bras invalide : sinon, mi-chemin, puis le décalage brut
            for d in (dl, (dl + db) / 2, db):
                if cout(s, wr, base + d, base) is not None:
                    break
            fr["epaules"][s] = (base + d).tolist()
    return frames


FRAMES, ETATS, TEMPS = a9.attaque(TENUE, VITESSE)
FRAMES_FIXE = a8.vue_fixe(FRAMES, PART_VUE_FIXE)
if CORRIGER:
    FRAMES = epaules_continues(FRAMES)
    FRAMES_FIXE = epaules_continues(FRAMES_FIXE)
COMMUN = {"scale": a9.S, "grips": a7.GRIPS, "vue_camera": True, "cible": [0, 0, -6], "regard": a7.regard}
PISTES = {
    "FinaleDyn": {**COMMUN, "frames": FRAMES},
    "FinaleFixe": {**COMMUN, "frames": FRAMES_FIXE},
}
