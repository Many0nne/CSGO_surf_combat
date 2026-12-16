"""Attaque 1 de l'étape A9 (#694) : tenue de base tournée sur elle-même (R1 à R3) et attaque plus rapide (V1, V2).

Retour de l'utilisateur (12/12) : « la lame doit être un peu plus orientée, le tranchant vers l'horizon […] simplement
la réorienter : là l'œil est face à nous, la tourner un peu » ; « le mouvement doit être un peu plus rapide ».

- Tenue : roulis du repos E autour de l'axe long de la lame, sens négatif : le fil (-X, bord arrondi) passe de « vers
  le haut de l'écran » à « vers le fond de la scène » (l'horizon), la face de l'œil passe de face à trois quarts. Les
  mains, la direction de la pointe et l'échelle ne bougent pas.
- L'attaque A8 part de cette tenue et y revient : la descente s'incline autour du même axe que A8 (perpendiculaire à
  la lame, donc sans roulis sur son axe), la levée part de cette orientation, transport parallèle ensuite, la face
  revient vers la tenue au relevé.
- Vitesse : la descente, la tenue en bas et la levée (jusqu'à la fin de la levée, 0,95 s en A8) sont jouées `s` fois
  plus vite (clés des mains, de l'intention du poignet et de la vue) ; la suite (chute, relevé) garde sa durée et ne
  fait que se décaler. La lame est resimulée : une levée plus rapide lui donne plus d'élan, la gravité ne change pas.
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS = a7.FPS
S = a7.S
FIN_LEVEE = 0.95  # fin de la levée en A8 : au-delà, les temps ne sont que décalés
ORIG = {"MAINS": copy.deepcopy(a7.MAINS), "INTENTION": copy.deepcopy(a7.INTENTION), "VUE": copy.deepcopy(a7.VUE)}
TENUES = {"R0": 0.0, "R1": -20.0, "R2": -35.0, "R3": -50.0}
VITESSES = {"V0": 1.0, "V1": 0.75, "V2": 0.6}  # facteur de durée de la descente + tenue en bas + levée


# Cette méthode permet de calculer la tenue de base tournée de `roulis` degrés autour de l'axe de la lame.
def tenue(roulis):
    y = a8.R_REST[:, 1]
    return Rotation.from_rotvec(y * math.radians(roulis)).as_matrix() @ a8.R_REST


# Cette méthode permet de transposer un instant d'A8 sur la piste accélérée (début joué `s` fois plus vite, fin décalée).
def retemps(t, s):
    return t * s if t <= FIN_LEVEE else t - FIN_LEVEE * (1 - s)


# Cette méthode permet de construire l'attaque pour une tenue et une vitesse : clés A7/A8 retemporisées, lame
# resimulée, orientation sans roulis parasite de la tenue au départ de la levée.
def attaque(roulis, s):
    a7.MAINS[:] = [(retemps(t, s), *rest) for t, *rest in ORIG["MAINS"]]
    a7.INTENTION[:] = [(retemps(t, s), *rest) for t, *rest in ORIG["INTENTION"]]
    a7.VUE[:] = [(retemps(t, s), *rest) for t, *rest in ORIG["VUE"]]
    a7.T_FIN = a7.MAINS[-1][0]
    t_lev, t_rel = a8.T_LEVEE * s, retemps(a8.T_RELEVE, s)
    R0 = tenue(roulis)
    f, _, _ = a7.trajet_mains()

    # Cette méthode permet d'incliner la tenue vers le sol pendant la descente (même axe qu'A8, perpendiculaire à la
    # lame : aucun roulis sur son axe), d'un seul mouvement lissé.
    def descente(t):
        a = math.radians(a8.INCLINAISON) * a8.lisse(t / t_lev)
        return Rotation.from_rotvec(a8.AXE_FACE * a).as_matrix() @ R0

    d_bas = -descente(t_lev)[:, 1]
    sim = a7.simulate(t_lev, d_bas)
    t_sim0 = sim[0][0]
    n = int(round(a7.T_FIN * FPS)) + 1
    frames, etats = [], []
    R_prev = R0
    for i in range(n):
        t = i / FPS
        H = f(t)
        if t < t_lev:
            R = descente(t)
            d, w = -R[:, 1], np.zeros(3)
        else:
            k = min(int(round((t - t_sim0) * a7.HZ)), len(sim) - 1)
            _, d, w = sim[k]
            R = a8.transporter(R_prev, d)
            if t >= t_rel:  # au relevé, la face revient vers la tenue (roulis borné, un seul sens)
                y = R[:, 1]
                z_cible = pl.unit(R0[:, 2] - y * R0[:, 2].dot(y))
                ang = math.atan2(np.cross(R[:, 2], z_cible).dot(y), R[:, 2].dot(z_cible))
                ang = max(-a8.ROULIS_RELEVE, min(a8.ROULIS_RELEVE, ang))
                R = Rotation.from_rotvec(y * ang).as_matrix() @ R
        if i > n - 6:
            a = (n - 1 - i) / 5
            R = Slerp([0, 1], Rotation.from_matrix([R0, R]))([a]).as_matrix()[0]
        R_prev = R
        dH = H - np.asarray(REST["H"], float)
        ep = {s_: (pl.SHOULDER[s_] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])).tolist() for s_ in ("Right", "Left")}
        frames.append({"H": list(H), "R": R.tolist(), "vue": a7.vue(t), "epaules": ep})
        etats.append({"t": t, "d": d.tolist(), "w": float(np.linalg.norm(w))})
    temps = {"descente": [0.0, round(0.40 * s, 3)], "bas_tenu": [round(0.40 * s, 3), round(t_lev, 3)],
             "levee": [round(t_lev, 3), round(FIN_LEVEE * s, 3)], "chute": [round(FIN_LEVEE * s, 3), round(t_rel, 3)],
             "releve": [round(t_rel, 3), round(a7.T_FIN, 3)]}
    return frames, etats, temps


# Cette méthode permet de construire une tenue fixe qui respire (repos E tourné), pour comparer R0 à R3.
def tenue_respire(roulis, n=45):
    R0 = tenue(roulis)
    H0 = np.asarray(REST["H"], float)
    return [{"H": list(H0 + np.array([0, 0.03 * math.sin(2 * math.pi * i / n), 0])), "R": R0.tolist(),
             "vue": [0.0, 0.0, 0.0]} for i in range(n)]


COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": [0, 0, -6], "regard": a7.regard}
TENUE_RECO = os.environ.get("A9_TENUE", "R2")
PISTES, TEMPS = {}, {}
for nom, r in TENUES.items():
    PISTES["Tenue" + nom] = {**COMMUN, "frames": tenue_respire(r), "regard": lambda t: 0.0}
for nom, s in VITESSES.items():
    fr, et, tp = attaque(TENUES[TENUE_RECO], s)
    PISTES["Attaque" + nom] = {**COMMUN, "frames": fr}
    TEMPS[nom] = tp
