"""Étape S2 (#694) : coup lourd (clic droit), « un coup d'épée qui vient du ciel et qui tombe, qui s'abat », trois voies.

Référence : `ref05/clips/08` (caméra fixe), lue image par image : armé au-dessus de la tête 45,45 → 46,0 s, garde haute
à droite, lame verticale (46,5 → 47,2 s), chute en diagonale du haut droit vers la gauche (47,25 → 47,55 s, partie
rapide 0,15 s), sortie des mains en bas à gauche. Chivalry (03, 04) : armé tenu avec effort, récupération lourde (le
bras retombe bas, remonte lentement).

Construction (principes de la reprise) :
- départ et retour sur la tenue R2 ; mains toujours à la profondeur de la tenue (± 15 %) ;
- la lame est le pendule de `specs_a7.simulate` sur toute la piste : armé tiré par le poignet avec effort (raideur
  forte, poids tenu), suspension au sommet, chute = gravité + poussée des bras (raideur faible, poids libre), la lame
  n'est pas freinée à l'impact : elle continue vers le sol par son élan, puis le poignet la resoulève jusqu'à R2 ;
- orientation par transport parallèle depuis R2 (aucun roulis sur l'axe de la lame entre la tenue et la fin de la
  chute) : la direction de la lame au sommet fixe le plan de chute ; il est choisi pour que le fil (-X) arrive le
  premier. Au relevé seulement, la face revient vers la tenue (roulis borné, un seul sens, comme A9) ;
- vue dynamique : elle lève avec l'armé et plonge avec la chute ; secousse B (S1) à l'image des dégâts ;
- épaules : buste qui accompagne (20 % du déplacement des mains), puis trajectoire continue (`specs_a10.epaules_continues`).

Voies :
- L1 : armé par-dessus l'épaule droite, chute en diagonale du haut droit vers le bas gauche (comme la référence 08),
  suspension courte ;
- L2 : armé au-dessus de la tête, chute verticale au centre, suspension courte ;
- L3 : comme L1, armé plus haut et suspension longue (le plus lourd, dégâts plus tard).

Les directions des clés sont dans l'espace de la caméra (x à droite, y en haut, z vers le joueur).
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

os.environ.setdefault("A10_CORRIGER", "0")  # on n'a besoin que de la fonction des épaules d'A10, pas de ses pistes
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
import specs_a9 as a9  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS = a7.FPS
S = a7.S
R0 = a9.tenue(a9.TENUES["R2"])
B0 = -R0[:, 1]  # direction de la lame dans la tenue (vers la pointe)
SECOUSSE = os.environ.get("S2_SECOUSSE", "B")
CENTRE = np.array([0.0, -2.9, 0.0])  # milieu de la lame (repère de l'arme)
u = pl.unit


# Cette méthode permet de tourner une direction de lame autour de la normale de sa face (dans le plan de la lame) de
# `deg` degrés vers le fil (-X) lorsqu'on place les clés de la chute dans son plan.
def vers_fil(d, face, deg):
    return Rotation.from_rotvec(-u(face) * math.radians(deg)).apply(u(d))


# Cette méthode permet de construire les tables d'une voie (mains, intention, vue) à partir de ses réglages : sommet de
# l'armé, durée de la suspension, trajet des mains. Le plan de chute est celui de la lame réelle en fin de suspension
# (`d_reel`, `face_reel`, second temps de la simulation) ; sans eux, estimé par le transport de R2 jusqu'au sommet.
def tables(v, d_reel=None, face_reel=None):
    d_top = u(v["d_top"])
    d2 = d_top if d_reel is None else u(d_reel)
    face = a8.transporter(R0, d_top)[:, 2] if face_reel is None else u(face_reel)
    d_imp = vers_fil(d2, face, v["angle_impact"])  # lame lancée, en passant par l'impact
    d_bas = vers_fil(d2, face, v["angle_fin"])  # au bout de l'élan, pointe vers le sol
    t1, t2, t3 = v["t_sommet"], v["t_sommet"] + v["suspension"], v["t_sommet"] + v["suspension"] + v["chute"]
    t4, t5, tf = t3 + v["elan"], t3 + v["elan"] + v["pose_bas"], v["t_fin"]
    mains = [(0.0, *v["m_repos"]), (0.12, *v["m_depart"]), (t1 - 0.08, *v["m_monte"]), (t1, *v["m_sommet"]),
              (t2, *v["m_suspendu"]), (t2 + 0.07, *v["m_suspendu"]), (t2 + 0.6 * (t3 - t2), *v["m_impact"]), (t3, *v["m_chute"]), (t4, *v["m_bas"]),
             (t5, *v["m_bas2"]), (t5 + 0.45 * (tf - t5), *v["m_releve"]), (tf, *v["m_repos"])]
    intention = [
        (0.0, B0, 260.0, 1.0),
        (0.10, B0, 300.0, 1.0),  # la tenue part sans roulis ni à-coup
        (t1 - 0.15, d_top, v["k_arme"], 1.0),  # l'armé : le poignet tire la lame vers le ciel avec effort, poids tenu
        (t2, d2, v["k_arme"], 1.0),  # suspension : tenue au sommet, presque immobile
        (t2 + 0.06, d_imp, v["k_chute"], 0.0),  # relâchée : les bras poussent, la gravité fait le reste
        (t3, d_bas, 150.0, 0.0),
        (t4, d_bas, 350.0, 0.3),  # les bras absorbent l'élan peu à peu : rien ne la freine net, elle ne repasse pas
        (t5, d_bas, 350.0, 0.6),
        (t5 + 0.55 * (tf - t5), B0, 650.0, 1.0),  # on la resoulève
        (tf, B0, 900.0, 1.0),
    ]
    # vue (t, lacet, tangage, roulis), en degrés, convention de simulate : lacet positif = vers la gauche
    vue = [(0.0, 0.0, 0.0, 0.0), (t1, *v["vue_sommet"]), (t2, *v["vue_sommet"]), (t3 + 0.05, *v["vue_chute"]),
           (t4 + 0.1, *v["vue_bas"]), (t5 + 0.5 * (tf - t5), *[0.4 * x for x in v["vue_bas"]]), (tf, 0.0, 0.0, 0.0)]
    temps = {"arme": [0.0, round(t1, 3)], "suspension": [round(t1, 3), round(t2, 3)], "chute": [round(t2, 3), round(t3, 3)],
             "elan": [round(t3, 3), round(t4, 3)], "bas": [round(t4, 3), round(t5, 3)], "releve": [round(t5, 3), tf]}
    return mains, intention, vue, temps, face


VOIES = {
    "L1": {
        "titre": "L1 : épaule droite, diagonale",
        "d_top": (0.15, 0.90, 0.30), "angle_impact": 95.0, "angle_fin": 150.0, "k_arme": 6000.0, "k_chute": 900.0,
        "t_sommet": 0.55, "suspension": 0.12, "chute": 0.32, "elan": 0.22, "pose_bas": 0.18, "t_fin": 2.25,
        # mains (u, v, profondeur) : elles traversent l'écran du haut droit vers le bas gauche (référence 08), la lame
        # traîne derrière elles et passe sur le réticule
        "m_repos": (0.78, 0.92, 3.4), "m_depart": (0.79, 0.90, 3.4), "m_monte": (0.74, 0.70, 3.2),
        "m_sommet": (0.72, 0.62, 3.1), "m_suspendu": (0.72, 0.61, 3.1), "m_impact": (0.46, 0.70, 3.1),
        "m_chute": (0.22, 0.82, 3.15), "m_bas": (0.14, 0.98, 3.3), "m_bas2": (0.13, 1.03, 3.3),
        "m_releve": (0.58, 0.99, 3.35),
        "vue_sommet": (-4.0, 10.0, -3.0), "vue_chute": (4.0, -10.0, 3.0), "vue_bas": (5.0, -12.0, 3.0),
    },
    "L2": {
        "titre": "L2 : au-dessus de la tête, verticale",
        "d_top": (0.0, 0.92, 0.35), "angle_impact": 95.0, "angle_fin": 150.0, "k_arme": 6000.0, "k_chute": 900.0,
        "t_sommet": 0.55, "suspension": 0.16, "chute": 0.32, "elan": 0.22, "pose_bas": 0.18, "t_fin": 2.30,
        "m_repos": (0.78, 0.92, 3.4), "m_depart": (0.77, 0.90, 3.4), "m_monte": (0.66, 0.66, 3.2),
        "m_sommet": (0.58, 0.58, 3.1), "m_suspendu": (0.58, 0.57, 3.1), "m_impact": (0.53, 0.80, 3.1),
        "m_chute": (0.52, 0.95, 3.2), "m_bas": (0.51, 1.03, 3.3), "m_bas2": (0.52, 1.03, 3.3),
        "m_releve": (0.68, 0.98, 3.35),
        "vue_sommet": (0.0, 12.0, 0.0), "vue_chute": (0.0, -11.0, 0.0), "vue_bas": (0.0, -13.0, 0.0),
    },
    "L3": {
        "titre": "L3 : épaule droite, armé haut, suspension longue",
        "d_top": (0.15, 0.90, 0.30), "angle_impact": 95.0, "angle_fin": 150.0, "k_arme": 6000.0, "k_chute": 900.0,
        "t_sommet": 0.58, "suspension": 0.25, "chute": 0.32, "elan": 0.22, "pose_bas": 0.18, "t_fin": 2.45,
        "m_repos": (0.78, 0.92, 3.4), "m_depart": (0.79, 0.90, 3.4), "m_monte": (0.74, 0.64, 3.15),
        "m_sommet": (0.72, 0.54, 3.05), "m_suspendu": (0.72, 0.53, 3.05), "m_impact": (0.46, 0.70, 3.1),
        "m_chute": (0.22, 0.82, 3.15), "m_bas": (0.14, 0.98, 3.3), "m_bas2": (0.13, 1.03, 3.3),
        "m_releve": (0.58, 0.99, 3.35),
        "vue_sommet": (-5.0, 14.0, -4.0), "vue_chute": (4.0, -10.0, 3.0), "vue_bas": (5.0, -12.0, 3.0),
    },
}


# Cette méthode permet de mesurer la distance à l'écran (en largeurs d'écran) entre le réticule et la lame d'une image
# (segment du talon à la pointe, partie devant la caméra).
def distance_reticule(f):
    best = 9.0
    for a in np.linspace(0, 1, 40):
        uu, vv, ok = pl.project(pl.apply(f["M"], pl.REP["Pointe"] * a))
        if ok or (-0.2 < uu < 1.2 and -0.2 < vv < 1.2):
            best = min(best, math.hypot(uu - 0.5, (vv - 0.5) * 9 / 16))
    return best


# Cette méthode permet de trouver l'image des dégâts d'un coup qui balaie l'écran de haut en bas : la première image de
# la chute où la lame passe sur le réticule (à moins de 0,02 largeur d'écran), sinon celle où elle en passe au plus près.
# (L'attaque 1 prenait le milieu de la lame au plus près du centre : ici la lame couvre le réticule plus tôt, plus longue.)
def image_degats(frames, temps):
    t0, t1 = temps["chute"][0], temps["elan"][1]
    best, deg = 9.0, None
    for i, f in enumerate(frames):
        if t0 <= f["t"] <= t1:
            dd = distance_reticule(f)
            if dd <= 0.02:
                return i
            if dd < best:
                best, deg = dd, i
    return deg


# Cette méthode permet de construire les images d'une voie (vue dynamique, sans secousse) : pendule sur toute la piste,
# transport parallèle depuis R2, face ramenée vers la tenue au relevé, épaules continues.
def coup_lourd(v):
    mains, intention, vue, temps, face = tables(v)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    a7.T_FIN = mains[-1][0]
    f, _, _ = a7.trajet_mains()
    sim1 = a7.simulate(0.0, B0)
    t2 = temps["suspension"][1]
    i2 = int(round(t2 * FPS))
    # premier temps : armé et suspension ; orientation transportée jusqu'à la fin de la suspension
    R_prev = R0
    for i in range(1, i2 + 1):
        R_prev = a8.transporter(R_prev, sim1[min(int(round(i / FPS * a7.HZ)), len(sim1) - 1)][1])
    # second temps : chute dans le plan de la lame réelle, depuis la lame suspendue, vitesse reprise telle quelle
    mains, intention, vue, temps, face = tables(v, -R_prev[:, 1], R_prev[:, 2])
    a7.INTENTION[:] = intention
    sim2 = a7.simulate(i2 / FPS, -R_prev[:, 1], sim1[min(int(round(t2 * a7.HZ)), len(sim1) - 1)][2])
    n = int(round(a7.T_FIN * FPS)) + 1
    t_rel = temps["releve"][0]
    frames, etats = [], []
    R_prev = R0
    for i in range(n):
        t = i / FPS
        H = f(t)
        if i <= i2:
            _, d, w = sim1[min(int(round(t * a7.HZ)), len(sim1) - 1)]
        else:
            _, d, w = sim2[min(int(round((t - sim2[0][0]) * a7.HZ)), len(sim2) - 1)]
        R = a8.transporter(R_prev, d)
        if t >= t_rel:  # au relevé, la face revient vers la tenue (roulis borné, un seul sens)
            y = R[:, 1]
            z_cible = u(R0[:, 2] - y * R0[:, 2].dot(y))
            ang = math.atan2(np.cross(R[:, 2], z_cible).dot(y), R[:, 2].dot(z_cible))
            ang = max(-a8.ROULIS_RELEVE, min(a8.ROULIS_RELEVE, ang))
            R = Rotation.from_rotvec(y * ang).as_matrix() @ R
        if i > n - 6:
            a = (n - 1 - i) / 5
            R = Slerp([0, 1], Rotation.from_matrix([R0, R]))([a]).as_matrix()[0]
        if i == 0:
            R = R0
        R_prev = R
        dH = H - np.asarray(REST["H"], float)
        ep = {s_: (pl.SHOULDER[s_] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])).tolist() for s_ in ("Right", "Left")}
        yaw, pitch, roll = a7.vue(t)
        frames.append({"H": list(H), "R": R.tolist(), "vue": [yaw, roll, pitch], "epaules": ep})  # ordre de motion
        etats.append({"t": t, "d": d.tolist(), "w": w.tolist()})
    return a10.epaules_continues(frames), etats, temps, face


# Cette méthode permet de construire le regard de l'œil d'une voie : la cible de la fin de la suspension à la fin de
# l'élan, le joueur sinon.
def regard_voie(temps):
    t0, t1 = temps["suspension"][1] - 0.1, temps["elan"][1]
    return lambda t: 1.0 if t0 < t < t1 else 0.0


COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": [0, 0, -6]}
PISTES, INFOS = {}, {}
for _nom in filter(None, os.environ.get("S2_VOIES", "L1,L2,L3").split(",")):
    _fr, _et, _tp, _face = coup_lourd(VOIES[_nom])
    _piste = {**COMMUN, "frames": _fr, "regard": regard_voie(_tp)}
    _deg = image_degats(motion.build_frames_track(_piste), _tp)
    INFOS[_nom] = {"etats": _et, "temps": _tp, "face": _face.tolist(), "image_degats": _deg,
                   "vues_sans_secousse": copy.deepcopy([f["vue"] for f in _fr]),
                   "secousse": sec.appliquer(_fr, SECOUSSE, _deg, FPS) if _deg is not None else []}
    PISTES["Lourd" + _nom] = _piste
