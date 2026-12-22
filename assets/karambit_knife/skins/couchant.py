"""COUCHANT sur le karambit (#827) : le skin de la M9 (`couchant_m9` de tools/skins/make_skins.py), même rampe, mêmes
volutes, marbrage et veines, sur la lame et l'anneau. Ambre à la pointe, violet-bleu au talon visible.

`uv run assets/karambit_knife/skins/paint.py <cuisson> couchant assets/skins/couchant/Karambit`
"""

import numpy as np
from scipy import ndimage

import common

ms, mix, smooth = common.ms, common.mix, common.smooth

# La lame du karambit (corde ~1,4) est plus courte que celle de la M9 (~2,4, fréquence 1,3) : autant de nappes d'un bout
# à l'autre.
FREQ = 2.2
HEEL_U = 361  # toile : à gauche, la lame est cachée par la garde (gabarit.py) ; la rampe tient entre ici et la pointe
MARK_BOX = (320, 680, 500, 840)  # toile, face A : petite marque « K » gravée dans la carte de normales
BEVEL_NX = (0.955, 0.985)  # |normale x| : en dessous le texel est sur un biseau, au-dessus sur le plat
BEVEL_BONE = 0.6  # part d'ivoire sur le biseau fin du creux, poli (M9 : 0,6)
OUTER_BONE = 0.15  # large biseau de la courbe extérieure : même anodisation que le plat, à peine éclaircie (0,6 : bande rose)
# Anneau : la garde de la M9 (rampe à 0,82) paraît noire en jeu sur un si petit volume. Bleu-violet, marbrage moins
# profond, puis éclairci vers RING_LIGHT : en métal, la couleur est le reflet, seule une teinte claire le remonte.
RING_V, RING_SHADE = 0.78, 0.6
RING_LIGHT, RING_LIFT = np.array([150, 125, 255]) / 255, 0.8
RING_METAL = 0.3  # en métal pur il ne reflète que le ciel sombre de la map ; en partie diffus, sa teinte reçoit la lumière
BEVEL_REACH = 120  # toile : un biseau longe le contour ; la gorge du talon, plus loin, n'en est pas un


def _erase_mark(c):
	"""Cette méthode permet d'aplanir la carte de normales et le détail d'origine sous la marque « K » du talon."""
	x0, y0, x1, y1 = MARK_BOX
	inside = smooth(x0 - 15, x0, c.u) * smooth(-x1 - 15, -x1, -c.u) * smooth(y0 - 15, y0, c.v) * smooth(-y1 - 15, -y1, -c.v)
	a = inside * c.piece["Blade"] * ~c.face_b * smooth(*BEVEL_NX, np.abs(c.m.nrm[..., 0]))
	c.m.normal = mix(c.m.normal, np.array([0, 0, 1], np.float32), a)
	c.m.detail = mix(c.m.detail, 1, a)


def paint(kn):
	"""Cette méthode permet de peindre la lame en anodisation du couchant, biseaux polis, et l'anneau comme la garde et le
	pommeau de la M9 (même anodisation poussée vers le bleu nuit)."""
	c = kn.cards["BLADE"]
	m = c.m
	_erase_mark(c)
	sw, lum, veins = ms.sunset_fields(m, FREQ)
	tip = c.u[c.piece["Blade"]].max()
	g = np.clip((tip - c.u) / (tip - HEEL_U), 0, 1)  # 0 à la pointe, 1 au talon visible
	v = np.clip(g * 0.78 + sw * 0.6 - 0.06, 0, 1)

	# Brossage très fin le long de la corde, comme la M9
	right, down = kn.frame["Blade"][:2]
	brush = m.field(lambda p: ms.perlin3(np.stack([(p[:, 1:] @ right) * 3, (p[:, 1:] @ down) * 260, p[:, 0] * 260], 1), 5))
	bevel = c.piece["Blade"] * (1 - c.thick) * (1 - smooth(*BEVEL_NX, np.abs(m.nrm[..., 0])))
	near = ndimage.map_coordinates(kn.dist, [c.v.ravel(), c.u.ravel()], order=1).reshape(c.u.shape)
	bevel = bevel * smooth(HEEL_U - 40, HEEL_U + 40, c.u) * (1 - smooth(BEVEL_REACH, BEVEL_REACH + 30, near))

	outer = (m.nrm[..., 1:] @ down) > 0  # sur la toile, « bas » : la courbe extérieure
	inner, outer = bevel * ~outer, bevel * outer
	ivory = np.array([240, 228, 210]) / 255
	col = ms.sunset_color(v, lum, veins)
	col = mix(col, ivory, outer * OUTER_BONE)
	col = mix(col, mix(ms.ramp(v, ms.SUNSET), ivory, BEVEL_BONE), inner)
	rough = mix(0.05 + 0.04 * (1 - lum) + 0.08 * veins, 0.05, inner)
	c.paint(c.piece["Blade"], col, rough, 1, detail=0.25, ao=0.5)

	ring = ms.sunset_color(np.clip(RING_V + sw * 0.4, 0, 1), RING_SHADE + (1 - RING_SHADE) * lum, veins)
	ring = mix(ring, RING_LIGHT * (0.55 + 0.45 * lum[..., None]), RING_LIFT)
	c.paint(c.piece["Frame"], ring, 0.08, RING_METAL, detail=0.4, ao=0.5)

	c.height = (brush * (0.25 + 0.4 * inner) * c.piece["Blade"]).astype(np.float32)
