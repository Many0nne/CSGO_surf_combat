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
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402

FPS = 30
IMAGE_DEGATS = 19  # 0,633 s (mesures_a10 : t_degats 0,633)
VARIANTES = sec.VARIANTES


# Cette méthode permet de construire les images d'une variante lorsque l'on rend la comparaison : copie des images d'A10,
# vue secouée à partir de l'impact (secousse.py) ; renvoie aussi l'angle de secousse par image.
def variante(nom):
    frames = copy.deepcopy(a10.FRAMES)
    return frames, sec.appliquer(frames, nom, IMAGE_DEGATS, FPS)


VARS = {nom: variante(nom) for nom in VARIANTES}
PISTES = {f"Secousse{nom}": {**a10.COMMUN, "frames": VARS[nom][0]} for nom in VARIANTES}

if __name__ == "__main__":
    for nom, (_, angles) in VARS.items():
        amp, dur = VARIANTES[nom]
        print(nom, f"crête {amp}°, durée {dur} s", [f"{i}:{a:+.2f}" for i, a in enumerate(angles) if a])
