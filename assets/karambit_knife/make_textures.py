"""Textures PBR du karambit (Color, Rough, Metal, Normal en PNG) peintes par script, puis branchées aux matériaux Blender.

À lancer dans Blender APRÈS build_karambit.py (même espace de noms : `exec` des deux fichiers, avec `TEX_DIR` défini).
Peint en coordonnées réelles (pouces) : projections planes de build_karambit.py (FRAME_UV, SCALES_UV), lame dépliée
en bande (BLADE_PROFILE, BLADE_H_MAX). Valeurs PBR de la M9 (docs/assets.md) : métal 0 ou 1, rugosité 0,3-0,4 pour la lame, 0,45 pour la soie,
plaquettes non métal à 0,7. Les PNG sont en sRGB direct ; normales Y vers le haut (OpenGL).
"""

import os

import bpy
import numpy as np

SEED = 11
DIAMOND_PERIOD = 0.085  # pas des pointes de diamant des plaquettes (pouces)
DIAMOND_DEPTH = 0.03  # hauteur d'une pointe (pouces)


def upsample(a, h, w):
	"""Cette méthode permet d'agrandir une grille de bruit a en (h, w) par interpolation bilinéaire."""
	gh, gw = a.shape
	ys = np.linspace(0, gh - 1, h)
	xs = np.linspace(0, gw - 1, w)
	y0 = np.floor(ys).astype(int)
	x0 = np.floor(xs).astype(int)
	y1 = np.minimum(y0 + 1, gh - 1)
	x1 = np.minimum(x0 + 1, gw - 1)
	fy = (ys - y0)[:, None]
	fx = (xs - x0)[None, :]
	top = a[y0][:, x0] * (1 - fx) + a[y0][:, x1] * fx
	bot = a[y1][:, x0] * (1 - fx) + a[y1][:, x1] * fx
	return top * (1 - fy) + bot * fy


def fbm(rng, h, w, gh, gw, octaves=4):
	"""Cette méthode permet de produire un bruit fractal dans [-1, 1] de taille (h, w) à partir d'une grille de base (gh, gw)."""
	out = np.zeros((h, w))
	amp, tot = 1.0, 0.0
	for o in range(octaves):
		grid = rng.random((max(2, gh * 2**o), max(2, gw * 2**o)))
		out += amp * upsample(grid, h, w)
		tot += amp
		amp *= 0.5
	return (out / tot) * 2.0 - 1.0


def noise1d(rng, x, freq, octaves=3):
	"""Cette méthode permet de lire un bruit 1D lissé dans [-1, 1] aux positions x (pouces), freq = nombre de valeurs par pouce."""
	lo, hi = float(x.min()), float(x.max())
	out = np.zeros_like(x)
	amp, tot = 1.0, 0.0
	for o in range(octaves):
		f = freq * 2**o
		grid = np.arange(lo - 1 / f, hi + 2 / f, 1 / f)
		out += amp * np.interp(x, grid, rng.random(len(grid)))
		tot += amp
		amp *= 0.5
	return (out / tot) * 2.0 - 1.0


def normal_from_height(height, px_size):
	"""Cette méthode permet de calculer une carte de normales (RGB, 0 à 1) depuis une hauteur en pouces, px_size pouces par pixel."""
	dy, dx = np.gradient(height, px_size)
	nx, ny, nz = -dx, -dy, np.ones_like(height)
	n = np.sqrt(nx**2 + ny**2 + nz**2)
	return np.stack([nx / n * 0.5 + 0.5, ny / n * 0.5 + 0.5, nz / n * 0.5 + 0.5], axis=-1)


def gray(a):
	"""Cette méthode permet de convertir une carte (h, w) en RGB gris."""
	a = np.clip(a, 0.0, 1.0)
	return np.stack([a, a, a], axis=-1)


def box_blur(a, r):
	"""Cette méthode permet de flouter a par une moyenne glissante carrée de rayon r pixels (sommes cumulées)."""
	for axis in (0, 1):
		p = np.pad(a, [(r + 1, r) if ax == axis else (0, 0) for ax in (0, 1)], mode="edge")
		c = np.cumsum(p, axis=axis)
		a = (np.take(c, range(2 * r + 1, c.shape[axis]), axis=axis) - np.take(c, range(0, c.shape[axis] - 2 * r - 1), axis=axis)) / (2 * r + 1)
	return a


