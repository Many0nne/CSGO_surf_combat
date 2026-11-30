"""ARDOISE (#631, commun de la série 2, à la place de LOGOGRAMME parti dans la série FILM) : couverture d'ardoises en
écailles, posées en rangs décalés comme sur les toits de l'Anjou. Illustration peinte par un modèle d'image sur le
gabarit de l'AWP (`gabarit.py`, source `art/ardoise.png`, brief `art/ardoise.brief.md`) : écailles gris-bleu, joints
clairs. Pierre fendue mate, non métallique, éclaircie (une pierre sombre non métallique tombe au noir en jeu, cf.
TARTAN) ; cadre d'ardoise unie sur le congé, dessus et dessous en ardoise unie, lunette noire baguée de zinc.
"""

import numpy as np
from PIL import Image

import illustration
from common import X, chassis, mt, outline, zone
from common import paint as ink

SLATE = (0.29, 0.33, 0.38)  # ardoise unie : faces sans dessin et cadre
ZINC = (0.62, 0.64, 0.66)  # bagues de la lunette, comme le zinc des noues d'un toit
BLACK = (0.03, 0.025, 0.022)
FRAME = 9.0  # cadre d'ardoise unie sur le congé (distance au bord, px photo)
LIFT = 1.2  # éclaircissement de l'illustration (gris-bleu à ~0,33 : presque noir en jeu sans cela)


def frame(cv):
	"""Cette méthode permet de tracer le cadre d'ardoise unie qui suit le bord du châssis et le tour des trous."""
	dist = zone(cv, chassis(), [outline("GUARD_HOLE"), outline("THUMBHOLE")])
	img = Image.fromarray((((dist > 0) & (dist < FRAME)) * 255).astype(np.uint8))
	for layer in cv.layer("frame"):
		layer.paste(img, (0, 0))


def print_art(m, cv, rgb):
	"""Cette méthode permet de peindre le châssis : ardoise unie partout, écailles de l'illustration sur les flancs en
	pierre mate, puis cadre."""
	ink(m, 1.0, SLATE, 0.75, 0.0)
	m.height[:] = 0.0
	side = (np.abs(m.n[:, 1]) > 0.6).astype(np.float64)
	col = np.clip(illustration.sample_filtered(illustration.filtered(rgb), m) * LIFT, 0, 1)
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	m.color = m.color * (1 - side[:, None]) + col * ao[:, None] * side[:, None]
	m.metal = m.metal * (1 - side)
	m.rough = m.rough * (1 - side) + 0.72 * side
	k = cv.sample("frame", m, blur=0.5) * side
	ink(m, k, SLATE, 0.75, 0.0)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre ARDOISE sur les quatre matériaux de l'AWP."""
	rgb, score = illustration.load(illustration.source("ardoise"))
	print(f"[ardoise] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	frame(cv)
	print_art(maps["WOOD"], cv, rgb)

	a = maps["METAL_A"]
	ink(a, a.is_("Magazine"), SLATE, 0.75, 0.0)

	s = maps["SCOPE"]
	xs, y, zs = s.p[:, 0], s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z
	r = np.hypot(y, zs)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, ~inside, BLACK, 0.55, 1.0)
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), ZINC, 0.45, 1.0)
