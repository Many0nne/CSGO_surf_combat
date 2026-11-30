"""IREZUMI (#631, exceptionnel de la série 2, à la place de REMORQUEUR parti dans la série FILM) : tatouage japonais
traditionnel (horimono de l'époque d'Edo). Illustration peinte par un modèle d'image sur le gabarit de l'AWP
(`gabarit.py`, source `art/irezumi.png`, brief `art/irezumi.brief.md` puis `art/irezumi.correction.md`) : un dragon vert
qui sort des vagues, tête tournée vers la bouche du canon au-dessus du pontet, corps continu qui passe sous le trou de
pouce et queue de flammes dans l'ergot du talon ; grandes vagues indigo le long du garde-main, pivoines rouge et rose.

Composition continue sur tout le flanc (PIETRA DURA, en vignettes sur marbre noir, ne ressortait pas arme en main).
Le modèle a d'abord redessiné la silhouette (0,80) puis posé des pattes sans lien avec le corps : brief en coordonnées
mesurées, puis correction de l'anatomie (deux pattes, trajet du corps imposé). Recalage souple (0,925 rigide, 0,976).
Encres de tatouage gardées telles quelles, en papier mat non métallique ; cadre, dessus et dessous à l'encre noire mate,
chargeur noir, lunette noire baguée de vermillon.
"""

import numpy as np
from PIL import Image

import illustration
from common import X, chassis, mt, outline, zone
from common import paint as ink

INK = (0.04, 0.035, 0.035)  # encre noire mate : faces sans dessin et cadre (un noir mat non métallique reste noir)
VERMILION = (0.78, 0.16, 0.08)  # bagues de la lunette, comme les nageoires du dragon
BLACK = (0.03, 0.025, 0.022)
FRAME = 9.0  # cadre d'encre noire sur le congé (distance au bord, px photo)


def frame(cv):
	"""Cette méthode permet de tracer le cadre d'encre noire qui suit le bord du châssis et le tour des trous."""
	dist = zone(cv, chassis(), [outline("GUARD_HOLE"), outline("THUMBHOLE")])
	img = Image.fromarray((((dist > 0) & (dist < FRAME)) * 255).astype(np.uint8))
	for layer in cv.layer("frame"):
		layer.paste(img, (0, 0))


def print_art(m, cv, rgb):
	"""Cette méthode permet de peindre le châssis : encre noire partout, illustration filtrée sur les flancs en papier
	mat, puis cadre."""
	ink(m, 1.0, INK, 0.88, 0.0)
	m.height[:] = 0.0
	side = (np.abs(m.n[:, 1]) > 0.6).astype(np.float64)
	col = illustration.sample_filtered(illustration.filtered(rgb), m)
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	m.color = m.color * (1 - side[:, None]) + col * ao[:, None] * side[:, None]
	m.metal = m.metal * (1 - side)
	m.rough = m.rough * (1 - side) + 0.75 * side
	k = cv.sample("frame", m, blur=0.5) * side
	ink(m, k, INK, 0.88, 0.0)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre IREZUMI sur les quatre matériaux de l'AWP."""
	rgb, score = illustration.load(illustration.source("irezumi"), deform=True)
	print(f"[irezumi] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	frame(cv)
	print_art(maps["WOOD"], cv, rgb)

	a = maps["METAL_A"]
	ink(a, a.is_("Magazine"), INK, 0.88, 0.0)

	s = maps["SCOPE"]
	xs, y, zs = s.p[:, 0], s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z
	r = np.hypot(y, zs)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, ~inside, BLACK, 0.55, 1.0)
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), VERMILION, 0.45, 0.0)
