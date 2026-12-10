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


BLADE_ARC = 3.6  # longueur de la lame le long de t (pouces, ordre de grandeur)


def scratches(rng, h, w, n, length, sx=1.0, sy=1.0):
	"""Cette méthode permet de tracer n rayures fines au hasard, dans tous les sens, sur une carte (h, w) dans [-1, 1]
	(numpy seul : Blender n'a pas Pillow)."""
	out = np.zeros((h, w))
	x0, y0 = rng.random(n) * w, rng.random(n) * h
	a = rng.random(n) * np.pi
	ln = length * (0.3 + rng.random(n))
	val = rng.choice([-1.0, 1.0], n) * (0.4 + 0.6 * rng.random(n))
	steps = int(length * 1.3) + 1
	for k in range(steps):
		s_ = k / steps
		xs = np.clip((x0 + np.cos(a) * ln * sx * s_).astype(int), 0, w - 1)
		ys = np.clip((y0 + np.sin(a) * ln * sy * s_).astype(int), 0, h - 1)
		keep = s_ * ln <= ln
		out[ys[keep], xs[keep]] = val[keep]
	return out


MARKING_PNG = os.path.join(os.path.dirname(os.path.abspath(globals().get("__file__", "make_textures.py"))), "marking.png")
MARKING_PX_PER_INCH = 900  # résolution de marking.png (make_marking.py)


def marking_layer():
	"""Cette méthode permet de charger les marquages (marking.png, dessiné par make_marking.py : Blender n'a pas de
	police) en RGBA (lignes de haut en bas) ; renvoie (rgba, pixels par pouce)."""
	path = globals().get("MARKING_PATH", MARKING_PNG)
	img = bpy.data.images.load(path, check_existing=True)
	w, h = img.size
	px = np.array(img.pixels[:], dtype=float).reshape(h, w, 4)[::-1]
	return px, MARKING_PX_PER_INCH


def stamp(color, metal, t, hgt, side_rows, center, layer, S, tip_left=True, up_spine=True):
	"""Cette méthode permet de poser les marquages sur une face de la lame : (t, hgt) -> repère de la vue de cette face
	(haut vers le dos). tip_left : face vue pointe à gauche (le texte se lit de la pointe vers la garde) ; sinon face
	vue pointe à droite (le texte se lit de la garde vers la pointe), pour qu'aucune face ne montre un texte en miroir ;
	up_spine : haut du texte vers le dos (sinon vers le tranchant : au repos en jeu, le tranchant est en haut)."""
	rgba = layer
	H, W = rgba.shape[:2]
	tc, hc = center
	x_in = (t - tc) * BLADE_ARC * (1 if tip_left else -1)
	y_in = hgt - hc
	px = np.round(W / 2 - x_in * S).astype(int)
	py = np.round(H / 2 - y_in * S * (1 if up_spine else -1)).astype(int)
	ok = side_rows & (px >= 0) & (px < W) & (py >= 0) & (py < H)
	a = np.zeros(t.shape)
	a[ok] = rgba[py[ok], px[ok], 3]
	for c in range(3):
		col = np.zeros(t.shape)
		col[ok] = rgba[py[ok], px[ok], c]
		color[..., c] = color[..., c] * (1 - a) + col * a
	metal *= 1 - a