def inside_polygon(Y, Z, poly):
	"""Cette méthode permet de savoir quels points (Y, Z) sont dans le polygone poly (règle pair-impair)."""
	inside = np.zeros(Y.shape, dtype=bool)
	n = len(poly)
	for i in range(n):
		(y0, z0), (y1, z1) = poly[i], poly[(i + 1) % n]
		if z0 == z1:
			continue
		cross = ((z0 > Z) != (z1 > Z)) & (Y < y0 + (Z - z0) * (y1 - y0) / (z1 - z0))
		inside ^= cross
	return inside


def grid(box, w, h, split):
	"""Cette méthode permet de donner les coordonnées (Y, Z) en pouces de chaque pixel d'une texture projetée sur box."""
	y0, z0, size = box
	cols = np.arange(w)
	half = w // 2 if split else w
	uu = ((cols % half) + 0.5) / half
	Y = np.broadcast_to((y0 + uu * size)[None, :], (h, w))
	Z = np.broadcast_to((z0 + (np.arange(h) + 0.5) / h * size)[:, None], (h, w))
	return Y, Z


def paint_blade(rng):
	"""Cette méthode permet de peindre la lame (dépliée en bande, cf. uv_blade) : plat satiné brossé dans le sens de la
	lame, biseau poli rayé en travers, micro-biseau clair au tranchant (métal 1, rugosité 0,25-0,4)."""
	h, w = 1024, 2048
	half = h // 2
	t = np.broadcast_to(((np.arange(w) + 0.5) / w)[None, :], (h, w))
	hgt = np.broadcast_to((((np.arange(h) % half) + 0.5) / half * BLADE_H_MAX)[:, None], (h, w))  # au-dessus du tranchant
	prof = np.array(BLADE_PROFILE)
	blade_h = np.interp(t, prof[:, 0], prof[:, 1])
	grind_h = np.interp(t, prof[:, 0], prof[:, 2])  # limite du biseau, courbe de plongée comprise
	arc = t * 3.6  # abscisse le long de la lame (pouces, ordre de grandeur)
	along = noise1d(rng, hgt, 260) * 0.7 + noise1d(rng, hgt, 40) * 0.3  # stries dans le sens de la lame
	across = noise1d(rng, arc, 300) * 0.7 + noise1d(rng, arc, 50) * 0.3  # stries de meule en travers du biseau
	grit = rng.normal(0, 1, (h, w))
	blotch = fbm(rng, h, w, 6, 12, 3)
	bevel = hgt < grind_h
	micro = hgt < 0.03
	v = np.where(bevel, 0.64 + 0.035 * across, 0.51 + 0.04 * along) + 0.02 * blotch + 0.008 * grit
	v = np.where(micro, 0.74, v)
	rough = np.where(bevel, 0.27 + 0.03 * across, 0.37 + 0.04 * along) + 0.02 * blotch + 0.01 * grit
	rough = np.where(micro, 0.22, rough)
	color = v[..., None] * np.array([1.0, 1.01, 1.025])[None, None, :]
	height = np.where(bevel, 0.0003 * across, 0.0004 * along)
	metal = np.ones((h, w))
	return color, np.clip(rough, 0.15, 0.6), metal, height, BLADE_H_MAX / half


