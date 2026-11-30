"""IREZUMI (#631, exceptionnel de la série 2, à la place de REMORQUEUR parti dans la série FILM) : tatouage japonais
traditionnel (horimono de l'époque d'Edo). Illustrations peintes par un modèle d'image sur les gabarits complets de l'AWP
(`gabarit_complet.py`) : `art/irezumi.png` (flanc, avec dessus, dessous et intérieur des trous dépliés tout autour) et
`art/irezumi_accessoires.png` (lunette déroulée, flanc du chargeur) ; briefs `art/irezumi.brief.md`,
puis `art/irezumi.correction.md` (premiers essais sur le flanc seul). Un dragon vert sort des vagues, tête tournée vers la bouche du
canon au-dessus du pontet, corps continu sous le trou de pouce, queue de flammes dans l'ergot du talon ; vagues indigo
le long du garde-main, pivoines rouge et rose.

Un seul dessin pour toute l'arme : le flanc seul faisait « sticker » (cadre et dessus noirs), et des vagues répétées par
le code sur le dessus et la lunette faisaient « kaléidoscope », sans lien avec le flanc. Chaque texel du châssis lit le
gabarit complet à sa place de profil, décalée vers l'extérieur selon sa normale d'autant qu'il s'éloigne du flanc (une
demi-épaisseur au milieu du dessus ou du dessous) ; le busc lit la bande dépliée au-dessus de la crosse. Encres gardées
telles quelles, en papier mat non métallique ; canon et plaque de couche noirs, lentilles noires, bagues vermillon.
"""

import numpy as np
from scipy import ndimage

import illustration  # avant art_fit : met tools/skins dans le chemin
import art_fit  # noqa: I001
import gabarit_complet as gc
from common import X, Z, mt, mt_px, mt_py
from common import paint as ink

VERMILION = (0.78, 0.16, 0.08)  # bagues de la lunette, comme les nageoires du dragon
BLACK = (0.03, 0.025, 0.022)
ROUGH = 0.75  # encres de tatouage : papier mat non métallique
SIDE = gc.chassis_mask()[0]
TOP_ROW = np.argmax(SIDE, axis=0)  # bord haut du flanc par colonne du gabarit (px), sous le busc
HOLES = ndimage.binary_fill_holes(SIDE) & ~SIDE  # pontet et trou de pouce dans le gabarit
WALL = (0.05, 0.09, 0.20)  # indigo profond des parois des trous (l'image y est blanche : couleurs étirées sinon)
METAL_TEXEL = gc.GAB_PER_UNIT / 226.0  # écart entre deux texels des métaux et de la lunette, en px du gabarit


def read(img, u, v):
	"""Cette méthode permet de lire une image du gabarit (H x W x 3) en des points (u, v), px du gabarit."""
	return np.stack([ndimage.map_coordinates(img[..., c], [v, u], order=1, mode="nearest") for c in range(3)], axis=1)


def read_filtered(images, m, u, v):
	"""Cette méthode permet de lire sur chaque texel l'image filtrée (une par écart de `illustration.TEXELS`) la plus
	proche de son propre écart de texel, tiré de la densité cuite (premier filtrage si la cuisson n'en a pas)."""
	out = read(images[0], u, v)
	if m.den is None:
		return out
	gap = illustration.GABARIT_PX / m.den
	pick = np.argmin(np.abs(gap[:, None] - np.array(illustration.TEXELS)[None, :]), axis=1)
	for i in range(1, len(images)):
		sel = pick == i
		if sel.any():
			out[sel] = read(images[i], u[sel], v[sel])
	return out


def put(m, a, col):
	"""Cette méthode permet de poser des couleurs par texel (papier mat non métallique) avec une opacité a par texel."""
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	a = np.clip(np.broadcast_to(a, m.rough.shape).astype(np.float64), 0, 1)
	m.color = m.color * (1 - a[:, None]) + col * ao[:, None] * a[:, None]
	m.metal = m.metal * (1 - a)
	m.rough = m.rough * (1 - a) + ROUGH * a


def chassis_uv(m):
	"""Cette méthode permet de placer chaque texel du châssis sur le gabarit complet : sa place de profil, poussée vers
	l'extérieur selon sa normale (dans le plan du profil) de la distance qui le sépare du flanc, bornée à la bande."""
	u = mt_px(m.p[:, 0]) * gc.SCALE + gc.OX
	v = mt_py(m.p[:, 2]) * gc.SCALE + gc.OY
	nx, nz = m.n[:, 0], m.n[:, 2]
	norm = np.hypot(nx, nz)
	d = np.clip(gc.HALF - np.abs(m.p[:, 1]), 0, gc.HALF) * gc.GAB_PER_UNIT * (norm > 0.05)
	safe = np.maximum(norm, 1e-3)
	return u + nx / safe * d, v - nz / safe * d  # image : y vers le bas