def paint_blade(rng):
	"""Cette méthode permet de peindre la lame façon réf. de profil (R8) : acier stonewashed mat, marbré et rayé en tous
	sens ; plat sombre côté dos, grand biseau un peu plus clair qui s'éclaircit vers le fil, fil clair très fin, dos usé
	clair vers la pointe ; marquages près de la garde, lisibles sur les deux faces."""
	h, w = 1024, 2048
	half = h // 2
	t = np.broadcast_to(((np.arange(w) + 0.5) / w)[None, :], (h, w)).copy()
	hgt = np.broadcast_to((((np.arange(h) % half) + 0.5) / half * BLADE_H_MAX)[:, None], (h, w)).copy()
	prof = np.array(BLADE_PROFILE)
	blade_h = np.maximum(np.interp(t, prof[:, 0], prof[:, 1]), 1e-4)
	grind_h = np.interp(t, prof[:, 0], prof[:, 2])
	f = hgt / blade_h  # 0 au fil, 1 au dos
	blot = fbm(rng, h, w, 8, 22, 4) * 0.7 + fbm(rng, h, w, 30, 80, 3) * 0.3
	scr = scratches(rng, h, w, 9000, 26, 1.0, 1.4) + 0.6 * scratches(rng, h, w, 2500, 70)
	grit = rng.normal(0, 1, (h, w))
	grind = hgt < grind_h
	towards_edge = np.clip(1 - hgt / np.maximum(grind_h, 1e-4), 0, 1)
	v = np.where(grind, 0.33 + 0.09 * towards_edge**2, 0.25)
	v = v + 0.07 * blot + 0.09 * np.clip(scr, -1, 1) + 0.012 * grit
	edge = hgt < np.minimum(0.035, 0.08 * blade_h)
	v = np.where(edge, 0.62 + 0.03 * grit, v)
	spine = f > 0.955
	v = np.where(spine, 0.48 + 0.15 * t + 0.04 * blot, v)
	rough = 0.56 + 0.05 * blot - 0.04 * np.clip(scr, 0, 1) + 0.01 * grit
	rough = np.where(edge, 0.35, np.where(spine, 0.45, rough))
	metal = np.full((h, w), 0.35)
	color = v[..., None] * np.array([1.0, 0.955, 0.92])[None, None, :]
	left = (np.arange(h) >= half)[:, None] & np.ones((1, w), dtype=bool)  # face gauche : la vue de profil de la réf.
	layer, S = marking_layer()
	# face gauche : celle de la réf. de profil, texte lisible pointe à gauche (au repos en jeu, tranchant en haut, il est tête
	# en bas comme dans CS:GO). Face droite : lisible vue pointe à droite, dos en haut. Jamais en miroir.
	stamp(color, metal, t, hgt, left, (0.15, 0.85 * 0.98), layer, S)  # R10 : comme la réf. de profil (au repos : tête en bas, comme CS:GO)
	stamp(color, metal, t, hgt, ~left, (0.15, 0.85 * 0.98), layer, S, tip_left=False, up_spine=True)
	height = 0.0002 * blot + 0.00015 * np.clip(scr, -1, 1)
	return color, np.clip(rough, 0.2, 0.8), metal, height, BLADE_H_MAX / half


