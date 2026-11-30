"""DOMINO (#631, rare de la série 2, à la place de HÔTE parti dans la série FILM) : papier dominoté français du XVIIIe
siècle, imprimé à la planche de bois et colorié au pochoir. Illustration peinte par un modèle d'image sur le gabarit de
la M9 (`gabarit.py`, source `art/domino.png`, brief `art/domino.brief.md`) : treillis de losanges cernés de noir et
pointillés, fleur à quatre pétales vert sapin dans chacun, étoile noire à chaque croisée, sur papier écru.

Recalage souple (0,968 en rigide, 0,992 en souple). Papier mat non métallique, encre noire comprise (un noir mat non
métallique reste noir en jeu, cf. REQUIEM) ; filet d'encre noire le long du contour, garde et pommeau en acier
bruni, manche teinté vert sapin.
"""

import numpy as np

import illustration
from common import smooth

INK = np.array([0.035, 0.032, 0.028])
BLUED = np.array([0.20, 0.21, 0.23])  # acier bruni de la garde et du pommeau
SAPIN = np.array([0.05, 0.13, 0.07])


def paint(kn):
	"""Cette méthode permet de peindre DOMINO : illustration en papier mat sur la lame, filet, fil repoli, garde et
	manche."""
	g, rgb, score = illustration.load(kn, illustration.source("domino"), deform=True)
	print(f"[domino] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	col = illustration.sample(kn, g, rgb)
	kn.paint(kn.blade, col, 0.85, 0.0, detail=0.08, ao=0.35)
	kn.put("cadre", (kn.dist > 0) & (kn.dist < 0.012))
	kn.paint(kn.sample("cadre", blur=0.6) * kn.flat, INK, 0.9, 0.0, detail=0.2)
	kn.edge(0.1)
	kn.paint(kn.guard | kn.pommel, BLUED * (0.85 + 0.3 * smooth(0.2, 0.8, kn.m.edges))[..., None], 0.4, 1.0, detail=0.6)
	kn.tint_grip(SAPIN)
