# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Étape E1 (#694) : brouillons de l'Idle (boucle) et de l'Equip (sortie de l'arme) de MIASMA, sur la tenue R2.

Demande (15/12) : « Idle, je pense que c'est classique, petit mouvement des bras et peut-être mouvement de l'œil pour
garder un peu la cohérence. Et pour l'Equip, je te laisse choisir. » Décisions du relecteur : brief
`worktrees/.briefs/feature-694-miasma-idle-equip.md`.

Idle (8 s, boucle sans couture, deux respirations inégales) :
- les mains respirent (montée et descente à peine, sans mouvement vers la caméra), courbe périodique (spline cubique
  périodique : position, vitesse et accélération égales au raccord) ;
- la lame est le pendule de `specs_a7` accroché aux mains : le poignet tient la direction de R2 et porte une part du
  poids qui suit la respiration (plus à l'inspiration), avec un relâchement court en fin d'expiration ; la pointe
  traîne derrière les mains, s'affaisse un peu, puis est reprise. Simulée sur trois boucles, la dernière est gardée
  (régime établi), puis recalée pour que la première image soit R2 exactement ;
- la lame est orientée par la rotation minimale depuis R2 (aucun roulis sur son axe) ;
- pupille : regarde le joueur, recalculée à chaque image ; deux coups d'œil (saccades de 3 images, tenue, retour par
  saccade) et des micro-saccades (une image) ;
- A discrète, B marquée (amplitude des bras doublée), même pupille.

Equip (≤ 1,5 s, R2 atteinte entre 0,9 et 1,2 s, puis tassement court, dernière image = R2) :
- A « Soulevée » : l'arme entre par le bas droit, lame pendue ; les mains montent d'abord, avec effort, le poignet
  relève la lame en retard ; elle dépasse un peu R2, puis se pose ;
- B « Tombée de l'épaule » : l'arme portée sur l'épaule droite (hors champ) bascule vers l'avant par son poids, entre
  par le haut droit, les mains la reçoivent, elle descend sous R2, on la resoulève ; la vue plonge un peu (1,5°) à la
  réception ;
- l'œil dort (pupille détournée, fixe dans l'arme) pendant la sortie, puis trouve le joueur d'un coup à l'arrivée en R2.

