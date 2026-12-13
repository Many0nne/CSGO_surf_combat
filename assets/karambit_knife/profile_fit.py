# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
"""Compare le profil (silhouette sur le plan y, z) du karambit à celui du modèle de référence, à la même échelle.

Les triangles projetés viennent de `dump_tris.py` (Blender, .npy de forme (N, 3, 2), en pouces).
  uv run profile_fit.py grid <ref.npy> <sortie.png>                     silhouette de la référence + grille en pouces
  uv run profile_fit.py compare <ref.npy> <notre.npy> <sortie.png> [masque_zones]
La référence est placée dans notre repère par REF_TRANSFORM (rotation en degrés, translation en pouces) : les deux
contours sont extraits à 400 px/po, l'écart est mesuré dans les deux sens (distance de chaque point d'un contour au plus
proche de l'autre) et donné en mm (max, moyenne, 95e centile). Les zones de détail propres à chaque dessin (crans du dos,
ergot de l'anneau) peuvent être exclues de la mesure : elles sont listées dans EXCLUDE (rectangles y0, z0, y1, z1).
"""

import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.spatial import cKDTree
from skimage import measure

PX = 400  # pixels par pouce
REF_TRANSFORM = (0.0, 0.0, 0.0)  # (angle °, dy, dz) : repère de la référence -> repère du karambit
EXCLUDE = []  # zones (y0, z0, y1, z1) où les deux dessins diffèrent volontairement


def transform(tris, t):
	"""Cette méthode permet d'appliquer une rotation (degrés) puis une translation (dy, dz) aux points (y, z)."""
	a = math.radians(t[0])
	r = np.array([[math.cos(a), -math.sin(a)], [math.sin(a), math.cos(a)]])
	return tris @ r.T + np.array(t[1:])


def rasterize(tris, bounds):
	"""Cette méthode permet de remplir les triangles dans un masque booléen couvrant bounds (y0, z0, y1, z1), z vers le haut."""
	y0, z0, y1, z1 = bounds
	w, h = int((y1 - y0) * PX), int((z1 - z0) * PX)
	img = Image.new("1", (w, h), 0)
	d = ImageDraw.Draw(img)
	for t in tris:
		d.polygon([((y - y0) * PX, (z1 - z) * PX) for y, z in t], fill=1)
	return np.array(img)


def contours(mask, bounds):
	"""Cette méthode permet d'extraire les contours (extérieur et trous) du masque, en pouces dans le repère y, z."""
	y0, _, _, z1 = bounds
	out = []
	for c in measure.find_contours(np.pad(mask, 1).astype(float), 0.5):
		r, col = c[:, 0] - 1, c[:, 1] - 1
		out.append(np.stack([y0 + col / PX, z1 - r / PX], axis=1))
	return out


def excluded(pts):
	"""Cette méthode permet de marquer les points qui tombent dans une zone exclue de la mesure."""
	m = np.zeros(len(pts), dtype=bool)
	for y0, z0, y1, z1 in EXCLUDE:
		m |= (pts[:, 0] >= y0) & (pts[:, 0] <= y1) & (pts[:, 1] >= z0) & (pts[:, 1] <= z1)
	return m


def bounds_of(*arrs):
	"""Cette méthode permet de donner une boîte commune (avec marge) à plusieurs nuages de triangles."""
	p = np.concatenate([a.reshape(-1, 2) for a in arrs])
	return (p[:, 0].min() - 0.3, p[:, 1].min() - 0.3, p[:, 0].max() + 0.3, p[:, 1].max() + 0.3)


