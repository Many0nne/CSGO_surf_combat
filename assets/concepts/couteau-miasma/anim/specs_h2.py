"""Étape H2 (#694) : coup lourd vertical, sur la voie A de H1, armé qui sort du cadre par le haut.

Relecture de H1 : (1) les bras bouchaient l'écran pendant l'armé (deux aplats sur 70 % de l'écran) ; (2) le détour de la
lame se voyait (lame couchée au-dessus du réticule, œil de face). Gardés tels quels : la chute (entrée par le haut,
verticale sur l'arête, mains qui plongent au centre bas), la résistance de 0,12 s à l'impact, la secousse B, des dégâts
vers 0,9 s.

Construction :
- **armé hors du cadre** : les mains montent vite et sortent par le haut ; jusque-là, la lame garde la direction de R2
  (poignet ferme, aucun roulis, une seule inclinaison continue) et quitte l'écran par le haut avec les mains ;
- **réorientation hors champ** : mains au-dessus de la tête (54° au-dessus de l'axe de visée), la lame se dresse
  verticale et tourne sur son axe pour présenter le fil vers l'avant ; ce roulis est fait seulement quand la lame est
  hors du cadre (contrôlé image par image) ;
- **sommet** : mains à (0 ; 2,7 ; −1,15), épaules écartées (±2,0 ; 0 ; −0,6), coudes vers l'extérieur :
  on ne voit que le bas des deux avant-bras, qui entrent par les coins du haut ; centre de l'écran dégagé, aucun bras à
  moins de 1,5 stud de l'œil, arme entière hors du cadre (position trouvée par recherche puis vérifiée dans Studio) ;
- la chute, l'impact et le relevé sont ceux de H1 (A).
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

os.environ["H1_VOIES"] = ""  # on n'emprunte que les fonctions de H1, pas ses pistes
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
import specs_h1 as h1  # noqa: E402
import specs_s2 as s2  # noqa: E402
import specs_s2b as s2b  # noqa: E402

FPS, S, R0, B0, CIBLE = h1.FPS, h1.S, h1.R0, h1.B0, h1.CIBLE
SECOUSSE = os.environ.get("H2_SECOUSSE", "B")
u = pl.unit
H_REPOS, uv_de, haut, cle, pos_cle = h1.H_REPOS, h1.uv_de, h1.haut, h1.cle, h1.pos_cle
CENTRE, distance_reticule = h1.CENTRE, h1.distance_reticule  # pour controle_s2 et controle_h1

VOIE = {
    **h1.VOIES["A"],
    "titre": "H2 : armé hors du cadre",
    # montée : les mains sortent par le haut du cadre (y > profondeur) à t_sortie, la lame au-dessus d'elles
    "t_sortie": 0.34, "h_monte": tuple(float(x) for x in os.environ.get("H2_MONTE", "1.3,0.2,-2.7").split(",")),
    "h_sortie": tuple(float(x) for x in os.environ.get("H2_SORTIE", "0.5,2.25,-1.85").split(",")),
    # sommet : pommeau compris hors du cadre (rendus Studio : à 2,2 puis 2,4 studs de haut, le pommeau dépassait)
    "h_haut": (0.1, 2.6, -1.25), "h_sommet": (0.0, 2.7, -1.15),
    "epaules_arme": {"Right": (2.0, 0.0, -0.6), "Left": (-2.0, 0.0, -0.6)},
    "pole_arme": (1.0, 0.0, 0.3),  # coudes vers l'extérieur (miroir pour le bras gauche)
    # chute : les coudes redescendent tout de suite (sinon les avant-bras barrent l'écran) et les épaules passent en
    # 0,06 s à celles de la chute de H1 (le Λ gardé), puis reviennent à la tenue comme dans H1
    "retour_poles": 0.05, "epaules_chute": {"Right": (1.2, -1.0, -0.3), "Left": (-1.2, -1.0, -0.3)}, "bascule": 0.06,
    "ecart_epaules": (float(os.environ.get("H2_EP0", 0.15)), float(os.environ.get("H2_EP1", 0.53))),
    # poussée un peu plus loin que H1 (le fil arrive mieux en tête) et résistance de la cible un peu plus longue
    "lance": float(os.environ.get("H2_LANCE", 40.0)), "duree_frein": float(os.environ.get("H2_DUREE_FREIN", 0.13)),
}


# Cette méthode permet de construire les tables de la voie (mains, intention, vue, temps). `gamma` : inclinaison de
# l'intention au sommet (réglée pour que la lame finisse dans le plan vertical de la visée) ; `face`, `d2`, `cible` :
# comme dans H1.
def tables(v, gamma, face=None, d2=None, cible=CIBLE):
    t1 = v["t_sommet"]
    t2 = t1 + v["suspension"]
    t_imp = t2 + v["chute"]
    t3 = t_imp + v["elan"]
    t4 = t3 + v["pose_bas"]
    tf = t4 + v["duree_releve"]
    ts = v["t_sortie"]
    mains = [(0.0, *uv_de(H_REPOS)), (0.12, *uv_de(H_REPOS + np.array([-0.3, 0.6, 0.15]))),
             (0.5 * ts + 0.06, *uv_de(np.asarray(v["h_monte"], float))), (ts, *uv_de(np.asarray(v["h_sortie"], float))),
             cle(0.5 * (ts + t1), v["h_haut"], face, cible), cle(t1, v["h_sommet"], face, cible),
             cle(t2, v["h_sommet"], face, cible)]
    if v.get("h_chute_mi"):  # H3 : clé des mains en début de chute (t, position), absente par défaut
        mains.append(cle(t2 + v["h_chute_mi"][0], v["h_chute_mi"][1], face, cible))
    mains += [cle(t_imp, v["h_impact"], face, cible), cle(t3, v["h_chute"], face, cible),
             cle(t4 - 0.06, v["h_bas"], face, cible), cle(t4, v["h_bas2"], face, cible),
             (t4 + 0.45 * (tf - t4), *uv_de(np.asarray(v["h_releve"], float))), (tf, *uv_de(H_REPOS))]
    d_sus = haut(v["beta_sommet"], gamma)
    k = v["k_arme"]
    if d2 is None:
        chute, alpha = [(t2 + 0.06, d_sus, k, 1.0), (tf, d_sus, k, 1.0)], None
    else:
        H_imp = np.asarray(pos_cle(mains, t_imp), float)
        alpha = h1.angle_vers_fil(d2, u(cible - H_imp), face)
        d_lance = s2.vers_fil(d2, face, alpha + v["lance"])
        d_bas = s2.vers_fil(d2, face, alpha + v["fin_elan"])
        chute = [(t2 + 0.03, d_lance, v["k_chute"], 0.0), (t_imp, d_bas, 160.0, 0.0), (t3, d_bas, 300.0, 0.3),
                 (t4, d_bas, 350.0, 0.6), (t4 + 0.55 * (tf - t4), B0, 650.0, 1.0), (tf, B0, 900.0, 1.0)]
    intention = [
        (0.0, B0, 260.0, 1.0),
        (v["t_depart"], B0, k, 1.0),  # la tenue part sans roulis : la lame garde la direction de R2 en montant
        (ts, B0, k, 1.0),  # jusqu'à ce que les mains (et la lame) soient sorties par le haut
        (ts + 0.5 * (t1 - ts), d_sus, k, 1.0),  # hors champ : la lame se dresse au-dessus de la tête et s'y pose
        (t1, d_sus, k, 1.0),
        (t2, d_sus, k, 1.0),  # suspension
    ] + chute
    vue = [(0.0, 0.0, 0.0, 0.0), (t1, *v["vue_sommet"]), (t2, *v["vue_sommet"]), (t_imp + 0.05, *v["vue_chute"]),
           (t3 + 0.1, *v["vue_bas"]), (t4 + 0.5 * (tf - t4), *[0.4 * x for x in v["vue_bas"]]), (tf, 0.0, 0.0, 0.0)]
    temps = {"arme": [0.0, round(t1, 3)], "suspension": [round(t1, 3), round(t2, 3)],
             "chute": [round(t2, 3), round(t_imp, 3)], "elan": [round(t_imp, 3), round(t3, 3)],
             "bas": [round(t3, 3), round(t4, 3)], "releve": [round(t4, 3), round(tf, 3)], "sortie": round(ts, 3)}
    return mains, intention, vue, temps, alpha


# Cette méthode permet de simuler l'armé et la suspension, et de rendre la simulation, les orientations transportées
# (sans roulis) de chaque image jusqu'à la fin de la suspension, et l'image de fin de suspension.
def premier_temps(v, gamma, face, cible=CIBLE):
    mains, intention, vue, temps, _ = tables(v, gamma, face, cible=cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    a7.T_FIN = temps["suspension"][1] + 0.05
    sim1 = a7.simulate(0.0, B0)
    a7.T_FIN = mains[-1][0]
    i2 = int(round(temps["suspension"][1] * FPS))
    Rs = [R0]
    for i in range(1, i2 + 1):
        Rs.append(a8.transporter(Rs[-1], sim1[min(int(round(i / FPS * a7.HZ)), len(sim1) - 1)][1]))
    return Rs, sim1, i2


# Cette méthode permet de calculer le roulis (radians, autour de la lame) qui amène la face d'une orientation sur l'axe x
# de la caméra lorsqu'on réoriente la lame hors champ.
def roulis_vers_x(R):
    return math.radians(-h1.ecart_face(R))


# Cette méthode permet de régler `gamma` (inclinaison de l'intention au sommet) lorsqu'on veut une lame dans le plan
# vertical de la visée en fin de suspension (composante x de la lame nulle) : sécante.
def regler_gamma(v, face, cible):
    def err(g):
        Rs = premier_temps(v, g, face, cible)[0]
        return float(-Rs[-1][0, 1])  # composante x de la direction de la lame
    g0, g1 = 0.0, 5.0
    e0, e1 = err(g0), err(g1)
    for _ in range(6):
        if abs(e1) < 0.003 or abs(e1 - e0) < 1e-9:
            break
        g0, e0, g1 = g1, e1, max(-20.0, min(20.0, g1 - e1 * (g1 - g0) / (e1 - e0)))
        e1 = err(g1)
    return g1


# Cette méthode permet de donner la part (0 → 1) du roulis hors champ à l'instant t : il commence une fois la lame sortie
# du cadre et finit au sommet.
def part_roulis(t, temps):
    t0, t1 = temps["sortie"] + 0.04, temps["arme"][1]
    a = min(max((t - t0) / (t1 - t0), 0.0), 1.0)
    return a * a * (3 - 2 * a)


# Cette méthode permet de donner la part (0 → 1) des épaules et des coudes de l'armé haut à l'instant t : comme H1 à la
# montée, puis retour pendant la chute même (sinon les avant-bras, écartés, barrent l'écran en descendant).
def melange_epaules(t, temps, retour=0.10):
    t0, t1 = 0.15, 0.8 * temps["arme"][1]
    t2 = temps["suspension"][1]
    if t <= t0:
        a = 0.0
    elif t < t1:
        a = (t - t0) / (t1 - t0)
    elif t <= t2:
        a = 1.0
    else:
        a = max(0.0, 1 - (t - t2) / retour)
    return a * a * (3 - 2 * a)


# Cette méthode permet de donner les épaules visées et leur part à l'instant t : celles de l'armé haut (montée comme
# H1), puis, pendant la chute, celles de la chute de H1, atteintes en `bascule` secondes, et le retour de H1.
def epaules_visees(t, temps, v):
    t2 = temps["suspension"][1]
    a = min(max((t - t2) / v["bascule"], 0.0), 1.0)
    a = a * a * (3 - 2 * a)
    cible = {s_: (1 - a) * np.asarray(v["epaules_arme"][s_], float) + a * np.asarray(v["epaules_chute"][s_], float)
             for s_ in ("Right", "Left")}
    m = h1.melange_epaules(t, temps)
    if t <= t2:  # montée : les épaules s'écartent tôt, avant que les mains passent devant le visage
        r = min(max((t - v["ecart_epaules"][0]) / (v["ecart_epaules"][1] - v["ecart_epaules"][0]), 0.0), 1.0)
        m = r * r * (3 - 2 * r)
    return m, cible


# Cette méthode permet de construire les images de la voie (vue dynamique, sans secousse) : armé (orientation de R2
# transportée, roulis hors champ), chute dans le plan réel (comme H1), épaules et coudes de l'armé haut.
def coup_lourd(v, cible=CIBLE, gamma=None, epaules=True, t_frein=None):
    face = None
    if gamma is None:
        gamma = regler_gamma(v, None, cible)
    for _ in range(2):
        Rs, sim1, i2 = premier_temps(v, gamma, face, cible)
        phi = roulis_vers_x(Rs[-1])
        face = (Rotation.from_rotvec(-Rs[-1][:, 1] * phi).as_matrix() @ Rs[-1])[:, 2].copy()
    gamma = regler_gamma(v, face, cible)
    Rs, sim1, i2 = premier_temps(v, gamma, face, cible)
    phi = roulis_vers_x(Rs[-1])
    R2 = Rotation.from_rotvec(-Rs[-1][:, 1] * phi).as_matrix() @ Rs[-1]
    face = R2[:, 2].copy()
    mains, intention, vue, temps, alpha = tables(v, gamma, face, -R2[:, 1], cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    f, _, _ = a7.trajet_mains()
    t_frein = temps["chute"][1] if t_frein is None else t_frein
    a7.FREIN[:] = [(t_frein, t_frein + v["duree_frein"], v["frein"])]
    # la chute part de la lame suspendue (hors champ) ; seule sa rotation dans le plan de chute est gardée, pour qu'elle
    # tombe dans ce plan
    w2 = np.asarray(sim1[min(int(round(i2 / FPS * a7.HZ)), len(sim1) - 1)][2], float)
    sim2 = a7.simulate(i2 / FPS, -R2[:, 1], face * face.dot(w2))
    a7.FREIN[:] = []
    temps["frein"] = [round(t_frein, 3), round(t_frein + v["duree_frein"], 3)]
    n = int(round(a7.T_FIN * FPS)) + 1
    t_rel = temps["releve"][0]
    frames, etats = [], []
    R_prev = R2
    for i in range(n):
        t = i / FPS
        H = f(t)
        if i <= i2:
            _, d, w = sim1[min(int(round(t * a7.HZ)), len(sim1) - 1)]
            # armé : orientation transportée depuis R2, puis roulis vers le fil en avant, hors champ seulement
            R = Rotation.from_rotvec(-Rs[i][:, 1] * phi * part_roulis(t, temps)).as_matrix() @ Rs[i]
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
        dH = H - H_REPOS
        ep = {s_: (pl.SHOULDER[s_] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])) for s_ in ("Right", "Left")}
        m, visees = epaules_visees(t, temps, v)
        ep = {s_: ((1 - m) * ep[s_] + m * visees[s_]).tolist() for s_ in ep}
        yaw, pitch, roll = a7.vue(t)
        frames.append({"H": list(H), "R": R.tolist(), "vue": [yaw, roll, pitch], "epaules": ep})
        etats.append({"t": t, "d": d.tolist(), "w": w.tolist()})
    temps["angle_chute_vers_cible_deg"] = round(alpha, 1)
    temps["gamma"] = gamma
    temps["roulis_hors_champ_deg"] = round(math.degrees(phi), 1)
    temps["face_le_long_de_la_visee_deg"] = round(math.degrees(math.asin(np.clip(face[2], -1, 1))), 2)
    if epaules:
        frames = a10.epaules_continues(frames)
        px, py, pz = v["pole_arme"]
        for i, fr in enumerate(frames):
            m, visees = epaules_visees(i / FPS, temps, v)
            fr["epaules"] = {s_: ((1 - m) * np.asarray(fr["epaules"][s_], float) + m * visees[s_]).tolist()
                             for s_ in fr["epaules"]}
            # coudes : ceux du rig, puis vers l'extérieur à l'armé haut (retour plus rapide que les épaules)
            mp = melange_epaules(i / FPS, temps, v["retour_poles"])
            fr["poles"] = {s_: ((1 - mp) * pl.POLE[s_] + mp * np.array([px if s_ == "Right" else -px, py, pz])).tolist()
                           for s_ in ("Right", "Left")}
    return frames, etats, temps, face


# Cette méthode permet de construire la voie dont la lame passe vraiment par la cible (trois passes, comme H1).
def voie_sur_cible(v, epaules=True):
    cible, gamma, t_frein = CIBLE.copy(), None, None
    for k in range(3):
        fr, et, tp, face = coup_lourd(v, cible, gamma, epaules and k == 2, t_frein)
        gamma = tp["gamma"]
        piste = {**COMMUN, "frames": fr, "regard": h1.regard_voie(tp)}
        frames = motion.build_frames_track(piste)
        deg = s2b.image_degats(frames, tp)
        pts = [pl.apply(frames[deg]["M"], pl.REP["Pointe"] * a) for a in np.linspace(0, 1, 60)]
        p = min(pts, key=lambda q: np.linalg.norm(q - CIBLE))
        cible = cible - face.dot(p - CIBLE) * face
        t_frein = deg / FPS
    tp["cible_corrigee"] = [round(float(x), 3) for x in cible]
    # contrôles de H1 : mêmes clés de temps
    tp["pointe_arriere_deg"] = 0.0
    tp["ecart_face_fin_suspension_deg"] = round(h1.ecart_face(np.array(fr[int(round(tp["suspension"][1] * FPS))]["R"])), 2)
    return fr, et, tp, face, piste, deg


COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": CIBLE.tolist(), "coudes_visibles": True}
PISTES, INFOS = {}, {}
if os.environ.get("H2_VOIES", "H2"):
    _fr, _et, _tp, _face, _piste, _deg = voie_sur_cible(VOIE, os.environ.get("H2_EPAULES", "1") == "1")
    INFOS["H2"] = {"etats": _et, "temps": _tp, "face": _face.tolist(), "image_degats": _deg,
                   "vues_sans_secousse": copy.deepcopy([f["vue"] for f in _fr]),
                   "secousse": sec.appliquer(_fr, SECOUSSE, _deg, FPS)}
    PISTES["LourdH2"] = _piste