def paint_frame(rng):
	"""Cette méthode permet de peindre la soie, l'anneau et les vis dans le même acier que le plat de la lame (même teinte,
	même rugosité 0,37), brossé dans le sens du manche : au pied de la lame, seul le sens du brossage change."""
	h, w = 1024, 2048
	_, Z = grid(FRAME_UV, w, h, True)
	along = noise1d(rng, Z, 260) * 0.7 + noise1d(rng, Z, 40) * 0.3  # stries dans le sens du manche (fonction de z)
	grit = rng.normal(0, 1, (h, w))
	blotch = fbm(rng, h, w, 6, 12, 3)
	v = 0.51 + 0.04 * along + 0.02 * blotch + 0.008 * grit
	color = v[..., None] * np.array([1.0, 1.01, 1.025])[None, None, :]
	rough = 0.37 + 0.04 * along + 0.02 * blotch + 0.01 * grit
	height = 0.0004 * along
	return color, np.clip(rough, 0.15, 0.6), np.ones((h, w)), height, FRAME_UV[2] / (w // 2)


def paint_scales(rng):
	"""Cette méthode permet de peindre les plaquettes : noir mat non métal, panneau de pointes de diamant régulières bordé de
	lisse (relief porté par la carte de normales, pointes un peu polies)."""
	n = 1024
	Y, Z = grid(SCALES_UV, n, n, False)
	panel = inside_polygon(Y, Z, offset_outline(scales_outline(), 0.15)).astype(float)
	px = SCALES_UV[2] / n
	panel = box_blur(panel, max(1, round(0.02 / px)))
	a = (Y + Z) / DIAMOND_PERIOD
	b = (Y - Z) / DIAMOND_PERIOD
	pyr = 0.5 - np.maximum(np.abs(a - np.floor(a) - 0.5), np.abs(b - np.floor(b) - 0.5))  # 0 au creux, 0,5 en pointe
	peak = np.clip(pyr * 2, 0, 1) * panel
	height = DIAMOND_DEPTH * 2 * pyr * panel
	grit = rng.normal(0, 1, (n, n))
	v = 0.055 + 0.03 * peak**4 + 0.004 * grit
	color = v[..., None] * np.array([1.0, 1.0, 1.05])[None, None, :]
	rough = 0.70 - 0.10 * peak**4 + 0.02 * grit
	return color, np.clip(rough, 0.4, 0.85), np.zeros((n, n)), height + 0.0003 * grit, px


def save_png(name, rgb):
	"""Cette méthode permet d'écrire un tableau RGB (h, w, 3) en PNG dans TEX_DIR, sans conversion de couleur, et renvoie le chemin."""
	h, w, _ = rgb.shape
	img = bpy.data.images.new(name, w, h, alpha=False)
	img.colorspace_settings.name = "Non-Color"
	rgba = np.concatenate([np.clip(rgb, 0, 1), np.ones((h, w, 1))], axis=-1)
	img.pixels.foreach_set(rgba.astype(np.float32).ravel())
	img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
	img.file_format = "PNG"
	img.save()
	bpy.data.images.remove(img)
	return os.path.join(TEX_DIR, name + ".png")


def link_material(name, paths):
	"""Cette méthode permet de brancher Color, Rough, Metal et Normal (fichiers PNG) sur le matériau name, pour l'aperçu Blender."""
	mat = bpy.data.materials[name]
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
	for old in [n for n in nt.nodes if n.type in ("TEX_IMAGE", "NORMAL_MAP")]:
		nt.nodes.remove(old)

	def tex(path, srgb):
		img = bpy.data.images.load(path, check_existing=True)
		img.reload()
		img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
		node = nt.nodes.new("ShaderNodeTexImage")
		node.image = img
		return node

	color = tex(paths["Color"], True)
	nt.links.new(color.outputs["Color"], bsdf.inputs["Base Color"])
	nt.links.new(tex(paths["Rough"], False).outputs["Color"], bsdf.inputs["Roughness"])
	nt.links.new(tex(paths["Metal"], False).outputs["Color"], bsdf.inputs["Metallic"])
	nmap = nt.nodes.new("ShaderNodeNormalMap")
	nt.links.new(tex(paths["Normal"], False).outputs["Color"], nmap.inputs["Color"])
	nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
	nt.nodes.active = color


def main_textures():
	"""Cette méthode permet de peindre, d'écrire et de brancher les textures des trois matériaux du karambit."""
	os.makedirs(TEX_DIR, exist_ok=True)
	rng = np.random.default_rng(SEED)
	jobs = [
		("Karambit_BladeSteel", "Blade", paint_blade(rng)),
		("Karambit_FrameSteel", "Frame", paint_frame(rng)),
		("Karambit_Scales", "Scales", paint_scales(rng)),
	]
	for mat_name, part, (color, rough, metal, height, px) in jobs:
		paths = {
			"Color": save_png(f"Karambit_{part}_Color", color),
			"Rough": save_png(f"Karambit_{part}_Rough", gray(rough)),
			"Metal": save_png(f"Karambit_{part}_Metal", gray(metal)),
			"Normal": save_png(f"Karambit_{part}_Normal", normal_from_height(height, px)),
		}
		link_material(mat_name, paths)
		print(part, {k: os.path.basename(p) for k, p in paths.items()})


main_textures()
