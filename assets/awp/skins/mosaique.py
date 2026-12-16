"""MOSAÏQUE (#771, légendaire de l'AWP, en réserve) : mosaïque byzantine de Ravenne, un paon qui boit à un canthare,
sa traîne ocellée sur toute la crosse, un rinceau de vigne le long du garde-main, sur fond de tesselles d'or.
Illustrations peintes par un modèle d'image sur les gabarits complets (`gabarit_complet.py`), comme IREZUMI :
`art/mosaique.png` (flanc, avec dessus, dessous et intérieur des trous dépliés tout autour) et
`art/mosaique_accessoires.png` (lunette déroulée, flanc du chargeur) ; brief `art/mosaique.brief.md`.

Corrections de l'image avant lecture : le modèle a cerné tout le gabarit d'une rangée de tesselles bleu nuit (bord
extérieur de la bande = milieu du dessus et du dessous, tour du trou octogonal, cadre de la lunette et du chargeur) ;
elle est remplacée par le reflet de l'or uni juste à l'intérieur, sinon un liseré sombre court sur chaque arête. La
ligne de sol verte qui déborde sous le paon dans la bande du dessous est recouverte d'or, et les bords haut et bas de
la lunette (le dessous du tube) sont raccordés. Seules les tesselles d'or reflètent (métal) ; joints, cernes et
motifs colorés restent mats. Reflet franc retenu (variante B de l'étape 1 ; la variante A, métal 0,6 et rugosité 0,5,
faisait peinture ocre en jeu) ; `MOSAIQUE_VARIANT=A` la refait pour comparer.
"""

import os

import numpy as np
from PIL import Image
from scipy import ndimage

import illustration  # avant art_fit : met tools/skins dans le chemin
import art_fit  # noqa: I001
import gabarit_complet as gc
import irezumi as iz  # même placement des texels sur les gabarits complets
from common import X, Z, mt, mt_px, mt_py
from common import paint as ink

VARIANTS = {"A": (0.6, 0.50), "B": (1.0, 0.28)}  # tesselles d'or : (métal, rugosité)
GOLD_METAL, GOLD_ROUGH = VARIANTS[os.environ.get("MOSAIQUE_VARIANT", "B")]
# Dessous du chargeur : la tige et les barbes de la plume (colonnes 384 à 520 du gabarit) repliées y faisaient un
# losange vert ; toute la face lit les colonnes d'or uni du bas du chargeur (300 à 372, or ≥ 0,94 hors joints, mesuré).
GOLD_COLUMNS = (302, 370)
ROUGH = 0.7  # smalti colorés, marbre et joints : mats
BLACK = (0.03, 0.025, 0.022)  # intérieur des lentilles
GOLD = (0.80, 0.62, 0.27)  # bagues de la lunette : or uni
EDGE_BODY = 24  # profondeur de la rangée sombre depuis le contour du gabarit complet (px, mesurée : 2 à 20 du dessin)
EDGE_ACC = 18  # idem sur les accessoires (0 à 14)
GROUND_BOX = (880, 490, 1210, 545)  # débord de la ligne de sol verte dans la bande du dessous (px du gabarit)
SEAM = 40  # hauteur du raccord des bords haut et bas de la lunette (px)
GOLD_MIN_AREA = 20000  # surface minimale d'un fond d'or (px) : les ocelles ambrées et les pattes restent mates


def fitted(name, target, deform=False):
	"""Cette méthode permet de recaler une illustration sur son gabarit sans prolonger ses couleurs (les corrections
	se font avant), et renvoie l'image (H x W x 3, 0 à 1) et son recouvrement."""
	img = Image.open(illustration.source(name)).convert("RGB")
	params, score = art_fit.fit(img, target)
	rgb = np.asarray(art_fit.warp(img, params, target.shape[::-1]), np.float64) / 255
	if deform:
		rgb = art_fit.refine(rgb, target)
		score = art_fit.overlap(rgb, target)
	return rgb, score


def mirror_edge(rgb, target, width):
	"""Cette méthode permet de remplacer la rangée de tesselles sombres posée au bord du gabarit par le reflet de l'or
	juste à l'intérieur : un pixel à la profondeur d < width (comptée depuis le contour du gabarit, pas du dessin, dont
	les joints clairs et les blancs intérieurs feraient des trous) lit celui à 2 x width - d, le long de la normale."""
	d = ndimage.distance_transform_edt(target)
	sdf = ndimage.gaussian_filter(d - ndimage.distance_transform_edt(~target), 4.0)
	gy, gx = np.gradient(sdf)  # normale vers l'intérieur, lissée (le plus proche voisin extérieur est en escalier)
	sel = target & (d < width)
	ys, xs = np.nonzero(sel)
	ny, nx = gy[sel], gx[sel]
	norm = np.maximum(np.hypot(ny, nx), 1e-6)
	shift = 2 * width - 2 * d[sel] + 1
	sy = np.clip(ys + ny / norm * shift, 0, rgb.shape[0] - 1)
	sx = np.clip(xs + nx / norm * shift, 0, rgb.shape[1] - 1)
	out = rgb.copy()
	for c in range(3):
		out[ys, xs, c] = ndimage.map_coordinates(rgb[..., c], [sy, sx], order=1)
	return out