Usage (dossier anim) : uv run specs_ie1.py <dossier_sortie>  → poses.json (toutes les pistes), rapport.json
"""

import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import CubicSpline, PchipInterpolator
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import specs_i1 as s1  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS, HZ = 30, 240
S = s1.S
H_R2, R_R2, B_R2, EP_R2 = s1.H_R2, s1.R_R2, s1.B_R2, s1.EP_R2
GRIPS = {"Right": np.array(REST["grip_Right"], float), "Left": np.array(REST["grip_Left"], float)}
GM = (pl.GRIP["Right"] + pl.GRIP["Left"]) / 2
G, M_LAME, L_CM = s1.G, s1.M_LAME, s1.L_CM
I_PIVOT, AMORT, ZETA = s1.I_PIVOT, s1.AMORT, s1.ZETA
unit, lisse, tourne = s1.unit, s1.lisse, s1.tourne
SUIVI_EPAULES = 0.2  # les épaules suivent une part du déplacement des mains (comme A10)
ECRAN_H = 720  # hauteur d'écran des mesures en pixels (1280×720)


# --------------------------------------------------------------------------------------------------------------------
# Outils communs


# Cette méthode permet de simuler la lame (pendule 3D accroché aux mains, comme specs_a7.simulate) lorsque les mains,
# l'intention du poignet et la vue sont données par des fonctions du temps ; renvoie (d, ω) à chaque image.
def simuler(acc_mains, intention, vue, duree, d0, w0=None):
    d = unit(d0)
    w = np.zeros(3) if w0 is None else np.asarray(w0, float)

    # Cette méthode permet de calculer les dérivées (d', ω') à l'instant t.
    def deriv(t, d, w):
        d = unit(d)
        yaw, roll, pitch = vue(t)
        Vr = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
        g = Vr.T @ np.array([0.0, -G, 0.0])
        tau = M_LAME * L_CM * np.cross(d, g - acc_mains(t))
        tgt, k, comp, *z = intention(t)
        zeta = z[0] if z else ZETA
        tau -= comp * M_LAME * L_CM * np.cross(tgt, g)
        axis = np.cross(d, tgt)
        s = np.linalg.norm(axis)
        if s > 1e-9:
            tau += k * math.atan2(s, d.dot(tgt)) * axis / s
        tau -= (AMORT + 2 * zeta * math.sqrt(k * I_PIVOT)) * w
        wd = tau / I_PIVOT
        wd -= d * d.dot(wd)
        return np.cross(w, d), wd

    dt = 1 / HZ
    n = int(round(duree * FPS)) + 1
    out = []
    for i in range(int(round(duree * HZ)) + 1):
        t = i * dt
        if i % (HZ // FPS) == 0 and len(out) < n:
            out.append((d.copy(), w.copy()))
        k1 = deriv(t, d, w)
        k2 = deriv(t + dt / 2, d + dt / 2 * k1[0], w + dt / 2 * k1[1])
        k3 = deriv(t + dt / 2, d + dt / 2 * k2[0], w + dt / 2 * k2[1])
        k4 = deriv(t + dt, d + dt * k3[0], w + dt * k3[1])
        d = unit(d + dt / 6 * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0]))
        w = w + dt / 6 * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1])
        w -= d * d.dot(w)
    return out


# Cette méthode permet de lire une intention continue (t, direction, raideur, part du poids tenue, amortissement) :
# directions en PCHIP sur les vecteurs (renormalisées), valeurs en PCHIP ; la cible du poignet glisse sans s'arrêter à
# chaque clé (une interpolation lissée clé par clé ferait caler la lame à chaque clé).
def lire_intention(cles):
    ts = [k[0] for k in cles]
    fd = PchipInterpolator(ts, np.array([unit(k[1]) for k in cles]), axis=0)
    fs = PchipInterpolator(ts, np.array([[k[2], k[3], k[4]] for k in cles]), axis=0)
    return lambda t: (unit(fd(min(max(t, ts[0]), ts[-1]))), *fs(min(max(t, ts[0]), ts[-1])))


# Cette méthode permet d'orienter l'arme pour une direction de lame : rotation minimale depuis R2 (aucun roulis sur
# l'axe de la lame ; R2 exacte quand la direction est celle de R2), pour les petits écarts de l'Idle.
def orienter(d):
    return pl.rot_between(B_R2, d) @ R_R2


# Cette méthode permet d'orienter l'arme le long d'une suite de directions par transport parallèle remonté depuis la
# dernière image (R2) : d'une image à l'autre, rotation minimale (axe perpendiculaire à la lame), donc aucun roulis de
# la lame sur son axe ; la dernière image est R2 exacte.
def transporter_depuis_fin(dirs):
    Rs = [None] * len(dirs)
    Rs[-1] = R_R2.copy()
    for i in range(len(dirs) - 2, -1, -1):
        Rs[i] = pl.rot_between(dirs[i + 1], dirs[i]) @ Rs[i + 1]
    return Rs


# Cette méthode permet de résoudre les bras d'une image sur des épaules données (épaules de R2 plus une part du
# déplacement des mains), comme la tenue validée ; renvoie les bras et leurs défauts.
def bras_simples(M, H, suivi=SUIVI_EPAULES):
    dH = np.asarray(H, float) - H_R2
    arms, defauts = {}, []
    for side in ("Right", "Left"):
        sh = EP_R2[side] + suivi * np.array([dH[0], dH[1], 0.0])
        arms[side] = pl.solve_arm(side, pl.apply(M, GRIPS[side]), sh, pl.POLE[side])
        defauts += pl.check_arm(arms[side])
    return arms, defauts


# Cette méthode permet de donner la direction du regard (espace caméra) décalée de `deg` degrés depuis la direction du
# joueur, vers la direction `vers` (plan joueur / vers), lorsqu'on écrit un coup d'œil.
def decaler_regard(cam, vers, deg):
    vers = unit(vers)
    perp = vers - cam * cam.dot(vers)
    if np.linalg.norm(perp) < 1e-9 or deg == 0:
        return cam
    perp = unit(perp)
    a = math.radians(deg)
    return unit(math.cos(a) * cam + math.sin(a) * perp)


# Cette méthode permet de mesurer l'angle (degrés) entre le regard réel de la pupille et la direction du joueur.
def angle_joueur(R, P, eye):
    gaze = R @ P @ pl.IRIS_MODEL
    return math.degrees(math.acos(np.clip(gaze.dot(unit(-eye)), -1, 1)))


# Cette méthode permet d'assembler une image au format de motion.to_json (matrice de l'arme, bras, pupille, vue).
def image(t, H, R, arms, P, vue=(0.0, 0.0, 0.0)):
    M = s1.matrice(H, R)
    yaw, roll, pitch = vue
    V = np.eye(4)
    V[:3, :3] = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
    return {"t": t, "M": M, "R": R, "H": np.asarray(H, float), "vue": V, "arms": arms, "pupil": P, "asked": 0.0}


# --------------------------------------------------------------------------------------------------------------------
# Idle

T_IDLE = 8.0
N_IDLE = int(round(T_IDLE * FPS))  # 240 intervalles : image 240 = image 0
# respiration des mains (t, niveau normalisé) : deux respirations inégales (4,1 s puis 3,9 s), inspiration plus rapide
# que l'expiration ; niveau 0 = R2, à t = 0 les mains montent
RESPIRATION = [(0.0, 0.0), (0.8, 0.52), (1.55, 0.93), (2.0, 1.0), (2.9, 0.42), (3.55, -0.42), (4.1, -0.62),
               (4.75, -0.2), (5.5, 0.55), (6.0, 0.78), (6.9, 0.2), (7.45, -0.38), (7.8, -0.3), (8.0, 0.0)]
DIR_RESP = unit([0.12, 1.0, 0.0])  # les mains montent (un rien vers la droite), jamais vers la caméra
# amplitude des mains (studs au niveau 1) et part du poids portée en plus par le poignet (au niveau 1) ; A discrète,
# B marquée (le double)
AMPLITUDES = {"A": (0.0096, 0.0036), "B": (0.0192, 0.0072)}
# relâchements du poignet en fin d'expiration (t, durée, part du poids lâchée au niveau A) : la pointe s'affaisse,
# puis est reprise
RELACHES = [(3.35, 0.75, 0.006), (7.15, 0.6, 0.0048)]
K_IDLE = 900.0  # raideur du poignet de la tenue (specs_i3 : R2 à 900)
RECALAGE_S = 1.2  # demi-largeur de la cloche qui ramène la lame exactement sur R2 à t = 0

# pupille de l'Idle : coups d'œil (début, durée tenue, direction, degrés demandés) et micro-saccades (t, direction,
# degrés), directions nommées résolues image par image (« reticule » : vers le point visé au loin ; « face » : vers la
# normale de la face ; « bas » : vers les mains ; « cote », « cote2 » : de part et d'autre, le long du bord du débattement)
COUPS_OEIL = [(2.3, 0.6, "reticule", 35.0), (6.1, 0.45, "bas", 36.0)]
MICRO = [(0.9, "cote", 3.0), (1.45, "cote", 0.0), (4.55, "bas", 3.5), (5.05, "cote2", 2.5), (5.4, "cote2", 0.0),
         (7.35, "reticule", 4.0), (7.62, "cote", 0.0)]
SACCADE_ALLER = [0.0, 0.55, 0.92, 1.0]  # part du chemin à chaque image : 3 images, départ vif, sans courbe douce
SACCADE_RETOUR = [1.0, 0.42, 0.07, 0.0]


# Cette méthode permet de construire la courbe périodique de respiration (niveau normalisé et sa dérivée seconde).
def respiration():
    ts = [k[0] for k in RESPIRATION]
    ys = [k[1] for k in RESPIRATION]
    f = CubicSpline(ts, ys, bc_type="periodic")
    return f


# Cette méthode permet de calculer la part du poids lâchée par le poignet à l'instant t (relâchements en cloche).
def relache(t, echelle):
    tot = 0.0
    for t0, dur, c in RELACHES:
        x = ((t - t0) % T_IDLE) / dur
        if x < 1:
            tot += c * echelle * math.sin(math.pi * x) ** 2
    return tot


# Cette méthode permet de calculer la direction voulue du regard pendant l'Idle (espace caméra) à l'instant t : le
# joueur, plus les coups d'œil (saccades de 3 images) et les micro-saccades (une image), toutes recalculées à chaque image.
def regard_idle(t, R, eye):
    cam = unit(-eye)
    i = int(round(t * FPS))
    dirs = {"face": R[:, 2], "reticule": unit(np.array([0.0, 0.0, -40.0]) - eye),
            "bas": unit(np.array([0.0, -1.0, 0.15])), "cote": unit(np.cross(cam, R[:, 2])),
            "cote2": -unit(np.cross(cam, R[:, 2]))}
    # micro-saccades : décalage en escalier (dernier saut passé), sauté d'une image à l'autre
    micro = cam
    for tm, nom, deg in MICRO:
        if i >= int(round(tm * FPS)):
            micro = decaler_regard(cam, dirs[nom], deg)
    for t0, tenue, nom, deg in COUPS_OEIL:
        i0, i1 = int(round(t0 * FPS)), int(round((t0 + tenue) * FPS))
        cible = decaler_regard(cam, dirs[nom], deg)
        if i0 <= i < i1 + len(SACCADE_RETOUR):
            if i < i0 + len(SACCADE_ALLER):
                a = SACCADE_ALLER[i - i0]
            elif i < i1:
                a = 1.0
            else:
                a = SACCADE_RETOUR[i - i1]
            return unit((1 - a) * micro + a * cible) if a < 1 else cible
    return micro


# Cette méthode permet de construire l'Idle d'une variante : mains qui respirent, lame simulée (régime établi sur trois
# boucles), recalage sur R2 à t = 0, bras sur les épaules de R2, pupille ; renvoie les images et les mesures internes.
def idle(var):
    amp, porte = AMPLITUDES[var]
    f = respiration()
    d2 = f.derivative(2)
    ech = porte / AMPLITUDES["A"][1]

    # Cette méthode permet de donner l'accélération des mains (espace caméra) à l'instant t.
    def acc(t):
        return DIR_RESP * amp * float(d2(t % T_IDLE))

    # Cette méthode permet de donner l'intention du poignet à l'instant t : direction de R2, part du poids qui suit la
    # respiration, relâchements en fin d'expiration.
    def inten(t):
        return B_R2, K_IDLE, 1.0 + porte * float(f(t % T_IDLE)) - relache(t, ech)

    sim = simuler(acc, inten, lambda t: (0.0, 0.0, 0.0), 3 * T_IDLE, B_R2)
    boucle = sim[2 * N_IDLE: 3 * N_IDLE + 1]
    raccord = float(np.degrees(np.arccos(np.clip(boucle[0][0].dot(boucle[-1][0]), -1, 1))))
    # recalage : rotation qui ramène la lame de t = 0 sur R2, appliquée en cloche périodique autour de t = 0
    v0 = Rotation.from_matrix(pl.rot_between(boucle[0][0], B_R2)).as_rotvec()
    frames, dirs = [], []
    for i in range(N_IDLE + 1):
        t = i / FPS
        x = min(t, T_IDLE - t) / RECALAGE_S
        w = math.cos(math.pi * x / 2) ** 2 if x < 1 else 0.0
        d = Rotation.from_rotvec(v0 * w).apply(boucle[i][0])
        dirs.append(d)
    dirs[-1] = dirs[0] = B_R2.copy()
    for i, d in enumerate(dirs):
        t = i / FPS
        H = H_R2 + DIR_RESP * amp * float(f(t % T_IDLE))
        if i in (0, N_IDLE):
            H = H_R2.copy()
        R = R_R2.copy() if i in (0, N_IDLE) else orienter(d)
        M = s1.matrice(H, R)
        arms, defauts = bras_simples(M, H)
        eye = pl.apply(M, s1.OEIL)
        piv = pl.apply(M, pl.REP["PivotOeil"])
        P, asked = motion.pupil_toward(R, piv, regard_idle(t, R, eye))
        fr = image(t, H, R, arms, P)
        fr["asked"], fr["defauts"] = asked, defauts
        frames.append(fr)
    return frames, {"raccord_simulation_deg": round(raccord, 5)}


# --------------------------------------------------------------------------------------------------------------------
# Equip

# regard « endormi » : direction fixe dans le repère de l'arme, de la normale de la face vers la pointe (le bas de la
# lame) et vers le dos ; résolu une fois par motion.pupil_toward à R2 puis gardé tel quel (immobile par rapport à la lame)
REVEIL = [0.0, 0.5, 0.9, 1.06, 1.0]  # réveil : 3 images jusqu'au joueur, un infime dépassement, puis posé
SOUS_B = float(os.environ.get("IE1_SOUS_B", 20.0))  # B : la lame est reçue tant de degrés sous R2
PLONGE_B = float(os.environ.get("IE1_PLONGE_B", 1.5))  # B : la vue plonge de tant de degrés à la réception
# tassement commun après l'arrivée en R2 : le poignet se détend (raideur de la tenue), lâche un rien du poids puis le
# reprend ; les mains s'affaissent de 0,022 stud en même temps (clés des mains)
TASSEMENT = [(1.06, B_R2, 1500.0, 1.0, 0.7), (1.13, B_R2, 1500.0, 0.97, 0.7), (1.27, B_R2, 1500.0, 1.0, 0.7),
             (1.40, B_R2, 1500.0, 1.0, 0.7)]


# Cette méthode permet de glisser d'une direction à une autre (interpolation sphérique, au-delà de 1 pour dépasser).
def glisser(a, b, s):
    a, b = unit(a), unit(b)
    ang = math.acos(np.clip(a.dot(b), -1, 1))
    axe = unit(np.cross(a, b))
    return Rotation.from_rotvec(axe * ang * s).apply(a)


# Cette méthode permet de choisir le regard endormi (repère de l'arme, au bord du débattement de 35°, côté pointe de la
# lame) qui reste le plus loin du joueur sur les images où l'œil est à l'écran avant l'arrivée en R2.
def regard_endormi(Rs, Ms, i_arr):
    best = None
    for phi in range(0, 360, 5):
        a = math.radians(pl.PUPIL_MAX - 0.5)
        g = np.array([math.sin(a) * math.cos(math.radians(phi)), math.sin(a) * math.sin(math.radians(phi)), math.cos(a)])
        if g[1] > -0.1:  # vers la pointe (-Y) : « vers le bas ou vers la lame »
            continue
        angs = []
        for R, M in zip(Rs[:i_arr], Ms[:i_arr]):
            eye = pl.apply(M, s1.OEIL)
            if pl.project(eye)[2]:
                angs.append(math.degrees(math.acos(np.clip((R @ g).dot(unit(-eye)), -1, 1))))
        m = min(angs) if angs else 180.0
        if best is None or m > best[0]:
            best = (m, g, phi)
    return best


# Cette méthode permet de donner les clés des mains, de l'intention et de la vue de la variante A « Soulevée ».
def cles_A():
    bas = unit([-0.18, -1.0, -0.12])  # lame pendue sous les mains, un peu vers la gauche et le fond
    mains = [(0.00, [0.55, -4.6, 0.10]), (0.14, [0.42, -2.9, 0.06]), (0.35, [0.12, -0.7, 0.0]),
             (0.53, [0.0, 0.04, 0.0]), (0.65, [0.0, 0.03, 0.0]), (0.79, [0.0, -0.03, 0.0]), (0.93, [0.0, 0.0, 0.0]),
             (1.00, [0.0, 0.0, 0.0]), (1.13, [0.0, -0.022, 0.0]), (1.28, [0.0, 0.004, 0.0]), (1.40, [0.0, 0.0, 0.0])]
    # (t, direction visée, raideur, part du poids tenue, amortissement du poignet) : la lame pend tant que les mains
    # montent, puis le poignet la relève par la gauche (cible arrêtée sur R2 à 0,43 s, raideur 4000, amortissement 0,72,
    # réglés par grille) ; elle dépasse R2 par son élan (≈ 4°), puis se pose
    inten = [(0.00, bas, 120.0, 0.0, 0.65), (0.07, bas, 120.0, 0.0, 0.65), (0.11, glisser(bas, B_R2, 0.08), 2800.0, 0.7, 0.72),
             (0.27, glisser(bas, B_R2, 0.6), 4000.0, 1.0, 0.72), (0.43, B_R2, 4000.0, 1.0, 0.72),
             (1.00, B_R2, 4000.0, 1.0, 0.72)] + TASSEMENT
    vue = [(0.0, 0.0, 0.0, 0.0), (1.40, 0.0, 0.0, 0.0)]
    return {"titre": "A : soulevée (entre par le bas droit)", "mains": mains, "intention": inten, "vue": vue,
            "d0": bas, "duree": 1.40}


# Cette méthode permet de donner les clés des mains, de l'intention et de la vue de la variante B « Tombée de l'épaule ».
def cles_B():
    epaule = unit([0.3, 0.6, 0.75])  # lame sur l'épaule droite : vers le haut et l'arrière (derrière la caméra)
    dessus = unit([0.05, 1.0, -0.15])  # les poignets la font passer par-dessus, presque verticale, un peu vers l'avant
    sous = unit(s1.tourne(B_R2, [0.0, 0.0, 1.0], SOUS_B))  # sous R2 (pointe plus basse), où les mains la reçoivent
    # départ hors champ à droite, à la profondeur de la tenue (essai à 1,6 stud de la caméra : le dos de la lame couvrait
    # un tiers de l'écran en passant par-dessus) ; la bascule se fait hors cadre, la lame entre déjà tombante
    mains = [(0.00, [3.2, 2.2, 0.3]), (0.12, [2.4, 1.6, 0.2]), (0.26, [1.0, 0.6, 0.1]), (0.40, [0.08, -0.15, 0.03]),
             (0.50, [0.0, -0.36, 0.0]), (0.60, [0.0, -0.3, 0.0]), (0.76, [0.0, -0.06, 0.0]), (0.88, [0.0, 0.0, 0.0]),
             (1.00, [0.0, 0.0, 0.0]), (1.13, [0.0, -0.022, 0.0]), (1.28, [0.0, 0.004, 0.0]), (1.40, [0.0, 0.0, 0.0])]
    # les poignets la jettent au-delà de la verticale (cible à 75 % du chemin vers R2 à 0,08 s), puis la lâchent : elle
    # tombe par son poids, passe R2, et les mains la reçoivent sous R2 (0,40 s) avant de la resoulever (réglés par grille)
    inten = [(0.00, epaule, 2500.0, 1.0, 0.8), (0.08, glisser(dessus, B_R2, 0.75), 3000.0, 1.0, 0.8),
             (0.14, glisser(dessus, B_R2, 1.0), 250.0, 0.3, 0.5), (0.22, glisser(dessus, B_R2, 0.9), 40.0, 0.0, 0.3),
             (0.36, sous, 60.0, 0.1, 0.4), (0.40, sous, 1800.0, 0.7, 0.8), (0.50, sous, 3000.0, 1.0, 0.85),
             (0.58, B_R2, 4000.0, 1.0, 0.78), (1.00, B_R2, 4000.0, 1.0, 0.78)] + TASSEMENT
    vue = [(0.0, 0.0, 0.0, 0.0), (0.38, 0.0, 0.0, 0.0), (0.50, 0.0, 0.0, -PLONGE_B), (0.90, 0.0, 0.0, 0.0),
           (1.40, 0.0, 0.0, 0.0)]
    return {"titre": "B : tombée de l'épaule (entre par le haut droit)", "mains": mains, "intention": inten,
            "vue": vue, "d0": epaule, "duree": 1.40}


EQUIPS = {"A": cles_A, "B": cles_B}


# Cette méthode permet de lire la vue d'une variante d'Equip (lacet, roulis, tangage : ordre de motion) à l'instant t.
def vue_equip(cles, t):
    return [s1.table(cles, t, j) for j in (1, 2, 3)]


# Cette méthode permet de construire l'Equip d'une variante : mains (PCHIP), lame simulée, raccord exact sur R2 en fin
# de piste (vitesses nulles), bras (chemin continu de specs_i1), pupille endormie puis réveil à l'arrivée en R2.
def equip(var):
    c = EQUIPS[var]()
    ts = [k[0] for k in c["mains"]]
    f = PchipInterpolator(ts, np.array([H_R2 + np.asarray(k[1], float) for k in c["mains"]]), axis=0)
    acc = f.derivative(2)
    duree = c["duree"]
    inten = lire_intention(c["intention"])
    sim = simuler(lambda t: acc(min(t, duree)), inten, lambda t: vue_equip(c["vue"], t), duree, c["d0"])
    n = len(sim)
    dirs = [d.copy() for d, _ in sim]
    Hs = [f(i / FPS) for i in range(n)]
    # raccord : fondu lissé de la direction et des mains vers R2 sur les dernières images (la dernière est R2, vitesse
    # nulle), puis orientation par transport depuis la fin (aucun roulis)
    k_fin = 9
    for k in range(k_fin):
        i = n - 1 - k
        w = lisse(1 - k / k_fin)
        dirs[i] = glisser(dirs[i], B_R2, w) if np.linalg.norm(np.cross(dirs[i], B_R2)) > 1e-9 else B_R2.copy()
        Hs[i] = Hs[i] + (H_R2 - Hs[i]) * w
    dirs[-1], Hs[-1] = B_R2.copy(), H_R2.copy()
    Rs = transporter_depuis_fin(dirs)
    poses = [{"t": i / FPS, "H": Hs[i], "R": Rs[i]} for i in range(n)]
    Ms = [s1.matrice(p["H"], p["R"]) for p in poses]
    # bras : chemin continu des épaules (Viterbi de specs_i1, R2 imposée à la dernière image)
    droits = [pl.apply(M, GRIPS["Right"]) for M in Ms]
    gauches = [pl.apply(M, GRIPS["Left"]) for M in Ms]
    arms, _ = s1.bras({"Right": droits, "Left": gauches}, [p["H"] for p in poses])
    # arrivée en R2 : première image à partir de laquelle l'arme reste à 0,05 stud et 1° de R2
    ok = [np.linalg.norm(p["H"] - H_R2) <= 0.05 and math.degrees(
        Rotation.from_matrix(R_R2.T @ p["R"]).magnitude()) <= 1.0 for p in poses]
    i_arr = next(i for i in range(n) if all(ok[i:]))
    # pupille : endormie (fixe dans l'arme), réveil en 3 images à l'arrivée
    Rv = Rotation.from_matrix
    dort_min, g_dort, phi_dort = regard_endormi(Rs, Ms, i_arr)
    P_dort, _ = motion.pupil_toward(R_R2, None, R_R2 @ g_dort)
    frames = []
    for i, p in enumerate(poses):
        t, R, M = p["t"], p["R"], Ms[i]
        eye = pl.apply(M, s1.OEIL)
        piv = pl.apply(M, pl.REP["PivotOeil"])
        P_cam, asked = motion.pupil_toward(R, piv, unit(-eye))
        k = i - i_arr
        if k < 0:
            P = P_dort
        elif k < len(REVEIL):
            a = REVEIL[k]
            rel = (Rv(P_dort).inv() * Rv(P_cam)).as_rotvec()
            P = (Rv(P_dort) * Rotation.from_rotvec(rel * a)).as_matrix()
        else:
            P = P_cam
        a = {"Right": arms["Right"][i], "Left": arms["Left"][i]}
        fr = image(t, p["H"], R, a, P, vue_equip(c["vue"], t))
        fr["asked"], fr["defauts"] = asked, pl.check_arm(a["Right"]) + pl.check_arm(a["Left"])
        frames.append(fr)
    return frames, {"titre": c["titre"], "duree_s": duree, "arrivee_R2_image": i_arr,
                    "arrivee_R2_s": round(i_arr / FPS, 3), "regard_endormi_arme": [round(float(x), 3) for x in g_dort],
                    "regard_endormi_min_deg": round(dort_min, 1)}


# --------------------------------------------------------------------------------------------------------------------
# Mesures


# Cette méthode permet de convertir un point de l'espace caméra en pixels sur 1280×720.
def px(p):
    u, v, _ = pl.project(p)
    return np.array([u * 1280, v * 720])


# Cette méthode permet de dire si le réticule est dans le contour de la lame (comme specs_i1.construire).
def reticule_dans_lame(M):
    pts = [pl.project(pl.apply(M, [x, y, 0.0])) for x, y in s1.CONTOUR]
    croix = []
    for (u0, v0, _), (u1, v1, _) in zip(pts, pts[1:] + pts[:1]):
        if (u0 - 0.5) * (u1 - 0.5) <= 0 and u0 != u1:
            croix.append(v0 + (v1 - v0) * (0.5 - u0) / (u1 - u0))
    return len(croix) >= 2 and min(croix) <= 0.5 <= max(croix)


# Cette méthode permet de mesurer une piste image par image : pointe et œil (pixels), écart à R2, vitesses de la
# pointe et de l'arme, rotation propre de la lame (roulis), angle de la pupille au joueur, largeur des avant-bras.
def mesurer(frames):
    M2 = s1.matrice(H_R2, R_R2)
    tip2, eye2 = pl.apply(M2, pl.REP["Pointe"]), pl.apply(M2, s1.OEIL)
    rows = []
    prev = None
    for i, fr in enumerate(frames):
        M, R = fr["M"], fr["R"]
        tip, eye = pl.apply(M, pl.REP["Pointe"]), pl.apply(M, s1.OEIL)
        row = {"image": i, "t": round(fr["t"], 4),
               "pointe_px": [round(float(x), 2) for x in px(tip)], "oeil_px": [round(float(x), 2) for x in px(eye)],
               "ecart_pointe_studs": round(float(np.linalg.norm(tip - tip2)), 4),
               "ecart_pointe_px": round(float(np.linalg.norm(px(tip) - px(tip2))), 2),
               "ecart_oeil_px": round(float(np.linalg.norm(px(eye) - px(eye2))), 2),
               "ecart_mains_studs": round(float(np.linalg.norm(fr["H"] - H_R2)), 4),
               "ecart_angle_deg": round(math.degrees(Rotation.from_matrix(R_R2.T @ R).magnitude()), 3),
               "pupille_joueur_deg": round(angle_joueur(R, fr["pupil"], eye), 2),
               "pupille_demandee_deg": round(fr["asked"], 1),
               "avant_bras_max": max(s1.largeur_reelle(fr["arms"][s]) for s in ("Right", "Left")),
               "reticule_dans_lame": bool(reticule_dans_lame(M)),
               # visible : pointe, œil, centre de la lame, centre des mains ou un poignet dans l'image
               # E1c : contour de la lame et avant-bras (bords compris) aussi, un bord de lame suffit à se voir
               "visible": any(pl.project(p)[2] for p in (tip, eye, fr["H"], pl.apply(M, [0.0, -2.9, 0.0]),
                                                         *(a["wrist"] for a in fr["arms"].values()),
                                                         *(pl.apply(M, [x, y, 0.0]) for x, y in s1.CONTOUR)))
                          or any(s1.largeur_reelle(a) > 0 for a in fr["arms"].values()),
               "mains_visibles": bool(pl.project(fr["H"])[2]),
               "oeil_visible": bool(pl.project(eye)[2]),
               "defauts": fr.get("defauts", [])}
        if prev is not None:
            Mp, Rp = prev["M"], prev["R"]
            rot = Rotation.from_matrix(Rp.T @ R).as_rotvec()  # repère de l'arme
            dtip = tip - pl.apply(Mp, pl.REP["Pointe"])
            row["v_pointe_studs_s"] = round(float(np.linalg.norm(dtip)) * FPS, 3)
            row["v_angle_deg_s"] = round(math.degrees(float(np.linalg.norm(rot))) * FPS, 2)
            row["roulis_deg_s"] = round(math.degrees(abs(float(rot[1]))) * FPS, 2)  # autour de l'axe de la lame (Y)
            row["_dtip"], row["_drot"] = (dtip * FPS).tolist(), (R @ rot * FPS).tolist()
            Pr = Rotation.from_matrix(prev["pupil"].T @ fr["pupil"]).magnitude()
            row["v_pupille_deg_image"] = round(math.degrees(Pr), 2)
            g0, g1 = Rp @ prev["pupil"] @ pl.IRIS_MODEL, R @ fr["pupil"] @ pl.IRIS_MODEL
            row["v_regard_deg_image"] = round(math.degrees(math.acos(np.clip(g0.dot(g1), -1, 1))), 2)
        prev = fr
        rows.append(row)
    return rows


# Cette méthode permet de repérer les pics isolés et les creux de vitesse lorsqu'on contrôle une piste avant le rendu :
# une image dont la vitesse s'écarte de plus de 60 % de la moyenne de ses voisines, alors que les voisines vont dans le
# même sens (un demi-tour, où la vitesse passe naturellement par zéro, n'est pas un accident) ; numéros d'image.
def accidents(mes, cle, seuil=0.6, plancher=0.05):
    v = [np.asarray(m[cle], float) for m in mes[1:]]
    out = []
    for i in range(1, len(v) - 1):
        a, b, c = (float(np.linalg.norm(x)) for x in (v[i - 1], v[i], v[i + 1]))
        m = (a + c) / 2
        if m > plancher and abs(b - m) > seuil * m and v[i - 1].dot(v[i + 1]) > 0:
            out.append(i + 1)
    return out


# Cette méthode permet de résumer l'Idle : écart maximal à R2, amplitude de la pointe, raccord de la boucle, pupille,
# saut au départ d'une attaque (pire image), vitesses.
def resume_idle(frames, mes, interne):
    pts = np.array([m["pointe_px"] for m in mes])
    vp = [m["v_pointe_studs_s"] for m in mes[1:]]
    va = [m["v_angle_deg_s"] for m in mes[1:]]
    pire = max(mes, key=lambda m: m["ecart_pointe_px"])
    # raccord : vitesse de la dernière image vers la première, comparée aux voisines
    t0, t1, tn = (np.array(mes[k]["pointe_px"]) for k in (0, 1, N_IDLE - 1))
    v_fin, v_deb = float(np.linalg.norm(t0 - tn)), float(np.linalg.norm(t1 - t0))
    return {
        "duree_s": T_IDLE, "images": len(frames), "derniere_egale_premiere": bool(
            np.allclose(frames[0]["M"], frames[-1]["M"]) and np.allclose(frames[0]["pupil"], frames[-1]["pupil"])),
        "raccord_pointe_px_image": [round(v_fin, 3), round(v_deb, 3)],
        "raccord_simulation_deg": interne["raccord_simulation_deg"],
        "ecart_max_pointe_studs": max(m["ecart_pointe_studs"] for m in mes),
        "ecart_max_pointe_px": pire["ecart_pointe_px"], "ecart_max_image": pire["image"],
        "ecart_max_oeil_px": max(m["ecart_oeil_px"] for m in mes),
        "ecart_max_angle_deg": max(m["ecart_angle_deg"] for m in mes),
        "ecart_max_mains_studs": max(m["ecart_mains_studs"] for m in mes),
        "pointe_amplitude_px": [round(float(np.ptp(pts[:, 0])), 2), round(float(np.ptp(pts[:, 1])), 2)],
        "pointe_amplitude_pct_hauteur": round(100 * float(np.ptp(pts[:, 1])) / ECRAN_H, 2),
        "images_a_R2_exacte": [m["image"] for m in mes if m["ecart_pointe_studs"] < 1e-4],
        "v_pointe_max_studs_s": max(vp), "v_angle_max_deg_s": max(va),
        "roulis_max_deg_s": max(m["roulis_deg_s"] for m in mes[1:]),
        "pupille_joueur_deg_min_max": [min(m["pupille_joueur_deg"] for m in mes),
                                      max(m["pupille_joueur_deg"] for m in mes)],
        "pupille_v_max_deg_image": max(m["v_pupille_deg_image"] for m in mes[1:]),
        "avant_bras_max": max(m["avant_bras_max"] for m in mes),
        "defauts": [(m["image"], m["defauts"]) for m in mes if m["defauts"]],
        "accidents_v_pointe": accidents(mes, "_dtip"), "accidents_v_angle": accidents(mes, "_drot"),
        "coups_oeil": coups_oeil(frames),
        "micro_saccades_deg": [(int(round(tm * FPS)), mes[int(round(tm * FPS))]["v_regard_deg_image"]) for tm, _, _ in MICRO],
    }


# Cette méthode permet de mesurer chaque coup d'œil de l'Idle : écart du regard tenu au regard d'avant (degrés), images
# de l'aller et du retour, et l'angle au joueur pendant la tenue.
def coups_oeil(frames):
    out = []
    for t0, tenue, nom, _ in COUPS_OEIL:
        i0, i1 = int(round(t0 * FPS)), int(round((t0 + tenue) * FPS))
        gaze = [f["R"] @ f["pupil"] @ pl.IRIS_MODEL for f in frames]
        avant = gaze[i0 - 1]
        ecarts = [math.degrees(math.acos(np.clip(g.dot(avant), -1, 1))) for g in gaze[i0:i1 + 4]]
        out.append({"debut_s": t0, "tenue_s": tenue, "vers": nom, "ecart_deg": round(max(ecarts), 1),
                    "aller_deg_par_image": [round(e, 1) for e in ecarts[:4]],
                    "retour_deg_par_image": [round(e, 1) for e in ecarts[i1 - i0 - 1:i1 - i0 + 4]]})
    return out


# Cette méthode permet de résumer un Equip : arrivée en R2, vitesses, réticule, pupille, fin.
def resume_equip(frames, mes, interne):
    vp = [m["v_pointe_studs_s"] for m in mes[1:]]
    va = [m["v_angle_deg_s"] for m in mes[1:]]
    i_arr = interne["arrivee_R2_image"]
    vis = [m for m in mes if m["visible"]]
    endormi = [m["pupille_joueur_deg"] for m in mes[:i_arr] if m["oeil_visible"]]
    return {
        **interne, "images": len(frames),
        "fin_exacte_R2": bool(np.allclose(frames[-1]["H"], H_R2) and np.allclose(frames[-1]["R"], R_R2)),
        "v_fin_pointe_studs_s": vp[-1], "v_fin_angle_deg_s": va[-1],
        "dans_tolerance_0_9_1_2": all(m["ecart_mains_studs"] <= 0.05 and m["ecart_angle_deg"] <= 1.0
                                      for m in mes if 0.9 <= m["t"] <= 1.2),
        "tassement_max_apres_arrivee": {"mains_studs": max(m["ecart_mains_studs"] for m in mes[i_arr:]),
                                        "angle_deg": max(m["ecart_angle_deg"] for m in mes[i_arr:]),
                                        "pointe_px": max(m["ecart_pointe_px"] for m in mes[i_arr:])},
        "reticule_dans_lame_s": round(sum(m["reticule_dans_lame"] for m in mes) / FPS, 3),
        "images_reticule_dans_lame": [m["image"] for m in mes if m["reticule_dans_lame"]],
        "reticule_libre_fin": not mes[-1]["reticule_dans_lame"],
        "pupille_endormie_min_deg": round(min(endormi), 1) if endormi else None,
        "pupille_reveil_deg": [m["pupille_joueur_deg"] for m in mes[max(i_arr - 1, 0):i_arr + 6]],
        "v_pointe_max_studs_s": max(vp), "v_angle_max_deg_s": max(va),
        "roulis_max_deg_s_visible": max((m.get("roulis_deg_s", 0) for m in vis), default=0),
        "avant_bras_max": max(m["avant_bras_max"] for m in mes),
        "images_avant_bras_plus_de_0_125": [m["image"] for m in mes if m["avant_bras_max"] > 0.125],
        "defauts": [(m["image"], m["defauts"]) for m in mes if m["defauts"]],
        "accidents_v_pointe": accidents(mes, "_dtip"), "accidents_v_angle": accidents(mes, "_drot"),
        "premiere_image_visible": vis[0]["image"] if vis else None,
    }


# Cette méthode permet de construire le raccord Equip → Idle comme en jeu : la piste d'Equip finie (R2) s'efface en
# 0,3 s (fondu de fin naturel) sur l'Idle qui tourne depuis l'équipement ; renvoie `n` images.
def raccord_idle(idle_frames, t_debut, n=FPS):
    out = []
    for k in range(n):
        j = int(round(t_debut * FPS)) + k + 1
        src = idle_frames[j % N_IDLE]
        w = min((k + 1) / FPS / 0.3, 1.0)  # poids de l'Idle (fondu linéaire de la piste finie)
        H = H_R2 + (src["H"] - H_R2) * w
        rv = Rotation.from_matrix(R_R2.T @ src["R"]).as_rotvec() * w
        R = R_R2 @ Rotation.from_rotvec(rv).as_matrix()
        M = s1.matrice(H, R)
        arms, _ = bras_simples(M, H)
        eye = pl.apply(M, s1.OEIL)
        piv = pl.apply(M, pl.REP["PivotOeil"])
        P, asked = motion.pupil_toward(R, piv, regard_idle((j % N_IDLE) / FPS, R, eye))
        fr = image(src["t"], H, R, arms, P)
        fr["asked"] = asked
        out.append(fr)
    return out


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    poses, rapport = [], {}
    # contrôle : la première image de l'Idle doit être la pose de repos du rig exporté
    rig = json.load(open(os.path.join(HERE, "..", "..", "..", "miasma_viewmodel", "export", "anim_Shoot.json"),
                         encoding="utf-8"))["frames"][0]
    idles = {}
    for var in ("A", "B"):
        frames, interne = idle(var)
        idles[var] = frames
        mes = mesurer(frames)
        r = resume_idle(frames, mes, interne)
        W0 = np.asarray(rig["W"][:3])
        r["ecart_rig_repos_studs"] = round(float(np.linalg.norm(frames[0]["M"][:3, 3] - W0)), 6)
        r["ecart_rig_bras_studs"] = round(max(float(np.linalg.norm(
            np.asarray(pl.arm_parts(frames[0]["arms"][s])["lower"][0])[:3, 3] - np.asarray(rig["arms"][s]["lower"][:3])))
            for s in ("Right", "Left")), 6)
        rapport["Idle" + var] = {"resume": r, "par_image": mes}
        poses += motion.to_json("Idle" + var, frames[:-1])  # l'image 240 (= 0) n'est pas rendue
        print("Idle", var, json.dumps({k: v for k, v in r.items()}, default=float))
    for var in ("A", "B"):
        frames, interne = equip(var)
        mes = mesurer(frames)
        r = resume_equip(frames, mes, interne)
        rapport["Equip" + var] = {"resume": r, "par_image": mes}
        poses += motion.to_json("Equip" + var, frames)
        rac = raccord_idle(idles["A"], frames[-1]["t"])
        poses += motion.to_json("Raccord" + var, rac)
        print("Equip", var, json.dumps({k: v for k, v in r.items()}, default=float))
    json.dump(poses, open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(rapport, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1,
              default=float)