def paint_frame(rng):
	"""Cette méthode permet de peindre la soie et l'anneau : anneau en métal sombre mat (plus foncé que le manche), le reste
	de la soie (garde, dessous des plaquettes) de la teinte du manche."""
	h, w = 1024, 2048
	Y, Z = grid(FRAME_UV, w, h, True)
	d = np.hypot(Y - (-2.625), Z - 0.145)
	ring = d < 0.72
	blot = fbm(rng, h, w, 6, 12, 3)
	grit = rng.normal(0, 1, (h, w))
	v = np.where(ring, 0.20 + 0.02 * blot, 0.27 + 0.02 * blot) + 0.006 * grit
	color = v[..., None] * np.where(ring[..., None], np.array([0.96, 1.0, 1.06]), np.array([1.0, 0.96, 0.93]))
	rough = np.where(ring, 0.5, 0.75) + 0.02 * grit
	metal = np.where(ring, 0.5, 0.0)
	return color, np.clip(rough, 0.2, 0.9), metal, 0.0002 * blot, FRAME_UV[2] / (w // 2)


HANDLE_BASE = 0.265  # clarté du manche (sRGB), calée sur la réf. de profil (R12)
HANDLE_TINT = (1.0, 0.94, 0.89)  # teinte du manche : gris anthracite un peu chaud


def paint_scales(rng):
	"""Cette méthode permet de peindre le manche façon G10 de la réf. de profil (R10 : creux, éventail et plaque sont en
	relief dans le maillage, cf. build_scales) : gris anthracite mat, stries fines le long du manche, rainures nettes du
	panneau en éventail, quadrillage en pointes de diamant de la plaque, ombrage au fond des creux, point rouge."""
	n = 2048
	Y, Z = grid(SCALES_UV, n, n, False)
	px = SCALES_UV[2] / n
	wav = noise1d(rng, Y, 3) * 0.012
	# R11 : tissage G10 fin et discret, en losanges serrés (deux stries croisées), pas moitié moindre
	stripes = 0.5 * (np.sin((Z + 0.35 * Y + wav) / 0.016 * 2 * np.pi) + np.sin((Z - 0.35 * Y + wav) / 0.016 * 2 * np.pi))
	fan = inside_polygon(Y, Z, FAN_POLY)
	plate = inside_polygon(Y, Z, PLATE_POLY)
	fang = np.arctan2(Z - 0.20, Y - 1.60)  # R11 : rainures presque le long du manche, qui convergent vers le bas de la garde
	grooves = np.sign(np.sin(fang / 0.022 * 2 * np.pi)) * 0.8
	a, b = (Y + Z) / 0.045, (Y - Z) / 0.045
	knurl = 1 - 2 * np.maximum(np.abs(a - np.floor(a) - 0.5), np.abs(b - np.floor(b) - 0.5)) * 2  # pointes de diamant
	in_cups = np.zeros((n, n), dtype=bool)
	for cy, cz, a_, b_, _, ang in FINGER_CUPS:  # l'intérieur des creux prime sur la plaque et l'éventail (comme le maillage)
		t_ = np.radians(ang)
		u_ = ((Y - cy) * np.cos(t_) + (Z - cz) * np.sin(t_)) / a_
		v_ = (-(Y - cy) * np.sin(t_) + (Z - cz) * np.cos(t_)) / b_
		in_cups |= np.hypot(u_, v_) < 1.0
	plate = plate & ~in_cups
	fan = fan & ~in_cups
	ridge = np.where(fan, grooves, np.where(plate, knurl, stripes * 0.7))  # G10 lisible partout, sans dominer les reliefs (R12)
	facet = np.zeros((n, n), dtype=bool)
	zt = np.interp(Y, *zip(*sorted(outline_part(BACK))))
	facet = (Y > BACK_FACET[0]) & (Y < BACK_FACET[1]) & (zt - Z >= 0) & (zt - Z < BACK_FACET[2])
	ridge = np.where(facet, 0.0, ridge)
	cup = np.zeros((n, n))
	for c in FINGER_CUPS:
		cy, cz, a, b, _, ang = c
		t = np.radians(ang)
		dy, dz = Y - cy, Z - cz
		u, v = (dy * np.cos(t) + dz * np.sin(t)) / a, (-dy * np.sin(t) + dz * np.cos(t)) / b
		rise = np.clip((v + 0.55) / 0.8, 0, 1)
		cup = np.maximum(cup, np.clip((1.0 - np.hypot(u, v)) / 0.08, 0, 1) * rise)  # ombre du creux, qui s'efface vers le ventre
	blot = fbm(rng, n, n, 6, 6, 3)
	grit = rng.normal(0, 1, (n, n))
	v = HANDLE_BASE - 0.035 * fan + 0.035 * plate + 0.05 * facet + 0.05 * ridge * (1 - 0.2 * cup) - 0.06 * cup + 0.015 * blot + 0.008 * grit
	color = v[..., None] * np.array(HANDLE_TINT)[None, None, :]
	dot = np.hypot(Y - 0.84, Z - 1.10) < 0.035  # sur le G10 de la garde, devant le panneau (réf.)
	color[dot] = (0.55, 0.06, 0.05)
	rough = 0.78 - 0.05 * ridge + 0.02 * grit
	height = np.where(fan | plate, 0.005, 0.0032) * (ridge * 0.5 + 0.5) + 0.0003 * grit
	return color, np.clip(rough, 0.5, 0.9), np.zeros((n, n)), height, px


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