def fill_outside(img, target):
	"""Cette méthode permet de prolonger une image du gabarit hors de son contour (chaque pixel extérieur prend la valeur
	du pixel intérieur le plus proche), pour que les texels lus sur le bord ne voient ni blanc ni rangée sombre."""
	_, idx = ndimage.distance_transform_edt(~target, return_indices=True)
	return img[idx[0], idx[1]]


def fix_ground(rgb, ring):
	"""Cette méthode permet de recouvrir d'or la ligne de sol verte là où elle déborde dans la bande du dessous : par
	colonne, les pixels verts lisent leur reflet sous le bas du vert (pas de cassure de rangée au raccord)."""
	x0, y0, x1, y1 = GROUND_BOX
	box = np.zeros(ring.shape, bool)
	box[y0:y1, x0:x1] = True
	green = ndimage.binary_dilation((rgb[..., 1] > rgb[..., 0] + 0.02) & box & ring, iterations=3) & ring & box
	ys, xs = np.nonzero(green)
	bottom = np.zeros(ring.shape[1], int)
	np.maximum.at(bottom, xs, ys)
	out = rgb.copy()
	out[ys, xs] = rgb[np.clip(2 * (bottom[xs] + 1) - ys, 0, rgb.shape[0] - 1), xs]
	print(f"[mosaique] ligne de sol : {len(ys)} px recouverts d'or dans la bande du dessous")
	return out


def seam_scope(rgb):
	"""Cette méthode permet de raccorder les bords haut et bas de la lunette déroulée (tous deux le dessous du tube) :
	près du bord bas, l'image passe en fondu au reflet du bord haut, si bien que les deux bords lisent la même rangée."""
	x0, y0, x1, y1 = gc.SCOPE_BOX
	out = rgb.copy()
	for k in range(SEAM):
		w = 0.5 - 0.5 * np.cos(np.pi * k / SEAM)  # 0 au bord, 1 à SEAM px
		top, bottom = rgb[y0 + k, x0:x1], rgb[y1 - 1 - k, x0:x1]
		out[y1 - 1 - k, x0:x1] = top * (1 - w) + bottom * w
	return out


def gold_mask(rgb, inside):
	"""Cette méthode permet de détecter les tesselles d'or (pas les joints gris clair) du fond : teinte or saturée,
	réunie en grandes plages ; les petits ors cernés (ocelles ambrées, pattes) restent mats."""
	r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
	mx, mn = rgb.max(2), rgb.min(2)
	sat = (mx - mn) / np.maximum(mx, 1e-6)
	hue = np.degrees(np.arctan2(np.sqrt(3) * (g - b), 2 * r - g - b)) % 360
	gold = inside & (hue > 33) & (hue < 60) & (sat > 0.35) & (mx > 0.42) & (r >= g)
	lab, n = ndimage.label(ndimage.binary_closing(gold, iterations=4))
	area = ndimage.sum(np.ones_like(lab), lab, index=np.arange(1, n + 1))
	keep = np.zeros(n + 1, bool)
	keep[1:] = area >= GOLD_MIN_AREA
	return (gold & keep[lab]).astype(np.float64)


def load_art():
	"""Cette méthode permet de charger, recaler et corriger les deux illustrations, puis de calculer leurs masques
	d'or ; renvoie (couleurs, or) pour le châssis et pour les accessoires."""
	side, ring = gc.chassis_mask()
	body, score = fitted("mosaique", side | ring, deform=True)
	print(f"[mosaique] châssis recalé sur le gabarit complet, recouvrement {score:.3f}")
	body = fill_outside(fix_ground(mirror_edge(body, side | ring, EDGE_BODY), ring), side | ring)
	acc, score = fitted("mosaique_accessoires", gc.accessories_mask())
	print(f"[mosaique] lunette et chargeur recalés, recouvrement {score:.3f}")
	acc_box = gc.accessories_mask()
	acc = fill_outside(seam_scope(mirror_edge(acc, acc_box, EDGE_ACC)), acc_box)
	body_gold = fill_outside(gold_mask(body, side | ring), side | ring)
	acc_gold = fill_outside(gold_mask(acc, acc_box), acc_box)
	debug = os.environ.get("MOSAIQUE_DEBUG")
	if debug:
		for name, img in (("body", body), ("acc", acc)):
			Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).save(os.path.join(debug, f"{name}_fixed.png"))
		for name, gm in (("body", body_gold), ("acc", acc_gold)):
			Image.fromarray((gm * 255).astype(np.uint8)).save(os.path.join(debug, f"{name}_gold.png"))
	print(f"[mosaique] or : {body_gold[side | ring].mean():.2f} du châssis, réglage métal {GOLD_METAL} rugosité {GOLD_ROUGH}")
	return body, body_gold, acc, acc_gold


