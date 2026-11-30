"""IREZUMI (#631, exceptionnel de la série 2, à la place de REMORQUEUR parti dans la série FILM) : tatouage japonais
traditionnel (horimono de l'époque d'Edo). Illustration peinte par un modèle d'image sur le gabarit de l'AWP
(`gabarit.py`, source `art/irezumi.png`, brief `art/irezumi.brief.md` puis `art/irezumi.correction.md`) : un dragon vert
qui sort des vagues, tête tournée vers la bouche du canon au-dessus du pontet, corps continu qui passe sous le trou de
pouce et queue de flammes dans l'ergot du talon ; grandes vagues indigo le long du garde-main, pivoines rouge et rose.

Composition continue sur tout le flanc (PIETRA DURA, en vignettes sur marbre noir, ne ressortait pas arme en main).
Le modèle a d'abord redessiné la silhouette (0,80) puis posé des pattes sans lien avec le corps : brief en coordonnées
mesurées, puis correction de l'anatomie (deux pattes, trajet du corps imposé). Recalage souple (0,925 rigide, 0,976).
Encres de tatouage gardées telles quelles, en papier mat non métallique. Le dessin ne s'arrête pas au bord du flanc
(« ça fait sticker ») : pas de cadre noir, l'illustration déborde sur l'arrondi des bords, et les vagues du garde-main,
répétées en miroir (sans couture), couvrent dessus et dessous du châssis, busc, chargeur et tube de la lunette (lentilles et
bagues vermillon à part).
"""

import numpy as np
from scipy import ndimage

import illustration
from common import X, Z, mt, mt_px
from common import paint as ink
from gabarit import mapping

VERMILION = (0.78, 0.16, 0.08)  # bagues de la lunette, comme les nageoires du dragon
BLACK = (0.03, 0.025, 0.022)
WAVES = (130, 325, 700, 448)  # vagues seules au bout du garde-main dans le gabarit (x0, y0, x1, y1) : motif répété
SCALE, OX, _ = mapping(illustration.W, illustration.H)
GAB_PER_UNIT = SCALE / mt.PX_S  # px du gabarit par unité (~436)
METAL_TEXEL = GAB_PER_UNIT / 226.0  # écart entre deux texels des métaux et de la lunette, en px du gabarit


def mirror(t, n):
	"""Cette méthode permet de replier une coordonnée en miroir dans [0, n] (motif répété sans couture)."""
	t = np.mod(t, 2 * n)
	return np.where(t > n, 2 * n - t, t)


def tile_sample(tile, u, v):
	"""Cette méthode permet de lire le motif de vagues en (u, v), px du gabarit, répété en miroir dans les deux sens."""
	h, w = tile.shape[:2]
	coords = [mirror(v, h - 1), mirror(u, w - 1)]
	return np.stack([ndimage.map_coordinates(tile[..., c], coords, order=1, mode="nearest") for c in range(3)], axis=1)


def put(m, a, col, rough):
	"""Cette méthode permet de poser des couleurs par texel (papier mat non métallique) avec une opacité a par texel."""
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	a = np.clip(a, 0, 1)
	m.color = m.color * (1 - a[:, None]) + col * ao[:, None] * a[:, None]
	m.metal = m.metal * (1 - a)
	m.rough = m.rough * (1 - a) + rough * a


def wrap_waves(m, tile, sel):
	"""Cette méthode permet de couvrir de vagues les faces qui ne regardent pas de côté : le long de l'arme en x, puis
	en travers selon la face (y sur le dessus et le dessous, y et z sur les faces avant et arrière)."""
	n = np.abs(m.n)
	u = mt_px(m.p[:, 0]) * SCALE + OX
	across = np.where(n[:, 0] > n[:, 2], m.p[:, 1] + m.p[:, 2], m.p[:, 1]) * GAB_PER_UNIT
	put(m, sel, tile_sample(tile, u, across), 0.75)


def print_chassis(m, rgb, tile):
	"""Cette méthode permet de peindre le châssis : illustration sur les flancs et leurs arrondis (fondu selon la
	normale), vagues sur toutes les autres faces."""
	m.height[:] = 0.0
	side = np.clip((np.abs(m.n[:, 1]) - 0.3) / 0.35, 0, 1)
	wrap_waves(m, tile, np.ones(len(m.p)))
	put(m, side, illustration.sample_filtered(illustration.filtered(rgb), m), 0.75)


def print_scope(s, tile):
	"""Cette méthode permet d'habiller le tube de la lunette de vagues enroulées autour de l'axe, lentilles en noir et
	bagues vermillon."""
	xs, y, zs = s.p[:, 0], s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z
	r = np.hypot(y, zs)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, inside, BLACK, 0.55, 1.0)
	around = np.arctan2(zs, y) * r * GAB_PER_UNIT
	put(s, (~inside).astype(np.float64), tile_sample(tile, mt_px(xs) * SCALE + OX, around), 0.6)
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), VERMILION, 0.45, 0.0)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre IREZUMI sur les quatre matériaux de l'AWP."""
	rgb, score = illustration.load(illustration.source("irezumi"), deform=True)
	print(f"[irezumi] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	x0, y0, x1, y1 = WAVES
	tile = illustration.prefilter(rgb[y0:y1, x0:x1], METAL_TEXEL)
	print_chassis(maps["WOOD"], rgb, tile)
	a = maps["METAL_A"]
	wrap = a.is_("Magazine").astype(np.float64)
	put(a, wrap, tile_sample(tile, mt_px(a.p[:, 0]) * SCALE + OX, (a.p[:, 1] + a.p[:, 2]) * GAB_PER_UNIT), 0.75)
	b = maps["METAL_B"]
	x, z = b.p[:, 0], b.p[:, 2]
	busc = b.is_("Fittings") & (z > Z(392)) & (x > X(3190)) & (x <= X(3555))  # busc, plaque de couche laissée noire
	wrap_waves(b, tile, busc.astype(np.float64))
	print_scope(maps["SCOPE"], tile)
