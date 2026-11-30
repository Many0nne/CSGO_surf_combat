"""PIETRA DURA (#631, exceptionnel de la série 2, à la place de REMORQUEUR parti dans la série FILM) : marqueterie de
pierres dures florentine (commesso, XVIIe siècle). Illustration peinte par un modèle d'image sur le gabarit de l'AWP
(`gabarit.py`, source `art/pietradura.png`, brief `art/pietradura.brief.md`) : chardonneret sur une branche fleurie à
l'avant de la crosse (vu en 1P), fleurs de lapis et de calcédoine le long du garde-main, rameau de cornalines et
papillon de jaspe sur l'arrière, sur fond de marbre noir.

Pierre polie non métallique : le marbre noir mat-satiné (un noir en métal teinté fait tôle kaki, cf. REQUIEM), les
pierres de couleur un peu plus polies. Cadre de marbre noir sur le congé, dessus et dessous en marbre noir, chargeur
noir, lunette noire baguée de bronze doré comme les montures des meubles en pietra dura.
"""

import numpy as np
from PIL import Image

import illustration
from common import X, chassis, mt, outline, zone
from common import paint as ink

MARBLE = (0.035, 0.033, 0.034)  # marbre noir de Belgique : faces sans dessin et cadre
GILT = (0.80, 0.62, 0.32)  # bronze doré des bagues de la lunette
BLACK = (0.03, 0.025, 0.022)
FRAME = 9.0  # cadre de marbre noir sur le congé (distance au bord, px photo)


def frame(cv):
	"""Cette méthode permet de tracer le cadre de marbre noir qui suit le bord du châssis et le tour des trous."""
	dist = zone(cv, chassis(), [outline("GUARD_HOLE"), outline("THUMBHOLE")])
	img = Image.fromarray((((dist > 0) & (dist < FRAME)) * 255).astype(np.uint8))
	for layer in cv.layer("frame"):
		layer.paste(img, (0, 0))


def print_art(m, cv, rgb):
	"""Cette méthode permet de peindre le châssis : marbre noir partout, illustration sur les flancs en pierre polie
	(fond mat-satiné, pierres de couleur plus lisses, d'après leur saturation), puis cadre."""
	ink(m, 1.0, MARBLE, 0.6, 0.0)
	m.height[:] = 0.0
	side = (np.abs(m.n[:, 1]) > 0.6).astype(np.float64)
	col = illustration.sample_filtered(illustration.filtered(rgb), m)
	sat = col.max(axis=1) - col.min(axis=1)
	stone = np.clip((sat - 0.08) / 0.12, 0, 1)  # pierres de couleur (lapis, malachite, cornaline, jaspe)
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	m.color = m.color * (1 - side[:, None]) + col * ao[:, None] * side[:, None]
	m.metal = m.metal * (1 - side)
	m.rough = m.rough * (1 - side) + (0.6 - 0.2 * stone) * side
	k = cv.sample("frame", m, blur=0.5) * side
	ink(m, k, MARBLE, 0.6, 0.0)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre PIETRA DURA sur les quatre matériaux de l'AWP."""
	rgb, score = illustration.load(illustration.source("pietradura"))
	print(f"[pietradura] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	frame(cv)
	print_art(maps["WOOD"], cv, rgb)

	a = maps["METAL_A"]
	ink(a, a.is_("Magazine"), MARBLE, 0.6, 0.0)

	s = maps["SCOPE"]
	xs, y, zs = s.p[:, 0], s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z
	r = np.hypot(y, zs)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, ~inside, BLACK, 0.55, 1.0)
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), GILT, 0.32, 1.0)
