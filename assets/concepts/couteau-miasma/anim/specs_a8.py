"""Attaque 1 de l'étape A8 (#694) : la piste A7, sans mouvement parasite entre le repos et la levée, en vue dynamique et
en vue fixe.

Retour de l'utilisateur (12/12) : entre la position de base et le début de l'attaque, l'arme change de sens (elle roule
sur son axe, l'œil disparaît). Au repos E, le fil (-X) est déjà tourné vers le sens de la levée (sens horaire vu du
joueur, produit scalaire 0,96) : aucun roulis n'est nécessaire. Donc :
- du repos au départ de la levée (0 → T_LEVEE), l'arme descend en translation avec les mains et sa pointe s'incline
  vers le sol d'un seul mouvement continu, dans le plan de la lame (rotation autour de la normale de la face, sens
  antihoraire, INCLINAISON degrés), sans roulis autour de l'axe de la lame ;
- à partir de la levée, la lame est le pendule d'A7 (même intention, mêmes mains, mêmes temps), lancé depuis cette
  orientation ; son orientation suit la direction simulée par transport parallèle (la plus petite rotation d'une image
  à l'autre) : jamais de rotation autour de l'axe de la lame ;
- vue fixe : la caméra ne bouge pas et le viewmodel porte la rotation que la vue dynamique donnait (pose monde = V · pose
  caméra).
"""

import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
import specs_a7 as a7  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS = a7.FPS
S = a7.S
T_LEVEE = 0.52
INCLINAISON = 45.0
T_RELEVE = 1.35  # début du relevé (A7)
ROULIS_RELEVE = math.radians(7)  # pointe vers le sol à la fin de la descente (degrés, dans le plan de la lame)

F_REST = pl.gaze_face(REST["H"], REST["b"], S, 0.0)
R_REST = pl.weapon_matrix(REST["H"], REST["b"], F_REST, S)[:3, :3] / S
AXE_FACE = R_REST[:, 2]  # normale de la face (vers le joueur) : axe de l'inclinaison


# Cette méthode permet de lisser une progression 0 → 1 (départ et arrivée à vitesse nulle).
def lisse(x):
    x = min(max(x, 0.0), 1.0)
    return 10 * x**3 - 15 * x**4 + 6 * x**5


# Cette méthode permet de calculer l'orientation de la descente à l'instant t : le repos incliné, autour de la normale
# de la face, d'une fraction lisse de INCLINAISON (un seul sens, pas de roulis sur l'axe de la lame).
def orientation_descente(t):
    a = math.radians(INCLINAISON) * lisse(t / T_LEVEE)
    return Rotation.from_rotvec(AXE_FACE * a).as_matrix() @ R_REST


# Cette méthode permet de faire suivre à l'arme une nouvelle direction de lame par la plus petite rotation (transport
# parallèle) lorsqu'on veut une orientation sans roulis autour de l'axe de la lame.
def transporter(R_prev, d_new):
    d_prev = -R_prev[:, 1]
    return pl.rot_between(d_prev, d_new) @ R_prev


# Cette méthode permet de construire les images de l'attaque corrigée (vue dynamique) : descente posée, puis pendule.
def attaque1():
    f, _, _ = a7.trajet_mains()
    R_bas = orientation_descente(T_LEVEE)
    d_bas = -R_bas[:, 1]
    # l'intention du poignet part de la lame telle qu'elle est en bas (pas de recalage au départ de la levée)
    a7.INTENTION[:] = [(t, d_bas if t <= T_LEVEE else d, k, c) for t, d, k, c in a7.INTENTION]
    sim = a7.simulate(T_LEVEE, d_bas)
    t_sim0 = sim[0][0]
    n = int(round(a7.T_FIN * FPS)) + 1
    frames, etats = [], []
    R_prev = R_REST
    for i in range(n):
        t = i / FPS
        H = f(t)
        if t < T_LEVEE:
            R = orientation_descente(t)
            d, w = -R[:, 1], np.zeros(3)
        else:
            k = min(int(round((t - t_sim0) * a7.HZ)), len(sim) - 1)
            _, d, w = sim[k]
            R = transporter(R_prev, d)
            if t >= T_RELEVE:
                # au relevé, la face revient doucement vers le joueur (roulis borné par image, un seul sens)
                y = R[:, 1]
                z_cible = pl.unit(R_REST[:, 2] - y * R_REST[:, 2].dot(y))
                ang = math.atan2(np.cross(R[:, 2], z_cible).dot(y), R[:, 2].dot(z_cible))
                ang = max(-ROULIS_RELEVE, min(ROULIS_RELEVE, ang))
                R = Rotation.from_rotvec(y * ang).as_matrix() @ R
        if i > n - 6:  # dernières images : rejoindre exactement le repos
            a = (n - 1 - i) / 5
            R = Slerp([0, 1], Rotation.from_matrix([R_REST, R]))([a]).as_matrix()[0]
        R_prev = R
        dH = H - np.asarray(REST["H"], float)
        ep = {s_: (pl.SHOULDER[s_] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])).tolist() for s_ in ("Right", "Left")}
        frames.append({"H": list(H), "R": R.tolist(), "vue": a7.vue(t), "epaules": ep})
        etats.append({"t": t, "d": d.tolist(), "w": float(np.linalg.norm(w))})
    return frames, etats


# Cette méthode permet de passer la piste en vue fixe : la rotation que faisait la vue est portée par le viewmodel
# (mains, arme, épaules tournées autour de la caméra), la caméra ne bouge plus ; `part` = fraction de la rotation
# reportée (1 = toute ; moins si les mains sortiraient du cadre).
def vue_fixe(frames, part=1.0):
    out = []
    for fr in frames:
        yaw, pitch, roll = (part * x for x in fr["vue"])
        V = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
        out.append({"H": list(V @ np.asarray(fr["H"])), "R": (V @ np.asarray(fr["R"])).tolist(), "vue": [0.0, 0.0, 0.0],
                    "epaules": {s_: list(V @ np.asarray(p)) for s_, p in fr["epaules"].items()}})
    return out


FRAMES, ETATS = attaque1()
PART_VUE_FIXE = float(os.environ.get("A8_PART", 0.7))
FRAMES_FIXE = vue_fixe(FRAMES, PART_VUE_FIXE)
COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": [0, 0, -6], "regard": a7.regard}
PISTES = {
    "Attaque1Dyn": {**COMMUN, "frames": FRAMES},
    "Attaque1Fixe": {**COMMUN, "frames": FRAMES_FIXE},
}
