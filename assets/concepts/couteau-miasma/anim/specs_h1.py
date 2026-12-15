"""Étape H1 (#694) : coup lourd (clic droit) vertical, armé au-dessus de la tête, deux hauteurs d'armé (A, B).

Retours de l'utilisateur sur S2 bis (13/12) : ça ne monte pas assez haut (« limite au-dessus de la tête ») ; les bras
trop écartés ; un coup vertical doit avoir une épée verticale, prise en face du joueur (on ne voit que l'arête et l'œil
qui dépasse) ; on ne lève pas la tête, on regarde l'ennemi ; coup rapide et incisif.

Construction (principes de la reprise : pendule `specs_a7.simulate`, transport parallèle sans roulis sur l'axe de la
lame, vue dynamique, secousse B, épaules continues) :

- **mains dans le plan vertical de la visée** : toutes les clés des mains, de la montée à la fin de l'élan, sont ramenées
  dans le plan de la lame (perpendiculaire à sa face) qui passe par la cible (6 studs sur l'axe de visée). La face au
  sommet est presque l'axe x de la caméra : ce plan contient alors la caméra, la lame se voit sur l'arête, verticale à
  l'écran, et elle tombe sur le réticule ;
- **face tournée par la montée, pas par le poignet** : partir de la tenue R2 et pivoter la lame vers la verticale dans le
  plan de l'écran laisse la face à 45° de l'axe x (le tranchant regarderait de biais) ; aucun roulis n'est permis. La
  lame passe donc, mains au-dessus de la tête, en arrière (pointe vers l'arrière de `beta_arriere` degrés) : ce chemin
  tourne la face de lui-même (transport parallèle). `beta_arriere` est réglé tout seul (recherche sur la face en fin de
  suspension, avec une légère inclinaison de l'intention au sommet pour que la lame finisse dans le plan vertical) ;
  puis la lame revient à `beta_sommet` (A : 10° en arrière, B : dans le prolongement du corps) ;
- **bras** : pendant l'armé haut, épaules symétriques (les deux bras montent ensemble au centre, coudes visibles
  acceptés), mélangées progressivement avec la trajectoire continue des épaules de la tenue ;
- **impact** : la cible résiste pendant 0,12 s (amortissement dégressif, `specs_a7.FREIN`) : la lame ralentit en la
  traversant puis continue vers le sol ; hors de cette fenêtre, la décélération reste douce ;
- **vue** : tangage vers le haut de 2,5° au plus pendant l'armé (on regarde l'ennemi), plongée avec la chute ;
- **chute rapide** : poussée forte des bras (raideur `k_chute`, poids libre) vers un point au-delà de la cible, puis la
  raideur tombe : la lame continue vers le sol par son élan, les bras l'absorbent peu à peu, puis la resoulèvent.

Voies (ne diffèrent que par la hauteur de l'armé et le temps qu'il prend) :
- A : mains juste au-dessus de la tête ;
- B : bras presque tendus vers le haut, lame dans le prolongement du corps.
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

os.environ.setdefault("A10_CORRIGER", "0")
os.environ["S2_VOIES"] = ""
os.environ["S2B_VOIES"] = ""  # on n'emprunte que les fonctions de S2 bis, pas ses pistes
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_a8 as a8  # noqa: E402
import specs_s2 as s2  # noqa: E402
import specs_s2b as s2b  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS, S, R0, B0 = s2.FPS, s2.S, s2.R0, s2.B0
CIBLE = s2b.CIBLE
SECOUSSE = os.environ.get("H1_SECOUSSE", "B")
u = pl.unit
CENTRE, distance_reticule, regard_voie = s2.CENTRE, s2.distance_reticule, s2.regard_voie
uv_de, dans_plan, angle_vers_fil = s2b.uv_de, s2b.dans_plan, s2b.angle_vers_fil
H_REPOS = np.asarray(REST["H"], float)

# Positions des mains en studs dans l'espace de la caméra (x à droite, y en haut, z vers le joueur) ; caméra = les yeux.
COMMUNS = {
    "t_depart": 0.05, "suspension": 0.08, "elan": 0.14, "pose_bas": 0.16, "duree_releve": 1.0,
    "pivot_ecran": 0.0,  # part du pivot vers la verticale faite dans le plan de l'écran pendant la montée
    "k_arme": 6000.0, "k_chute": 5000.0, "lance": 35.0, "fin_elan": 95.0,
    # la cible absorbe une part de l'élan (résistance qui décroît jusqu'à 0 en 0,12 s), la lame continue
    "frein": 520.0, "duree_frein": 0.12,
    "h_monte": (0.25, -0.3, -3.0),  # mains qui montent devant soi, à hauteur des yeux
    # les mains plongent jusqu'en bas du cadre : la lame, en retard, fouette jusqu'au réticule
    "h_impact": (0.0, -2.0, -2.9), "h_chute": (0.0, -2.3, -3.0), "h_bas": (0.0, -2.45, -3.05),
    "h_bas2": (0.0, -2.5, -3.05), "h_releve": (1.6, -2.7, -3.25),
    "vue_sommet": (0.0, 2.5, 0.0), "vue_chute": (0.0, -7.0, 0.0), "vue_bas": (0.0, -9.0, 0.0),
}
VOIES = {
    "A": {**COMMUNS, "titre": "A : mains juste au-dessus de la tête",
          "h_haut": (0.0, 1.45, -1.6), "h_sommet": (0.0, 1.75, -1.55),
          # épaules de l'armé haut : symétriques, écartées pour ne couvrir qu'un quart de l'écran (rendu Studio du 13/12 :
          # épaules à ±0,6, bras sur 70 % de l'écran) ; les deux avant-bras montent ensemble vers
          # les mains (coudes dans le cadre, en bas)
          "epaules_arme": {"Right": (1.2, -1.0, -0.3), "Left": (-1.2, -1.0, -0.3)},
          "t_sommet": 0.66, "chute": 0.17, "beta_sommet": 10.0},
    "B": {**COMMUNS, "titre": "B : bras presque tendus vers le haut",
          "h_haut": (0.0, 2.0, -1.5), "h_sommet": (0.0, 2.6, -1.2),
          "epaules_arme": {"Right": (1.2, -0.5, -0.3), "Left": (-1.2, -0.5, -0.3)},
          "t_sommet": 0.74, "chute": 0.22, "beta_sommet": 0.0},
}


# Cette méthode permet de donner la direction de lame « pointe vers le haut, penchée en arrière de beta degrés » (vers le
# joueur), et inclinée de gamma degrés dans le plan de l'écran (vers la gauche), lorsqu'on écrit les clés de l'armé.
def haut(beta, gamma=0.0):
    b, g = math.radians(beta), math.radians(gamma)
    return np.array([-math.sin(g) * math.cos(b), math.cos(g) * math.cos(b), math.sin(b)])


# Cette méthode permet d'écrire une clé des mains (studs, espace caméra) au format (u, v, profondeur) de `specs_a7`,
# ramenée dans le plan de chute quand `face` est connue.
def cle(t, X, face, cible):
    return (t, *dans_plan(uv_de(np.asarray(X, float)), plan_vise(face), cible))


# Cette méthode permet de donner la normale du plan des mains : la face sans sa composante le long de l'axe de visée,
# pour que ce plan, qui passe par la cible, contienne aussi la caméra (lame verticale à l'écran, mains au centre).
def plan_vise(face):
    if face is None:
        return None
    n = np.asarray(face, float).copy()
    n[2] = 0.0
    return u(n)


# Cette méthode permet de construire les tables d'une voie (mains, intention, vue, temps). `face` : normale de la face en
# fin de suspension (None au premier passage) ; `d2` : direction réelle de la lame en fin de suspension (chute placée
# dans son plan) ; `cible` : point visé par le plan de chute (corrigé par `voie_sur_cible`) ; `reglage` : (pointe en
# arrière pendant l'armé, inclinaison de l'intention au sommet), réglés par `regler_arriere`.
def tables(v, reglage, face=None, d2=None, cible=CIBLE):
    beta_arriere, gamma = reglage
    t1 = v["t_sommet"]
    t2 = t1 + v["suspension"]
    t_imp = t2 + v["chute"]
    t3 = t_imp + v["elan"]
    t4 = t3 + v["pose_bas"]
    tf = t4 + v["duree_releve"]
    t_mi, t_haut = 0.45 * t1, 0.8 * t1
    mains = [(0.0, *uv_de(H_REPOS)), (0.12, *uv_de(H_REPOS + np.array([-0.15, 0.12, 0.05]))),
             cle(t_mi, v["h_monte"], None, cible), cle(t_haut, v["h_haut"], face, cible),
             cle(t1, v["h_sommet"], face, cible), cle(t2, v["h_sommet"], face, cible),
             cle(t_imp, v["h_impact"], face, cible), cle(t3, v["h_chute"], face, cible),
             cle(t4 - 0.06, v["h_bas"], face, cible), cle(t4, v["h_bas2"], face, cible),
             (t4 + 0.45 * (tf - t4), *uv_de(np.asarray(v["h_releve"], float))), (tf, *uv_de(H_REPOS))]
    w_mi = Slerp([0, 1], Rotation.from_matrix([np.eye(3), pl.rot_between(B0, haut(0.0))]))([v["pivot_ecran"]])
    d_mi = w_mi.apply(B0)[0]
    d_sus = haut(v["beta_sommet"], gamma)
    k = v["k_arme"]
    if d2 is None:  # premier temps : la suite n'est pas encore connue, la lame reste tenue au sommet
        chute, alpha = [(t2 + 0.06, d_sus, k, 1.0), (tf, d_sus, k, 1.0)], None
    else:
        H_imp = np.asarray(pos_cle(mains, t_imp), float)
        alpha = angle_vers_fil(d2, u(cible - H_imp), face)
        d_lance = s2.vers_fil(d2, face, alpha + v["lance"])  # les bras la poussent vers la cible et au-delà
        d_bas = s2.vers_fil(d2, face, alpha + v["fin_elan"])  # au bout de l'élan, pointe vers le sol devant soi
        chute = [
            (t2 + 0.03, d_lance, v["k_chute"], 0.0),  # relâchée et poussée : la gravité et les bras
            (t_imp, d_bas, 160.0, 0.0),  # passé la cible, les bras ne poussent plus : l'élan continue
            (t3, d_bas, 300.0, 0.3),  # les bras absorbent l'élan peu à peu, rien ne la freine net
            (t4, d_bas, 350.0, 0.6),
            (t4 + 0.55 * (tf - t4), B0, 650.0, 1.0),  # on la resoulève
            (tf, B0, 900.0, 1.0),
        ]
    intention = [
        (0.0, B0, 260.0, 1.0),
        (v["t_depart"], B0, 300.0, 1.0),  # la tenue part sans roulis ni à-coup
        (t_mi, d_mi, k, 1.0),  # la lame commence à se dresser dans le plan de l'écran en montant
        (t_haut, haut(beta_arriere), k, 1.0),  # mains au-dessus de la tête : la pointe passe en arrière
        (t1, d_sus, k, 1.0),  # puis revient à la hauteur du sommet
        (t2, d_sus, k, 1.0),  # suspension
    ] + chute
    vue = [(0.0, 0.0, 0.0, 0.0), (t1, *v["vue_sommet"]), (t2, *v["vue_sommet"]), (t_imp + 0.05, *v["vue_chute"]),
           (t3 + 0.1, *v["vue_bas"]), (t4 + 0.5 * (tf - t4), *[0.4 * x for x in v["vue_bas"]]), (tf, 0.0, 0.0, 0.0)]
    # chute : jusqu'à l'impact prévu ; élan : la lame continue vers le sol ; bas : les bras l'absorbent ; relevé
    temps = {"arme": [0.0, round(t1, 3)], "suspension": [round(t1, 3), round(t2, 3)],
             "chute": [round(t2, 3), round(t_imp, 3)], "elan": [round(t_imp, 3), round(t3, 3)],
             "bas": [round(t3, 3), round(t4, 3)], "releve": [round(t4, 3), round(tf, 3)]}
    return mains, intention, vue, temps, alpha


# Cette méthode permet de lire la position (espace caméra) d'une clé des mains à l'instant t exact d'une clé.
def pos_cle(mains, t):
    k = next(m for m in mains if abs(m[0] - t) < 1e-9)
    return s2b.pos(*k[1:])


# Cette méthode permet de simuler le premier temps (armé et suspension) et de rendre l'orientation de la lame en fin de
# suspension (transport parallèle depuis R2), la simulation et l'image de fin de suspension.
def premier_temps(v, reglage, face, cible=CIBLE):
    mains, intention, vue, temps, _ = tables(v, reglage, face, cible=cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    a7.T_FIN = temps["suspension"][1] + 0.05  # seul l'armé sert : on ne simule pas la suite
    sim1 = a7.simulate(0.0, B0)
    a7.T_FIN = mains[-1][0]
    i2 = int(round(temps["suspension"][1] * FPS))
    R = R0
    for i in range(1, i2 + 1):
        R = a8.transporter(R, sim1[min(int(round(i / FPS * a7.HZ)), len(sim1) - 1)][1])
    return R, sim1, i2


# Cette méthode permet de mesurer l'écart (degrés) entre la face en fin de suspension et l'axe x de la caméra, signé
# autour de la lame, lorsqu'on règle le passage en arrière de la pointe.
def ecart_face(R):
    d, z = -R[:, 1], R[:, 2]
    x = u(np.array([1.0, 0.0, 0.0]) - d * d[0])
    return math.degrees(math.atan2(np.cross(x, z).dot(d), x.dot(z)))


# Cette méthode permet de mesurer les deux écarts de la face en fin de suspension à l'axe x de la caméra (degrés) :
# rotation autour de la lame, et pente le long de l'axe de visée (qui écarterait le plan de chute de la caméra).
def ecarts(v, reglage, face, cible):
    R = premier_temps(v, reglage, face, cible)[0]
    return np.array([ecart_face(R), math.degrees(math.asin(np.clip(R[2, 2], -1, 1)))])


# Cette méthode permet de régler (pointe en arrière pendant l'armé, inclinaison de l'intention au sommet) lorsqu'on veut
# une face en fin de suspension sur l'axe x de la caméra : Newton à deux variables, dérivées par différences finies.
def regler_arriere(v, face, cible, depart=(62.0, 0.0)):
    x = np.array(depart, float)
    e = ecarts(v, x, face, cible)
    for _ in range(5):
        if np.abs(e).max() < 0.3:
            break
        J = np.column_stack([(ecarts(v, x + dx, face, cible) - e) / dx.sum() for dx in (np.array([2.0, 0.0]), np.array([0.0, 2.0]))])
        x = x - np.linalg.lstsq(J, e, rcond=None)[0]
        x = np.array([min(110.0, max(20.0, x[0])), min(20.0, max(-20.0, x[1]))])
        e = ecarts(v, x, face, cible)
    return tuple(float(a) for a in x), e


# Cette méthode permet de donner la part (0 → 1) des épaules de l'armé haut à l'instant t : elles se rapprochent en
# montant (deux bras qui montent ensemble au centre), puis reviennent à celles de la tenue pendant la chute et l'élan.
def melange_epaules(t, temps):
    t0, t1 = 0.15, 0.8 * temps["arme"][1]
    t2, t3 = temps["suspension"][1], temps["elan"][1]
    a = 0.0 if t <= t0 else 1.0 if t <= t2 and t >= t1 else (t - t0) / (t1 - t0) if t < t1 else max(0.0, 1 - (t - t2) / (t3 - t2))
    return a * a * (3 - 2 * a)


# Cette méthode permet de construire les images d'une voie (vue dynamique, sans secousse) : armé réglé, deux passes pour
# ramener les mains dans le plan de chute, puis la chute dans le plan réel, transport parallèle, face ramenée vers la
# tenue au relevé, épaules continues (symétriques pendant l'armé haut).
def coup_lourd(v, cible=CIBLE, beta=None, epaules=True, t_frein=None):
    face = None
    if beta is None:  # premier passage : réglage de la pointe en arrière, mains d'abord hors du plan puis dans le plan
        beta, _ = regler_arriere(v, None, cible)
        face = premier_temps(v, beta, None, cible)[0][:, 2].copy()
        beta, _ = regler_arriere(v, face, cible, beta)
    for _ in range(2):
        R2, sim1, i2 = premier_temps(v, beta, face, cible)
        face = R2[:, 2].copy()
    R2, sim1, i2 = premier_temps(v, beta, face, cible)
    ecart = ecart_face(R2)
    mains, intention, vue, temps, alpha = tables(v, beta, face, -R2[:, 1], cible)
    a7.MAINS[:], a7.INTENTION[:], a7.VUE[:] = mains, intention, vue
    f, _, _ = a7.trajet_mains()
    t_frein = temps["chute"][1] if t_frein is None else t_frein  # dégâts : prévus au premier passage, puis mesurés
    a7.FREIN[:] = [(t_frein, t_frein + v["duree_frein"], v["frein"])]
    sim2 = a7.simulate(i2 / FPS, -R2[:, 1], sim1[min(int(round(i2 / FPS * a7.HZ)), len(sim1) - 1)][2])
    a7.FREIN[:] = []
    temps["frein"] = [round(t_frein, 3), round(t_frein + v["duree_frein"], 3)]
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
        dH = H - H_REPOS
        ep = {s_: (pl.SHOULDER[s_] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])) for s_ in ("Right", "Left")}
        m = melange_epaules(t, temps)
        ep = {s_: ((1 - m) * ep[s_] + m * np.asarray(v["epaules_arme"][s_], float)).tolist() for s_ in ep}
        yaw, pitch, roll = a7.vue(t)
        frames.append({"H": list(H), "R": R.tolist(), "vue": [yaw, roll, pitch], "epaules": ep})  # ordre de motion
        etats.append({"t": t, "d": d.tolist(), "w": w.tolist()})
    temps["angle_chute_vers_cible_deg"] = round(alpha, 1)
    temps["reglage"] = list(beta)
    temps["pointe_arriere_deg"] = round(beta[0], 1)
    temps["inclinaison_intention_sommet_deg"] = round(beta[1], 2)
    temps["ecart_face_fin_suspension_deg"] = round(ecart, 2)
    temps["face_le_long_de_la_visee_deg"] = round(math.degrees(math.asin(np.clip(face[2], -1, 1))), 2)
    if epaules:
        frames = a10.epaules_continues(frames)
        # armé haut : la recherche des épaules refuse tout coude dans le cadre et écarte alors un bras hors champ ; ici
        # les deux bras levés doivent se voir ensemble : on revient aux épaules symétriques de l'armé (coudes visibles
        # acceptés), par le même mélange progressif
        for i, fr in enumerate(frames):
            m = melange_epaules(i / FPS, temps)
            fr["epaules"] = {s_: ((1 - m) * np.asarray(fr["epaules"][s_], float)
                                  + m * np.asarray(v["epaules_arme"][s_], float)).tolist() for s_ in fr["epaules"]}
    return frames, etats, temps, face


# Cette méthode permet de construire une voie dont la lame passe vraiment par la cible (trois passes, comme S2 bis) :
# l'écart du point de la lame le plus proche de la cible, le long de la normale de la face, décale le point visé ;
# réglage de la pointe en arrière au premier passage seulement, épaules calculées au dernier.
def voie_sur_cible(v, epaules=True):
    cible, beta, t_frein = CIBLE.copy(), None, None
    for k in range(3):
        fr, et, tp, face = coup_lourd(v, cible, beta, epaules and k == 2, t_frein)
        beta = tuple(tp["reglage"])
        piste = {**COMMUN, "frames": fr, "regard": regard_voie(tp)}
        frames = motion.build_frames_track(piste)
        deg = s2b.image_degats(frames, tp)
        pts = [pl.apply(frames[deg]["M"], pl.REP["Pointe"] * a) for a in np.linspace(0, 1, 60)]
        p = min(pts, key=lambda q: np.linalg.norm(q - CIBLE))
        cible = cible - face.dot(p - CIBLE) * face
        t_frein = deg / FPS
    tp["cible_corrigee"] = [round(float(x), 3) for x in cible]
    return fr, et, tp, face, piste, deg


COMMUN = {"scale": S, "grips": a7.GRIPS, "vue_camera": True, "cible": CIBLE.tolist(), "coudes_visibles": True}
PISTES, INFOS = {}, {}
for _nom in filter(None, os.environ.get("H1_VOIES", "A,B").split(",")):
    _fr, _et, _tp, _face, _piste, _deg = voie_sur_cible(VOIES[_nom], os.environ.get("H1_EPAULES", "1") == "1")
    INFOS[_nom] = {"etats": _et, "temps": _tp, "face": _face.tolist(), "image_degats": _deg,
                   "vues_sans_secousse": copy.deepcopy([f["vue"] for f in _fr]),
                   "secousse": sec.appliquer(_fr, SECOUSSE, _deg, FPS)}
    PISTES["Lourd" + _nom] = _piste
