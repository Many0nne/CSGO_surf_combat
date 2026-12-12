"""Pistes de l'étape A4 (#694) : la taille montante du clic gauche et le coup lourd qui s'abat, image par image.

Règles (retour de l'utilisateur du 12/12) :
- on tranche avec le fil (bord -X de l'arme, le plus bombé, fil_lame.py) : pendant la frappe, la lame tourne dans un
  plan de coupe qui contient la direction du coup, et le fil est le bord qui avance ; vue du joueur, la lame est de
  trois quarts ou par la tranche, pas de face ;
- le poids vient du profil de charge relevé sur Chivalry (04-C, 01-B à 60 i/s) : mise en charge où le corps part et
  la lame reste en arrière, départ lent, pic au milieu de l'arc, élan qui emporte bras et corps, arrêt et retour lents ;
  les mains mènent, la pointe est en retard au départ et en avance à l'arrêt ;
- une image calculée à chaque 1/30 s pendant toute la mise en charge, la frappe et l'élan (aucune interpolation entre
  deux orientations éloignées) ; la piste part de la pose de repos E et y revient.
"""

import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
from specs_a2bis import REST, pos  # noqa: E402

FPS = 30
S = REST["scale"]
GRIPS = {"Right": np.array(REST["grip_Right"], float), "Left": np.array(REST["grip_Left"], float)}


# Cette méthode permet de normaliser un vecteur lorsqu'on construit une direction de coupe.
def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


# Cette méthode permet de calculer l'orientation du repos E (face de l'œil vers le joueur) lorsqu'une piste part du repos.
def rest_pose():
    f = pl.gaze_face(REST["H"], REST["b"], S, 0.0)
    M = pl.weapon_matrix(REST["H"], REST["b"], f, S)
    return np.asarray(REST["H"], float), M[:3, :3] / S


# Cette méthode permet de construire l'orientation de l'arme qui tranche : lame selon `b`, fil (-X) vers `tangent`
# (la direction où la lame avance), dans le plan (b, tangent).
def cut_orientation(b, tangent):
    y = -unit(b)
    x = -unit(tangent - y * np.dot(tangent, y))  # fil = -X : X opposé à la direction d'avance
    z = np.cross(x, y)
    return np.column_stack([x, y, z])