def put(m, sel, col, gold):
	"""Cette méthode permet de poser les couleurs lues par texel avec une opacité sel : or métallique selon gold (0 à
	1 par texel), le reste en smalti mat non métallique."""
	ao = 0.88 + 0.12 * np.clip(m.ao, 0, 1)
	a = np.clip(np.broadcast_to(sel, m.rough.shape).astype(np.float64), 0, 1)
	g = np.clip(gold, 0, 1)
	m.color = m.color * (1 - a[:, None]) + col * ao[:, None] * a[:, None]
	m.metal = m.metal * (1 - a) + GOLD_METAL * g * a
	m.rough = m.rough * (1 - a) + (ROUGH * (1 - g) + GOLD_ROUGH * g) * a


def mag_uv(a, sel):
	"""Cette méthode permet de placer le chargeur sur son flanc dessiné : flancs projetés de profil, faces de bout et de
	dessous repliées vers l'intérieur du dessin d'autant qu'elles s'éloignent du flanc (sinon la dernière rangée s'étire
	en rayures sur toute la face)."""
	x0, y0, x1, y1 = gc.MAG_BOX
	u = x0 + (mt_px(a.p[:, 0]) - gc.MAG_PX[0]) * gc.SCALE
	v = y0 + (mt_py(a.p[:, 2]) - gc.MAG_PX[2]) * gc.SCALE
	ay = np.abs(a.p[:, 1])
	half = float(ay[sel].max()) if sel.any() else 0.0
	nx, nz = a.n[:, 0], a.n[:, 2]
	norm = np.hypot(nx, nz)
	d = np.clip(half - ay, 0, half) * gc.GAB_PER_UNIT * (norm > 0.5)
	safe = np.maximum(norm, 1e-3)
	u, v = u - nx / safe * d, v + nz / safe * d  # vers l'intérieur (image : y vers le bas)
	g0, g1 = GOLD_COLUMNS
	bottom = (nz / safe < -0.5) & (norm > 0.5)
	t = np.mod(u - g0, 2 * (g1 - g0))
	u = np.where(bottom, g0 + (g1 - g0) - np.abs(t - (g1 - g0)), u)  # or uni, en reflets alternés le long de la face
	return np.clip(u, x0, x1 - 1), np.clip(v, y0, y1 - 1)


def rgb3(mask):
	"""Cette méthode permet d'étendre un masque (H x W) en image à trois canaux, pour le lire comme les couleurs."""
	return np.repeat(mask[..., None], 3, axis=2)


def paint(maps, cv):  # point d'entrée attendu par paint.py
	"""Cette méthode permet de peindre MOSAÏQUE sur les quatre matériaux de l'AWP."""
	body, body_gold, acc, acc_gold = load_art()
	metal_px = iz.METAL_TEXEL

	w = maps["WOOD"]
	w.height[:] = 0.0
	u, v = iz.chassis_uv(w)
	col = iz.read_filtered(illustration.filtered(body), w, u, v)
	gold = iz.read_filtered(illustration.filtered(rgb3(body_gold)), w, u, v)[:, 0]
	put(w, 1.0, col, gold)

	accf, accg = illustration.prefilter(acc, metal_px), illustration.prefilter(rgb3(acc_gold), metal_px)
	a = maps["METAL_A"]
	mag = a.is_("Magazine")
	mu, mv = mag_uv(a, mag)
	put(a, mag, iz.read(accf, mu, mv), iz.read(accg, mu, mv)[:, 0])

	b = maps["METAL_B"]
	x, z = b.p[:, 0], b.p[:, 2]
	busc = b.is_("Fittings") & (z > Z(392)) & (x > X(3190)) & (x <= X(3555))  # busc, plaque de couche laissée noire
	bu, bv = iz.busc_uv(b, busc)
	bodyf, bodyg = illustration.prefilter(body, metal_px), illustration.prefilter(rgb3(body_gold), metal_px)
	put(b, busc, iz.read(bodyf, bu, bv), iz.read(bodyg, bu, bv)[:, 0])

	s = maps["SCOPE"]
	xs, r = s.p[:, 0], np.hypot(s.p[:, 1], s.p[:, 2] - mt.SCOPE_Z)
	inside = ((xs < X(1888)) & (r < 0.1885)) | ((xs > X(2928)) & (r < 0.1055))
	ink(s, inside, BLACK, 0.55, 1.0)
	su, sv = iz.scope_uv(s)
	put(s, ~inside, iz.read(accf, su, sv), iz.read(accg, su, sv)[:, 0])
	for x0 in (X(1900), X(2880)):
		ink(s, ~inside & (np.abs(xs - x0) < 0.008), GOLD, GOLD_ROUGH, GOLD_METAL)
