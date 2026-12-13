"""Étape S2 bis (#694) : coup lourd (clic droit), L1 et L2 corrigées d'après la relecture de S2.

Retours : (1) pendant l'armé, on voyait des bras, pas une épée levée ; (2) le fil arrivait de biais (44 à 50°) ;
(3) la lame passait à côté du réticule. Construction (principes de la reprise inchangés : pendule `simulate`, transport
parallèle sans roulis sur l'axe, mains à la distance de la tenue, vue dynamique, secousse B) :

- **plan de chute par la cible** : la lame tombe dans son plan (perpendiculaire à la face), en s'éloignant de la caméra,
  fil en tête. Ce plan est calculé sur la lame réelle en fin de suspension, et les mains de la chute y sont ramenées de
  façon qu'il passe par la cible, à 6 studs sur l'axe de visée : la lame traverse le réticule. Les dégâts tombent à
  l'image où la lame passe au plus près de cette cible ;
- **armé visible** : les mains restent basses dans l'écran ; la lame passe d'abord par-dessus l'épaule droite, couchée
  en arrière, puis se dresse devant soi, presque verticale, et s'y suspend ; la vue lève les yeux vers elle (tangage
  vers le haut), puis plonge avec la chute. Ce détour tourne la face de côté par simple transport (aucun roulis sur
  l'axe) : au sommet, le fil regarde devant soi (à 14-15° près) ; un détour par-dessus la tête tournait mieux la face
  mais faisait frôler la caméra par la lame (grand aplat sombre à l'écran), il est écarté (dégagement ≥ 2,5 studs) ;
- mains : au sommet, elles sont aussi ramenées dans le plan de chute (deux passes), pour qu'elles ne tirent pas la lame
  de côté pendant la chute.

Voies :
- L1 : diagonale, la lame dressée vers le haut droit (≈ 18° de la verticale), mains en bas à gauche du centre ; elle
  s'abat en diagonale et les mains finissent en bas à gauche ;
- L2 : verticale, la lame dressée droit devant, mains en bas au centre ; elle s'abat droit devant.
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

os.environ.setdefault("A10_CORRIGER", "0")
os.environ["S2_VOIES"] = ""  # on n'emprunte que les fonctions de S2, pas ses pistes
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
import specs_s2 as s2  # noqa: E402
from specs_a2bis import REST, pos  # noqa: E402

FPS, S, R0, B0 = s2.FPS, s2.S, s2.R0, s2.B0
CIBLE = np.array([0.0, 0.0, -6.0])  # ce que vise le joueur : 6 studs sur l'axe de visée (aussi la cible de l'œil)
SECOUSSE = os.environ.get("S2_SECOUSSE", "B")
u = pl.unit
CENTRE, distance_reticule, regard_voie = s2.CENTRE, s2.distance_reticule, s2.regard_voie

VOIES = {
    "L1": {
        "titre": "L1 : diagonale",
        "detour": (0.87, 0.35, 0.35), "d_sus": (0.3, 0.92, -0.25), "k_arme": 6000.0, "k_chute": 900.0,
        "t_depart": 0.03, "t_detour": 0.20, "t_dresse": 0.38, "t_sommet": 0.50, "suspension": 0.20, "chute": 0.34, "elan": 0.22, "pose_bas": 0.18,
        "t_fin": 2.25, "fin_elan": 80.0,
        # mains (u, v, profondeur)
        "m_repos": (0.78, 0.92, 3.4), "m_depart": (0.77, 0.90, 3.4), "m_monte": (0.50, 0.86, 3.25),
        "m_sus": (0.45, 0.81, 3.15), "m_impact": (0.44, 0.86, 3.2), "m_chute": (0.41, 0.94, 3.3),
        "m_bas": (0.37, 1.01, 3.35), "m_bas2": (0.38, 1.02, 3.35), "m_releve": (0.58, 0.99, 3.35),
        # vue (lacet, tangage, roulis) : les yeux suivent la lame levée, puis plongent avec elle
        "vue_sommet": (-4.0, 16.0, -4.0), "vue_chute": (2.0, -10.0, 2.0), "vue_bas": (3.0, -12.0, 2.0),
    },
    "L2": {
        "titre": "L2 : verticale",
        "detour": (0.87, 0.35, 0.35), "d_sus": (0.0, 0.97, -0.25), "k_arme": 6000.0, "k_chute": 900.0,
        "t_depart": 0.03, "t_detour": 0.20, "t_dresse": 0.38, "t_sommet": 0.50, "suspension": 0.20, "chute": 0.34, "elan": 0.22, "pose_bas": 0.18,
        "t_fin": 2.25, "fin_elan": 80.0,
        "m_repos": (0.78, 0.92, 3.4), "m_depart": (0.77, 0.90, 3.4), "m_monte": (0.50, 0.86, 3.25),
        "m_sus": (0.52, 0.80, 3.15), "m_impact": (0.51, 0.87, 3.2), "m_chute": (0.50, 0.96, 3.3),
        "m_bas": (0.49, 1.03, 3.35), "m_bas2": (0.50, 1.03, 3.35), "m_releve": (0.65, 0.99, 3.35),
        "vue_sommet": (0.0, 18.0, 0.0), "vue_chute": (0.0, -11.0, 0.0), "vue_bas": (0.0, -13.0, 0.0),
    },
}


# Cette méthode permet de retrouver (u, v, profondeur) d'un point de l'espace de la caméra (inverse de `pos`).
def uv_de(X):
    d = -X[2]
    return (X[0] / (d * 16 / 9) + 1) / 2, (1 - X[1] / d) / 2, d


# Cette méthode permet de ramener une clé des mains dans le plan de chute (normale `face`, passant par la cible)
# lorsqu'on veut que la lame, en tournant dans son plan, traverse le réticule.
def dans_plan(m, face, cible=CIBLE):
    if face is None:
        return m
    H = np.asarray(pos(*m), float)
    return uv_de(H - face.dot(H - cible) * face)


# Cette méthode permet de mesurer l'angle signé (degrés) dont il faut tourner la lame de d1 à d2 dans son plan, vers le
# fil (positif), autour de la normale de la face.
def angle_vers_fil(d1, d2, face):
    return math.degrees(math.atan2(np.cross(d1, d2).dot(-face), d1.dot(d2)))


# Cette méthode permet de construire les tables d'une voie (mains, intention, vue, temps). Avec `face_mains`, les
# mains du sommet et de la chute sont ramenées dans le plan de chute ; avec `d2` et `face`, la chute est placée dans le
# plan de la lame réelle en fin de suspension, de façon à passer par la cible (`cible` : point visé par le plan,
# corrigé par `voie_sur_cible` de l'écart que laissent les mains et le poids).
def tables(v, face_mains=None, d2=None, face=None, cible=CIBLE):
    t1 = v["t_sommet"]
    t2 = t1 + v["suspension"]
    t3 = t2 + v["chute"]
    t4, t5, tf = t3 + v["elan"], t3 + v["elan"] + v["pose_bas"], v["t_fin"]
    fp = face if face is not None else face_mains
    m_sus = dans_plan(v["m_sus"], face_mains, cible)
    mains = [(0.0, *v["m_repos"]), (0.12, *v["m_depart"]), (t1 - 0.12, *v["m_monte"]), (t1, *m_sus), (t2, *m_sus),
             (t2 + 0.07, *m_sus), (t2 + 0.6 * (t3 - t2), *dans_plan(v["m_impact"], fp, cible)),
             (t3, *dans_plan(v["m_chute"], fp, cible)), (t4, *dans_plan(v["m_bas"], fp, cible)),
             (t5, *dans_plan(v["m_bas2"], fp, cible)),
             (t5 + 0.45 * (tf - t5), *v["m_releve"]), (tf, *v["m_repos"])]
    d_sus = u(v["d_sus"])
    if d2 is None:  # premier temps : la suite de la piste n'est pas encore connue, la lame reste tenue au sommet
        chute = [(t2 + 0.06, d_sus, v["k_arme"], 1.0), (tf, d_sus, v["k_arme"], 1.0)]
        alpha = None
    else:
        H_imp = np.asarray(pos(*dans_plan(v["m_impact"], face, cible)), float)
        alpha = angle_vers_fil(d2, u(cible - H_imp), face)
        d_lance = s2.vers_fil(d2, face, alpha + 25.0)  # les bras la poussent vers la cible et au-delà
        d_bas = s2.vers_fil(d2, face, alpha + v["fin_elan"])  # au bout de l'élan, pointe vers le sol devant soi
        chute = [
            (t2 + 0.06, d_lance, v["k_chute"], 0.0),  # relâchée : les bras poussent, la gravité fait le reste
            (t3, d_bas, 150.0, 0.0),
            (t4, d_bas, 350.0, 0.3),  # les bras absorbent l'élan peu à peu, rien ne la freine net
            (t5, d_bas, 350.0, 0.6),
            (t5 + 0.55 * (tf - t5), B0, 650.0, 1.0),  # on la resoulève
            (tf, B0, 900.0, 1.0),
        ]
    intention = [
        (0.0, B0, 260.0, 1.0),
        (v.get("t_depart", 0.10), B0, 300.0, 1.0),  # la tenue part sans roulis ni à-coup
        (v["t_detour"], u(v["detour"]), v["k_arme"], 1.0),  # la lame passe en haut et en arrière, au-dessus de la tête
        (v["t_dresse"], d_sus, v["k_arme"], 1.0),  # puis se dresse devant soi, assez tôt pour s'arrêter au sommet
        (t2, d_sus, v["k_arme"], 1.0),  # suspension
    ] + chute
    vue = [(0.0, 0.0, 0.0, 0.0), (t1, *v["vue_sommet"]), (t2, *v["vue_sommet"]), (t3 + 0.05, *v["vue_chute"]),
           (t4 + 0.1, *v["vue_bas"]), (t5 + 0.5 * (tf - t5), *[0.4 * x for x in v["vue_bas"]]), (tf, 0.0, 0.0, 0.0)]
    temps = {"arme": [0.0, round(t1, 3)], "suspension": [round(t1, 3), round(t2, 3)], "chute": [round(t2, 3), round(t3, 3)],
             "elan": [round(t3, 3), round(t4, 3)], "bas": [round(t4, 3), round(t5, 3)], "releve": [round(t5, 3), tf]}
    return mains, intention, vue, temps, alpha


# Cette méthode permet de simuler le premier temps (armé et suspension) et de rendre l'orientation de la lame en fin de
# suspension (transport parallèle depuis R2) et la simulation.
def premier_temps(v, face_mains, cible=CIBLE):
    mains, intention, vue, temps, _ = tables(v, face_mains, cible=cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    a7.T_FIN = mains[-1][0]
    sim1 = a7.simulate(0.0, B0)
    i2 = int(round(temps["suspension"][1] * FPS))
    R = R0
    for i in range(1, i2 + 1):
        R = a8.transporter(R, sim1[min(int(round(i / FPS * a7.HZ)), len(sim1) - 1)][1])
    return R, sim1, i2


# Cette méthode permet de construire les images d'une voie (vue dynamique, sans secousse) : deux passes du premier temps
# (les mains du sommet ramenées dans le plan de chute), puis la chute dans le plan réel, transport parallèle, face
# ramenée vers la tenue au relevé, épaules continues ; `cible` : point visé par le plan de chute.
def coup_lourd(v, cible=CIBLE):
    face_mains = None
    for _ in range(2):
        R2, sim1, i2 = premier_temps(v, face_mains, cible)
        face_avant, face_mains = face_mains, R2[:, 2].copy()
    # dernière simulation faite avec `face_avant` : les mains du sommet restent celles-là
    R2, sim1, i2 = premier_temps(v, face_avant, cible)
    face = R2[:, 2].copy()
    mains, intention, vue, temps, alpha = tables(v, face_avant, -R2[:, 1], face, cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    f, _, _ = a7.trajet_mains()
    sim2 = a7.simulate(i2 / FPS, -R2[:, 1], sim1[min(int(round(i2 / FPS * a7.HZ)), len(sim1) - 1)][2])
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
    temps["angle_chute_vers_cible_deg"] = round(alpha, 1)
    return a10.epaules_continues(frames), etats, temps, face


# Cette méthode permet de mesurer la distance (studs) entre la cible et la lame d'une image (segment du talon à la
# pointe).
def distance_cible(f):
    return min(float(np.linalg.norm(pl.apply(f["M"], pl.REP["Pointe"] * a) - CIBLE)) for a in np.linspace(0, 1, 60))


# Cette méthode permet de trouver l'image des dégâts : celle où la lame passe au plus près de la cible pendant la chute
# et l'élan.
def image_degats(frames, temps):
    t0, t1 = temps["chute"][0], temps["elan"][1]
    cand = [(distance_cible(f), i) for i, f in enumerate(frames) if t0 <= f["t"] <= t1]
    return min(cand)[1]


# Cette méthode permet de construire une voie dont la lame passe vraiment par la cible : les mains s'écartent un peu du
# plan entre deux clés (interpolation à l'écran) et le poids tire la lame hors de son plan ; on mesure, à l'image des
# dégâts, l'écart du point de la lame le plus proche de la cible le long de la normale de la face, et on décale d'autant
# le point visé par le plan (trois passes).
def voie_sur_cible(v):
    cible = CIBLE.copy()
    for _ in range(3):
        fr, et, tp, face = coup_lourd(v, cible)
        piste = {**COMMUN, "frames": fr, "regard": regard_voie(tp)}
        frames = motion.build_frames_track(piste)
        deg = image_degats(frames, tp)
        pts = [pl.apply(frames[deg]["M"], pl.REP["Pointe"] * a) for a in np.linspace(0, 1, 60)]
        p = min(pts, key=lambda q: np.linalg.norm(q - CIBLE))
        cible = cible - face.dot(p - CIBLE) * face
    return fr, et, tp, face, piste, deg


COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": CIBLE.tolist()}
PISTES, INFOS = {}, {}
for _nom in filter(None, os.environ.get("S2B_VOIES", "L1,L2").split(",")):
    _fr, _et, _tp, _face, _piste, _deg = voie_sur_cible(VOIES[_nom])
    INFOS[_nom] = {"etats": _et, "temps": _tp, "face": _face.tolist(), "image_degats": _deg,
                   "vues_sans_secousse": copy.deepcopy([f["vue"] for f in _fr]),
                   "secousse": sec.appliquer(_fr, SECOUSSE, _deg, FPS)}
    PISTES["Lourd" + _nom] = _piste
