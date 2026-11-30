"""DAMASSÉ (#631, rare de la série 2, à la place de SPHINX parti dans la série FILM) : lampas de soie à deux couleurs
(Lyon ou Gênes, XVIIe-XVIIIe siècle). Illustration peinte par un modèle d'image sur le gabarit de la M9 (`gabarit.py`,
source `art/damasse.png`, brief `art/damasse.brief.md`) : grande grenade ouverte dans ses rinceaux d'acanthe sur le
talon (vu en 1P), rinceaux vers la pointe, satin lilas argenté sur fond prune.

Recalage souple (le modèle a redessiné la pointe et rétréci les dents : 0,954 en rigide, 0,991 en souple). Fond prune
en métal teinté éclairci (le sombre en métal noircit en jeu, cf. TAPISSERIE), satin clair un peu lustré ; filet prune
sombre le long du contour, garde et pommeau en argent satiné, manche teinté prune.
"""

import numpy as np

import illustration
from common import smooth

PLUM_DARK = np.array([0.16, 0.06, 0.15])
SILVER = np.array([0.78, 0.76, 0.80])
PLUM_GRIP = np.array([0.14, 0.05, 0.13])


def paint(kn):
	"""Cette méthode permet de peindre DAMASSÉ : illustration sur la lame, filet, fil repoli, garde et manche."""
	g, rgb, score = illustration.load(kn, illustration.source("damasse"), deform=True)
	print(f"[damasse] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	col = illustration.sample(kn, g, rgb)
	illustration.print_blade(kn, col, rough=0.45, frame=0.012, frame_col=PLUM_DARK, frame_metal=1.0, dark_gain=1.5)
	kn.edge(0.1)
	kn.paint(kn.guard | kn.pommel, SILVER * (0.85 + 0.2 * smooth(0.2, 0.8, kn.m.edges))[..., None], 0.35, 1.0, detail=0.6)
	kn.tint_grip(PLUM_GRIP)