def busc_uv(m, sel):
	"""Cette méthode permet de placer le busc sur la bande dépliée au-dessus de la crosse, comme s'il en était le
	prolongement : ses flancs sur la moitié de la bande côté crosse (de bas en haut), son dessus sur l'autre moitié
	(du bord vers le milieu), pour ne jamais lire au-delà de la bande (couleurs étirées)."""
	u = mt_px(m.p[:, 0]) * gc.SCALE + gc.OX
	z, ay = m.p[:, 2], np.abs(m.p[:, 1])
	z0, z1, wy = z[sel].min(), z[sel].max(), max(float(ay[sel].max()), 1e-3)
	top = np.abs(m.n[:, 2]) > np.abs(m.n[:, 1])
	frac = np.where(top, 0.5 + 0.5 * (1 - ay / wy), 0.5 * (z - z0) / max(z1 - z0, 1e-3))
	return u, TOP_ROW[np.clip(u.astype(int), 0, gc.W - 1)] - np.clip(frac, 0, 1) * gc.RING


def scope_uv(s):
	"""Cette méthode permet de placer le tube de la lunette sur sa bande déroulée : le long de l'axe en x, autour de
	l'axe en y (dessus au milieu de la bande, dessous sur ses bords haut et bas, flanc du joueur dans la moitié haute)."""
	x0, y0, x1, y1 = gc.SCOPE_BOX
	u = x0 + (mt_px(s.p[:, 0]) - gc.SCOPE_PX[0]) * gc.SCALE
	theta = np.arctan2(s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z)  # 0 en haut, ±π en bas, négatif côté gauche (joueur)
	v = y0 + (theta + np.pi) / (2 * np.pi) * (y1 - y0)
	return np.clip(u, x0, x1 - 1), np.clip(v, y0, y1 - 1)


def mag_uv(a):
	"""Cette méthode permet de placer le chargeur sur son flanc dessiné (projection de profil, mêmes deux faces)."""
	x0, y0, x1, y1 = gc.MAG_BOX
	u = x0 + (mt_px(a.p[:, 0]) - gc.MAG_PX[0]) * gc.SCALE
	v = y0 + (mt_py(a.p[:, 2]) - gc.MAG_PX[2]) * gc.SCALE
	return np.clip(u, x0, x1 - 1), np.clip(v, y0, y1 - 1)


def load_art():
	"""Cette méthode permet de charger et recaler les deux illustrations sur leurs gabarits complets."""
	side, ring = gc.chassis_mask()
	body, score = art_fit.load(illustration.source("irezumi"), side | ring, deform=True)
	print(f"[irezumi] châssis recalé sur le gabarit complet, recouvrement {score:.3f}")
	acc, score = art_fit.load(illustration.source("irezumi_accessoires"), gc.accessories_mask())
	print(f"[irezumi] lunette et chargeur recalés, recouvrement {score:.3f}")
	return body, illustration.prefilter(acc, METAL_TEXEL)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre IREZUMI sur les quatre matériaux de l'AWP."""
	body, acc = load_art()
	w = maps["WOOD"]
	w.height[:] = 0.0
	u, v = chassis_uv(w)
	put(w, 1.0, read_filtered(illustration.filtered(body), w, u, v))
	ui, vi = np.clip(u.astype(int), 0, gc.W - 1), np.clip(v.astype(int), 0, gc.H - 1)
	ink(w, HOLES[vi, ui] & (np.abs(w.n[:, 1]) < 0.5), WALL, ROUGH, 0.0)  # parois des trous

	a = maps["METAL_A"]
	put(a, a.is_("Magazine"), read(acc, *mag_uv(a)))

	b = maps["METAL_B"]
	x, z = b.p[:, 0], b.p[:, 2]
	busc = b.is_("Fittings") & (z > Z(392)) & (x > X(3190)) & (x <= X(3555))  # busc, plaque de couche laissée noire
	put(b, busc, read(illustration.prefilter(body, METAL_TEXEL), *busc_uv(b, busc)))

	s = maps["SCOPE"]
	xs, r = s.p[:, 0], np.hypot(s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, inside, BLACK, 0.55, 1.0)
	put(s, ~inside, read(acc, *scope_uv(s)))
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), VERMILION, 0.45, 0.0)