# Cette méthode permet de lisser un passage de 0 à 1 (départ et arrivée doux) lorsqu'on mélange deux poses.
def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de calculer une progression 0 → 1 dont la vitesse suit une cloche asymétrique (montée de f0 à
# fp, descente de fp à f1) lorsqu'on reproduit un profil de charge : départ lent, pic, freinage long.
def bell_progress(f0, fp, f1, n=400):
    xs = np.linspace(f0, f1, n)
    v = np.where(xs < fp, np.sin(np.pi / 2 * (xs - f0) / (fp - f0)) ** 2, np.cos(np.pi / 2 * (xs - fp) / (f1 - fp)) ** 2)
    c = np.concatenate([[0], np.cumsum((v[1:] + v[:-1]) / 2 * np.diff(xs))])
    c /= c[-1]
    return lambda f: float(np.interp(f, xs, c))


# Cette méthode permet de mélanger deux poses (position et orientation) d'une fraction a, par interpolation sphérique.
def blend(Ha, Ra, Hb, Rb, a):
    sl = Slerp([0, 1], Rotation.from_matrix([Ra, Rb]))
    return Ha + (Hb - Ha) * a, sl([a]).as_matrix()[0]


# Cette méthode permet de construire une taille (clic gauche) image par image depuis une pose de départ : mise en
# charge vers la lame en arrière, arc dans le plan de coupe fil en tête, élan, puis retour au repos.
def taille(start, u, n_frames, phi0=-100.0, phi1=78.0, f_charge=6, f_peak=9, f_end=17, H_charge=None, H_mid=None,
           H_end=None, corps_charge=(7, -0.25, -0.05, 0), corps_elan=(-7, 0.3, 0.05, 0), tilt=0.35, hands_lead=1.0):
    Hs, Rs = start
    Hr, Rr = rest_pose()
    u = unit(u)
    fwd = np.array([0.0, 0.0, -1.0])
    n0 = unit(np.cross(u, fwd))
    w = unit(fwd + tilt * n0)  # plan de coupe légèrement incliné : la lame se voit de trois quarts

    def b_of(phi):
        p = math.radians(phi)
        return math.cos(p) * w + math.sin(p) * u

    def t_of(phi):
        p = math.radians(phi)
        return -math.sin(p) * w + math.cos(p) * u

    R0 = cut_orientation(b_of(phi0), t_of(phi0))
    prog = bell_progress(f_charge, f_peak, f_end)
    hprog = bell_progress(f_charge - hands_lead, f_peak - hands_lead, f_end - 3)
    frames = []
    for f in range(n_frames):
        if f <= f_charge:
            # mise en charge : les mains partent d'abord (ease rapide), la lame suit en retard
            ah, ar = ease(f / (f_charge - 1)), ease(f / f_charge) ** 1.6
            H = Hs + (H_charge - Hs) * ah
            _, R = blend(Hs, Rs, Hs, R0, ar)
            c = np.array(corps_charge) * ease(f / f_charge)
        elif f <= f_end:
            a = prog(f)
            phi = phi0 + (phi1 - phi0) * a
            R = cut_orientation(b_of(phi), t_of(phi))
            ah = hprog(f)
            H = (H_charge + (H_mid - H_charge) * min(ah / 0.55, 1) if ah < 0.55
                 else H_mid + (H_end - H_mid) * (ah - 0.55) / 0.45)
            k = (f - f_charge) / (f_end - f_charge)
            c = np.array(corps_charge) * (1 - ease(k * 1.6)) + np.array(corps_elan) * ease((k - 0.3) / 0.7)
        else:
            # retour lent au repos : l'arme freine encore, puis revient (départ lent, arrivée douce)
            a = ease((f - f_end) / (n_frames - 1 - f_end))
            Hl, Rl = frames[f_end]["H"], frames[f_end]["R"]
            H, R = blend(np.asarray(Hl), np.asarray(Rl), Hr, Rr, a)
            c = np.array(corps_elan) * (1 - a)
        frames.append({"H": list(H), "R": R.tolist(), "corps": tuple(float(x) for x in c)})
    return frames


# Cette méthode permet de construire le coup lourd image par image. Avec nos bras (épaules sous la caméra), lever les
# mains au-dessus de la tête fait deux colonnes qui barrent l'écran (essai A4, rejeté) : les mains ne montent qu'à
# mi-hauteur et le corps se cabre ; c'est la lame qui vient du ciel, et les mains qui s'abattent avec elle. Levée : la lame se dresse (pointe hors du cadre en haut) et bascule
# en arrière ; courte tenue ; chute vers l'avant qui accélère jusqu'en bas, fil vers le bas ; écrasement (la lame
# plantée vers le sol devant, pointe en bas, le corps qui s'affaisse) ; relevé avec effort.
def coup_lourd(n_frames=43, tilt=1.0):
    Hr, Rr = rest_pose()
    fwd = np.array([0.0, 0.0, -1.0])
    up = np.array([0.06, 1.0, 0.0])
    side = unit(np.cross(up, fwd))
    # plan de coupe vertical (ciel → sol devant), dont la direction « devant » est tournée de `tilt` vers la gauche :
    # sans cela le plan contient l'axe de visée et la lame couchée devant fuit et disparaît (essais A4)
    e1 = unit(up)  # phi = 0 : lame vers le ciel
    e2 = unit(fwd - tilt * side)  # phi = 90 : lame devant, vers la gauche

    def b_of(phi):
        p = math.radians(phi)
        return math.cos(p) * e1 + math.sin(p) * e2

    def t_of(phi):  # sens de la chute (phi croissant)
        p = math.radians(phi)
        return -math.sin(p) * e1 + math.cos(p) * e2

    phi_up, phi_hold, phi_down = -28.0, -40.0, 138.0
    R_up = cut_orientation(b_of(phi_up), t_of(phi_up))
    H_up, H_hold = np.array(pos(0.56, 0.64, 3.4)), np.array(pos(0.56, 0.6, 3.45))
    H_down = np.array(pos(0.6, 0.78, 3.0))
    frames = []
    for f in range(n_frames):
        if f <= 9:  # levée (0 → 0,30 s) : les mains montent un peu, la lame se dresse et bascule en arrière
            ah, ar = ease(f / 8), ease(f / 9) ** 1.4
            H = Hr + (H_up - Hr) * ah
            _, R = blend(Hr, Rr, Hr, R_up, ar)
            c = (0.0, 0.0, 0.12 * ease(f / 9), 0.1 * ease(f / 9))
        elif f <= 12:  # tenue haute, la lame part encore un peu en arrière (0,30 → 0,40 s)
            a = (f - 9) / 3
            phi = phi_up + (phi_hold - phi_up) * ease(a)
            R = cut_orientation(b_of(phi), t_of(phi))
            H = H_up + (H_hold - H_up) * ease(a)
            c = (0.0, 0.0, 0.12, 0.1)
        elif f <= 19:  # chute (0,40 → 0,63 s) : départ lent, accélération jusqu'à l'impact en bas
            a = (f - 12) / 7
            phi = phi_hold + (phi_down - phi_hold) * a**1.9
            R = cut_orientation(b_of(phi), t_of(phi))
            H = H_hold + (H_down - H_hold) * a**1.6
            c = (0.0, 0.0, 0.12 - 0.42 * a**1.6, 0.1 - 0.3 * a**1.6)
        elif f <= 25:  # écrasement : petit rebond, puis la lame reste couchée devant (0,67 → 0,83 s)
            reb = [5, 2.5, 1, 0, 0, 0][f - 20]
            phi = phi_down - reb
            R = cut_orientation(b_of(phi), t_of(phi))
            H = H_down + np.array([0, 0.03 * reb / 5, 0])
            c = (0.0, 0.0, -0.3, -0.2)
        else:  # relevé avec effort : la lame décolle lentement, puis revient au repos
            a = (f - 25) / (n_frames - 1 - 25)
            a2 = ease(a) if a > 0.3 else 0.3 * ease(0.3) * (a / 0.3) ** 2
            Hl, Rl = np.asarray(frames[25]["H"]), np.asarray(frames[25]["R"])
            H, R = blend(Hl, Rl, Hr, Rr, a2)
            c = (0.0, 0.0, -0.3 * (1 - a2), -0.2 * (1 - a2))
        frames.append({"H": list(H), "R": R.tolist(), "corps": tuple(float(x) for x in c)})
    return frames


# Cette méthode permet d'écrire le poids du regard d'une attaque (0 = le joueur, 1 = la cible) lorsque l'œil doit
# voir le coup venir : saut vers la cible de t0 à t0 + 2 images, tenue, retour vers le joueur de t1 à t2.
def regard_attaque(t0, t1, t2):
    def w(t):
        a = min(max((t - t0) / (2 / FPS), 0), 1)
        b = min(max((t - t1) / (t2 - t1), 0), 1)
        return ease(a) * (1 - ease(b))

    return w


START = rest_pose()
# mains basses et loin (épaules sous la caméra : des mains hautes font des colonnes de bras), la lame fait le geste
H_CH, H_MID, H_END = np.array(pos(0.32, 0.92, 3.6)), np.array(pos(0.56, 0.86, 3.8)), np.array(pos(0.68, 0.8, 3.8))
CLIC = taille(START, [0.82, 0.57, 0.0], 37, H_charge=H_CH, H_mid=H_MID, H_end=H_END)

# Enchaînement (démonstration des trois clics à la cadence proposée, verrou 0,6 s = image 18) : le deuxième clic part
# de là où le premier finit (lame en haut à droite, fil vers le haut) ; il faut retourner la lame (fil vers le bas
# gauche) pendant sa mise en charge, puis il descend en diagonale vers le bas gauche ; le troisième remonte.
CUT = 18
CLIC2_ENCH = taille((np.asarray(CLIC[CUT]["H"]), np.asarray(CLIC[CUT]["R"])), [-0.82, -0.57, 0.0], 37, phi0=-110,
                    phi1=75, H_charge=np.array(pos(0.68, 0.8, 3.8)), H_mid=np.array(pos(0.44, 0.86, 3.8)),
                    H_end=np.array(pos(0.32, 0.92, 3.6)), corps_charge=(-6, 0.25, 0.05, 0),
                    corps_elan=(6, -0.25, -0.05, 0))
CLIC3_ENCH = taille((np.asarray(CLIC2_ENCH[CUT]["H"]), np.asarray(CLIC2_ENCH[CUT]["R"])), [0.82, 0.57, 0.0], 37,
                    H_charge=H_CH, H_mid=H_MID, H_end=H_END)

COMMUN = {"scale": S, "grips": GRIPS}
PISTES = {
    "ClicGauche": {**COMMUN, "frames": CLIC, "marqueur": 10 / FPS, "cible": pos(0.8, 0.3, 5.0),
                   "regard": regard_attaque(0.1, 0.45, 0.9)},
    "ClicGauche2Ench": {**COMMUN, "frames": CLIC2_ENCH, "marqueur": 9 / FPS, "cible": pos(0.2, 0.85, 5.0),
                        "regard": regard_attaque(0.1, 0.45, 0.9)},
    "ClicGauche3Ench": {**COMMUN, "frames": CLIC3_ENCH, "marqueur": 9 / FPS, "cible": pos(0.8, 0.3, 5.0),
                        "regard": regard_attaque(0.1, 0.45, 0.9)},
    "CoupLourd": {**COMMUN, "frames": coup_lourd(), "marqueur": 17 / FPS, "cible": pos(0.5, 0.95, 4.0),
                  "regard": regard_attaque(0.05, 0.75, 1.2)},
}
