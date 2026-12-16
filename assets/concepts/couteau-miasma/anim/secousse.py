"""Secousse de la vue à l'impact (#694, étape S1) : saccade d'un coup à l'instant des dégâts, puis la vue repart en sens
inverse à chaque image avec une amplitude qui décroît, et revient exactement à 0 à la fin de la durée. Rotation locale
de la caméra, composée à droite de la vue au format de `motion.build_frames_track` (lacet, roulis, tangage).

Variantes de S1 : 0, A (1,0° sur 0,12 s), B (2,0° sur 0,16 s), C (3,5° sur 0,20 s).
"""

import math

import numpy as np
from scipy.spatial.transform import Rotation

FREQ = 15.0  # Hz : la vue repart en sens inverse à chaque image à 30 i/s (aller-retour qui s'éteint), 4 images en jeu
# direction de la saccade (repère caméra, degrés par degré d'amplitude) : tangage vers le bas, lacet vers la gauche,
# un peu de roulis ; normée à 1
AXE = np.array([-0.85, 0.45, 0.28])  # (tangage, lacet, roulis)
AXE = AXE / np.linalg.norm(AXE)
# (amplitude crête en degrés, durée en secondes) ; la constante d'amortissement est la durée / 3 (5 % à la fin)
VARIANTES = {"0": (0.0, 0.0), "A": (1.0, 0.12), "B": (2.0, 0.16), "C": (3.5, 0.20)}


# Cette méthode permet de donner l'angle de secousse (degrés, signé) à l'instant t lorsqu'une variante est choisie :
# saccade pleine à l'impact, oscillation amortie, ramenée exactement à 0 à la fin de la durée.
def secousse(t, amplitude, duree, t_impact):
    u = t - t_impact
    if amplitude <= 0 or u < -1e-9 or u >= duree:
        return 0.0
    u = max(u, 0.0)
    env = math.exp(-u / (duree / 3)) * (1 - (u / duree) ** 2)
    return amplitude * env * math.cos(2 * math.pi * FREQ * u)


# Cette méthode permet d'ajouter la secousse à la vue d'une image lorsqu'on construit une piste : rotation locale de
# la caméra composée à droite, remise au format (lacet, roulis, tangage) de motion.build_frames_track.
def vue_secouee(vue, angle):
    yaw, roll, pitch = (list(vue) + [0.0])[:3]
    V = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True)
    d_pitch, d_yaw, d_roll = AXE * angle
    S = Rotation.from_euler("yxz", [d_yaw, d_pitch, d_roll], degrees=True)
    y, x, z = (V * S).as_euler("yxz", degrees=True)
    return [float(y), float(z), float(x)]


# Cette méthode permet de secouer la vue d'une liste d'images à partir de l'image des dégâts lorsqu'on applique une
# variante ; renvoie l'angle par image.
def appliquer(frames, variante, image_impact, fps=30):
    amplitude, duree = VARIANTES[variante]
    angles = []
    for i, fr in enumerate(frames):
        a = secousse(i / fps, amplitude, duree, image_impact / fps)
        angles.append(a)
        if a:
            fr["vue"] = vue_secouee(fr["vue"], a)
    return angles
