"""Étape S1 (#694) : courte secousse de la vue à l'impact de l'attaque 1 finale (A10, vue dynamique), trois intensités.

La piste est celle d'A10 (`specs_a10.FRAMES`), inchangée : mains, lame, épaules, temps. Seule la vue reçoit, à partir de
l'image des dégâts (0,633 s, image 19), une rotation locale de la caméra en oscillation amortie : une saccade d'un coup
(vers le bas et la gauche, à l'opposé de la lame qui monte vers le haut droit), puis un contre-mouvement qui s'éteint
avant la fin de la durée. Le viewmodel est donné dans l'espace de la caméra (`vue_camera`) : il suit la vue, donc il ne
bouge pas à l'écran ; c'est le décor qui secoue. La simulation de la lame n'est pas relancée (la secousse n'entre pas
dans la gravité vue par le pendule) : sa trajectoire ne peut pas changer.

Convention : `motion.build_frames_track` lit `vue` comme (lacet, roulis, tangage) et compose
Rotation.from_euler("yxz", [lacet, tangage, roulis]) ; la secousse est composée à droite (repère de la caméra), puis
remise dans ce format.

Variantes : 0 (sans secousse, A10 validée), A (légère), B, C (forte).
"""

import copy
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import specs_a10 as a10  # noqa: E402

FPS = 30
IMAGE_DEGATS = 19  # 0,633 s (mesures_a10 : t_degats 0,633)
T_IMPACT = IMAGE_DEGATS / FPS
FREQ = 15.0  # Hz : la vue repart en sens inverse à chaque image à 30 i/s (aller-retour qui s'éteint), 4 images en jeu
# direction de la saccade (repère caméra, degrés par degré d'amplitude) : tangage vers le bas, lacet vers la gauche,
# un peu de roulis ; normée à 1
AXE = np.array([-0.85, 0.45, 0.28])  # (tangage, lacet, roulis)
AXE = AXE / np.linalg.norm(AXE)
# (amplitude crête en degrés, durée en secondes) ; la constante d'amortissement est la durée / 3 (5 % à la fin)
VARIANTES = {"0": (0.0, 0.0), "A": (1.0, 0.12), "B": (2.0, 0.16), "C": (3.5, 0.20)}


# Cette méthode permet de donner l'angle de secousse (degrés, signé) à l'instant t lorsqu'une variante est choisie :
# saccade pleine à l'impact, oscillation amortie, ramenée exactement à 0 à la fin de la durée.
def secousse(t, amplitude, duree):
    u = t - T_IMPACT
    if amplitude <= 0 or u < 0 or u >= duree:
        return 0.0
    env = math.exp(-u / (duree / 3)) * (1 - (u / duree) ** 2)
    return amplitude * env * math.cos(2 * math.pi * FREQ * u)


# Cette méthode permet d'ajouter la secousse à la vue d'une image lorsqu'on construit une variante : rotation locale de
# la caméra composée à droite, remise au format (lacet, roulis, tangage) de motion.build_frames_track.
def vue_secouee(vue, angle):
    yaw, roll, pitch = (list(vue) + [0.0])[:3]
    V = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True)
    d_pitch, d_yaw, d_roll = AXE * angle
    S = Rotation.from_euler("yxz", [d_yaw, d_pitch, d_roll], degrees=True)
    y, x, z = (V * S).as_euler("yxz", degrees=True)
    return [float(y), float(z), float(x)]


# Cette méthode permet de construire les images d'une variante lorsque l'on rend la comparaison : copie des images d'A10,
# vue secouée à partir de l'impact ; renvoie aussi l'angle de secousse par image.
def variante(nom):
    amplitude, duree = VARIANTES[nom]
    frames = copy.deepcopy(a10.FRAMES)
    angles = []
    for i, fr in enumerate(frames):
        a = secousse(i / FPS, amplitude, duree)
        angles.append(a)
        if a:
            fr["vue"] = vue_secouee(fr["vue"], a)
    return frames, angles


VARS = {nom: variante(nom) for nom in VARIANTES}
PISTES = {f"Secousse{nom}": {**a10.COMMUN, "frames": VARS[nom][0]} for nom in VARIANTES}

if __name__ == "__main__":
    for nom, (_, angles) in VARS.items():
        amp, dur = VARIANTES[nom]
        print(nom, f"crête {amp}°, durée {dur} s", [f"{i}:{a:+.2f}" for i, a in enumerate(angles) if a])
