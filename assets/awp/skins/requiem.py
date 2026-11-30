"""REQUIEM (#623) : découpage de papier viennois des années 1780 (Scherenschnitt), sur le thème d'Amadeus. Illustration
peinte par un modèle d'image sur le gabarit de l'AWP (`gabarit.py`, source `art/requiem.png`, brief
`art/requiem.brief.md`) : visiteur masqué en tricorne qui tend une partition cachetée sur l'avant de la crosse (vu en
1P), ruban de partition le long du garde-main, médaillon de profil cerclé d'or sur l'arrière.

Couleurs de l'illustration gardées telles quelles, lues après un filtrage à la taille du texel de chaque flanc (depuis
#624, ~33 % de la carte de la crosse pour le flanc gauche, 440 texels par unité : sans filtrage, les bords des
découpes crénellent). Papier mat non métallique ; seuls le filet
d'or du médaillon (métal) et le cachet de cire (bombé, brillant) ont une matière propre. Un grain de papier vergé
(vergeures, fibres, jaunissement) a été essayé et retiré : il ne rendait pas bien en jeu. Dessus, dessous et cadre en
papier noir ; lunette noire baguée d'or.
"""

import numpy as np
from scipy import ndimage

import illustration
from common import X, chassis, mt, outline, zone
from common import paint as ink
from gabarit import mapping

BLACK_PAPER = (0.055, 0.048, 0.040)  # faces sans dessin et cadre (papier mat non métallique)
GOLD = (0.86, 0.68, 0.34)
BLACK = (0.03, 0.025, 0.022)
FRAME = 9.0  # cadre de papier noir sur le congé (distance au bord, px photo)
# Écarts entre deux texels des flancs, en px du gabarit, depuis le redépliage #624 : 1,0 sur le flanc gauche de la
# crosse (440 texels par unité ; 1,9 à 226 avant), 1,65 sur le flanc droit (265). L'image est filtrée à chacun, et
# chaque texel lit celle dont l'écart est le plus proche du sien (densité cuite, `m.den`).
TEXELS = (1.0, 1.65)
GABARIT_PX = mapping(illustration.W, illustration.H)[0] / mt.PX_S  # px du gabarit par unité (~436)

WAX = 0.0018  # bombé du cachet de cire (unités monde)
MEDAL = (2060, 360, 2345, 635)  # boîte du médaillon dans le gabarit (x0, y0, x1, y1) : seul endroit en or
SEAL = (850, 345, 930, 420)  # boîte du cachet de cire dans le gabarit


def box(shape, b):
	"""Cette méthode permet d'obtenir le masque d'une boîte (x0, y0, x1, y1) du gabarit."""
	m = np.zeros(shape, bool)
	m[b[1] : b[3], b[0] : b[2]] = True
	return m


def prefilter(img, texel):
	"""Cette méthode permet de lisser une image du gabarit à la taille d'un texel (px du gabarit) avant de la lire,
	pour qu'une réduction donne des bords doux au lieu d'escaliers."""
	return ndimage.gaussian_filter(img, (texel * 0.5, texel * 0.5, 0))


def sample_filtered(images, m):
	"""Cette méthode permet de lire sur chaque texel l'image filtrée (une par écart de TEXELS) la plus proche de son
	propre écart de texel, tiré de la densité cuite (premier filtrage si la cuisson n'en a pas)."""
	if m.den is None:
		return illustration.sample(images[0], m)
	gap = GABARIT_PX / m.den
	pick = np.argmin(np.abs(gap[:, None] - np.array(TEXELS)[None, :]), axis=1)
	out = illustration.sample(images[0], m)
	for i in range(1, len(images)):
		sel = pick == i
		if sel.any():
			out[sel] = illustration.sample(images[i], m)[sel]
	return out


def layers(rgb):
	"""Cette méthode permet de repérer dans l'image du gabarit le filet d'or du médaillon et le cachet de cire (masques
	doux) et le bombé de la cire."""
	lum = rgb @ np.array([0.2126, 0.7152, 0.0722])
	sat = rgb.max(axis=2) - rgb.min(axis=2)
	h, w = lum.shape
	gold = box((h, w), MEDAL) & (sat > 0.33) & (lum > 0.42) & (lum < 0.85)
	gold = ndimage.binary_opening(gold, iterations=1).astype(np.float64)
	red = box((h, w), SEAL) & (rgb[..., 0] > 1.5 * rgb[..., 1]) & (rgb[..., 0] > 0.2)
	red = ndimage.binary_closing(red, iterations=2)
	dome = ndimage.gaussian_filter(ndimage.distance_transform_edt(red).clip(0, 8) / 8, 1.5)
	return np.stack([gold, red.astype(np.float64), dome], axis=2)


def frame(cv):
	"""Cette méthode permet de tracer le cadre de papier noir qui suit le bord du châssis et le tour des trous."""
	from PIL import Image

	dist = zone(cv, chassis(), [outline("GUARD_HOLE"), outline("THUMBHOLE")])
	img = Image.fromarray((((dist > 0) & (dist < FRAME)) * 255).astype(np.uint8))
	for layer in cv.layer("frame"):
		layer.paste(img, (0, 0))


def print_art(m, cv, rgb, props):
	"""Cette méthode permet de peindre le châssis : papier noir partout, illustration filtrée sur les flancs en papier
	mat, puis or du médaillon, cire bombée et cadre."""
	ink(m, 1.0, BLACK_PAPER, 0.92, 0.0)
	m.height[:] = 0.0
	side = (np.abs(m.n[:, 1]) > 0.6).astype(np.float64)
	col = sample_filtered([prefilter(rgb, t) for t in TEXELS], m)
	pr = sample_filtered([prefilter(props, t) for t in TEXELS], m)
	gold, wax, dome = pr[:, 0] * side, pr[:, 1] * side, pr[:, 2] * side
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	m.color = m.color * (1 - side[:, None]) + col * ao[:, None] * side[:, None]
	m.metal = m.metal * (1 - side)
	m.rough = m.rough * (1 - side) + 0.85 * side
	ink(m, gold, GOLD, 0.30, 1.0, keep_ao=False)
	ink(m, wax, (0.28, 0.03, 0.022), 0.22, 1.0, keep_ao=False)
	m.height[:] = WAX * dome
	k = cv.sample("frame", m, blur=0.5) * side
	ink(m, k, BLACK_PAPER, 0.92, 0.0)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre REQUIEM sur les quatre matériaux de l'AWP."""
	rgb, score = illustration.load(illustration.source("requiem"), deform=True)
	print(f"[requiem] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	props = layers(rgb)
	frame(cv)
	print_art(maps["WOOD"], cv, rgb, props)

	a = maps["METAL_A"]
	ink(a, a.is_("Magazine"), BLACK_PAPER, 0.92, 0.0)

	s = maps["SCOPE"]
	xs, y, zs = s.p[:, 0], s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z
	r = np.hypot(y, zs)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, ~inside, BLACK, 0.55, 1.0)
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), GOLD, 0.30, 1.0)