def draw_grid(img, bounds, step=0.5):
	"""Cette méthode permet de tracer une grille en pouces (traits pleins aux entiers) avec les graduations."""
	y0, z0, y1, z1 = bounds
	d = ImageDraw.Draw(img)
	font = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 22)
	v = math.floor(y0 / step) * step
	while v <= y1:
		x = (v - y0) * PX
		d.line([(x, 0), (x, img.height)], fill=(150, 150, 210) if abs(v - round(v)) < 1e-6 else (210, 210, 235), width=1)
		if abs(v - round(v)) < 1e-6:
			d.text((x + 3, 3), f"y={v:g}", fill=(60, 60, 160), font=font)
		v += step
	v = math.floor(z0 / step) * step
	while v <= z1:
		yy = (z1 - v) * PX
		d.line([(0, yy), (img.width, yy)], fill=(150, 150, 210) if abs(v - round(v)) < 1e-6 else (210, 210, 235), width=1)
		if abs(v - round(v)) < 1e-6:
			d.text((3, yy + 3), f"z={v:g}", fill=(60, 60, 160), font=font)
		v += step


def cmd_grid(ref_path, out):
	"""Cette méthode permet de dessiner la silhouette de la référence placée dans notre repère, sur une grille en pouces."""
	ref = transform(np.load(ref_path), REF_TRANSFORM)
	b = bounds_of(ref)
	mask = rasterize(ref, b)
	img = Image.new("RGB", mask.shape[::-1], (255, 255, 255))
	img.paste((120, 120, 120), mask=Image.fromarray(mask.astype(np.uint8) * 255))
	draw_grid(img, b, 0.25)
	img.save(out)
	print(out)


def cmd_compare(ref_path, ours_path, out):
	"""Cette méthode permet de superposer notre silhouette (gris) et le contour de la référence (rouge) et de mesurer l'écart."""
	ref = transform(np.load(ref_path), REF_TRANSFORM)
	ours = np.load(ours_path)
	b = bounds_of(ref, ours)
	m_ref, m_ours = rasterize(ref, b), rasterize(ours, b)
	c_ref = np.concatenate(contours(m_ref, b))
	c_ours = np.concatenate(contours(m_ours, b))
	d1 = cKDTree(c_ref).query(c_ours)[0]
	d2 = cKDTree(c_ours).query(c_ref)[0]
	keep1, keep2 = ~excluded(c_ours), ~excluded(c_ref)
	d = np.concatenate([d1[keep1], d2[keep2]]) * 25.4
	stats = f"ecart contour (mm) : max {d.max():.2f}  moyenne {d.mean():.2f}  95e centile {np.percentile(d, 95):.2f}"
	print(stats)
	img = Image.new("RGB", m_ours.shape[::-1], (236, 237, 240))
	img.paste((125, 127, 132), mask=Image.fromarray(m_ours.astype(np.uint8) * 255))
	draw_grid(img, b, 0.5)
	dr = ImageDraw.Draw(img)
	y0, _, _, z1 = b
	for c in contours(m_ref, b):
		dr.line([((y - y0) * PX, (z1 - z) * PX) for y, z in c], fill=(225, 30, 30), width=3)
	# Points où l'écart dépasse 2 mm : repérés en jaune.
	bad = c_ours[(d1 * 25.4 > 2.0) & keep1]
	for y, z in bad[:: max(1, len(bad) // 400)]:
		x, yy = (y - y0) * PX, (z1 - z) * PX
		dr.ellipse([x - 4, yy - 4, x + 4, yy + 4], outline=(255, 200, 0), width=2)
	for y0e, z0e, y1e, z1e in EXCLUDE:
		dr.rectangle([(y0e - y0) * PX, (z1 - z1e) * PX, (y1e - y0) * PX, (z1 - z0e) * PX], outline=(40, 140, 220), width=2)
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 34)
	dr.text((20, img.height - 50), stats + "   (gris : notre karambit, rouge : k4p1, jaune : > 2 mm, bleu : zone de detail exclue)", fill=(20, 20, 20), font=font)
	img.save(out)
	print(out)
	return d


if sys.argv[1] == "grid":
	cmd_grid(sys.argv[2], sys.argv[3])
else:
	cmd_compare(sys.argv[2], sys.argv[3], sys.argv[4])
