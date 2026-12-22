# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Peint les cartes d'origine du karambit CS:GO (#695) : aspect relevé à l'œil sur le profil de référence, sans copier d'image.

  uv run assets/karambit_knife/csgo_textures.py <cuisson> <couteau_zones.json> <sortie>

<cuisson> : tools/skins/bake_maps.py sur le .glb de csgo_import.py ; <couteau_zones.json> : écrit à côté de ce .glb.
Sorties 1024² : BLADE_* (lame, anneau) et GRIP_* (manche, panneaux) × Color, Rough, Metal, Normal (OpenGL, Y vers le haut).
Tout motif est calculé depuis la position 3D du texel, donc continu d'un îlot à l'autre.
"""

import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates

BAKE, ZONES, OUT = sys.argv[1:4]
HERE = os.path.dirname(os.path.abspath(__file__))
RES, SS = 1024, 4
# Couleurs (sRGB) : réglées pour que la capture Studio de profil, dos au soleil du jeu (17 h 54, lumière chaude), donne
# les teintes mesurées sur la référence ; vues hors du jeu, elles tirent donc un peu vers le vert
PLAT, CREUX, GORGE = (78, 79, 74), (66, 67, 62), (71, 72, 67)
BISEAU, FIL, TRANCHANT = (176, 176, 160), (222, 219, 211), (128, 129, 121)
ANNEAU, ANNEAU_ARETE = (54, 52, 48), (108, 105, 98)
MANCHE, DENT, STRIE, STRIE_FOND, QUADRILLE = (106, 109, 103), (104, 110, 108), (111, 117, 113), (68, 68, 63), (104, 104, 97)
METAL = {"plat": 0.25, "creux": 0.25, "gorge": 0.25, "biseau": 0.35, "fil": 0.5, "tranchant": 0.3}
ROUGH = {"plat": 0.46, "creux": 0.42, "gorge": 0.46, "biseau": 0.36, "fil": 0.26, "tranchant": 0.36}
COLOR = {"plat": PLAT, "creux": CREUX, "gorge": GORGE, "biseau": BISEAU, "fil": FIL, "tranchant": TRANCHANT}
CELL = (0.0245, 0.0118)  # maille du grain du manche, en studs (le long du manche, en travers)
# Similitude entre l'image de profil (1200 x 628) et le couteau : pointe et ergot, en pixels et en (y, z)
REF_TIP, REF_SPUR = np.array([105.0, 510.0]), np.array([1095.0, 418.0])
rng = np.random.default_rng(695)


def zone_masks(tris):
	"""Cette méthode permet de rastériser les triangles UV de chaque zone en couverture 0..1 (bords adoucis)."""
	out = {}
	for name in {t[0] for t in tris}:
		im = Image.new("L", (RES * SS, RES * SS))
		d = ImageDraw.Draw(im)
		for k, uv in tris:
			if k == name:
				d.polygon([(u * RES * SS, (1 - v) * RES * SS) for u, v in uv], fill=255)
		out[name] = np.asarray(im.resize((RES, RES), Image.BOX), dtype=np.float32) / 255
	return out


def noise(size, *scales):
	"""Cette méthode permet de fabriquer un bruit raccordable centré sur 0 (écart type 1), somme de plusieurs échelles."""
	a = np.zeros((size, size))
	for s in scales:
		n = gaussian_filter(rng.standard_normal((size, size)), s, mode="wrap")
		a += n / n.std()
	return a / a.std()


def sample(img, a, b, step):
	"""Cette méthode permet de lire une image raccordable à la position (a, b) en studs, un pixel valant `step` studs."""
	return map_coordinates(img, [np.asarray(b / step, float), np.asarray(a / step, float)], order=1, mode="grid-wrap")


def smooth(x, lo, hi):
	"""Cette méthode permet de passer de 0 à 1 en douceur entre deux seuils."""
	t = np.clip((x - lo) / (hi - lo), 0, 1)
	return t * t * (3 - 2 * t)


def scratches(count, length, region):
	"""Cette méthode permet de tracer de fines rayures d'usure sur une toile de profil (1 px = 1/700 stud) ; `region` tire
	le milieu de chaque rayure."""
	im = Image.new("L", (2240, 1000))
	d = ImageDraw.Draw(im)
	for _ in range(count):
		y, z = region()
		ang = rng.normal(0.55, 0.45)
		n = rng.uniform(*length)
		bend = rng.normal(0, 0.12)
		pts = [(y + t * n * np.cos(ang + bend * t), z + t * n * np.sin(ang + bend * t)) for t in np.linspace(-0.5, 0.5, 8)]
		d.line([((1.8 - a) * 700, (0.4 - b) * 700) for a, b in pts], fill=int(rng.uniform(50, 230)), width=1)
	return np.asarray(im, dtype=np.float32) / 255


def on_canvas(img, y, z):
	"""Cette méthode permet de lire la toile de profil des rayures à la position du texel."""
	return map_coordinates(img, [(0.4 - z) * 700, (1.8 - y) * 700], order=1, mode="constant")


def grain(a, b):
	"""Cette méthode permet de calculer le grain tressé du manche : rangs de mailles allongées en quinconce, séparés par des
	sillons ondulés. Renvoie le relief (0 = sillon, 1 = sommet) et la hauteur dans la maille (0 = bas, 1 = haut)."""
	u, v = 2 * np.pi * a / CELL[0], b / CELL[1]
	edges = np.stack([np.floor(v) + d + 0.21 * np.cos(u + np.pi * (np.floor(v) + d)) for d in (-1, 0, 1, 2)])
	low = np.where(edges <= v, edges, -np.inf).max(0)
	high = np.where(edges > v, edges, np.inf).min(0)
	t = (v - low) / np.maximum(high - low, 1e-3)
	return smooth(np.minimum(t, 1 - t) * (high - low), 0.0, 0.42), t


def normals(height, den, mask):
	"""Cette méthode permet de convertir un relief (en studs) en normales, à l'échelle du dépliage de chaque texel."""
	filled = fill(height, mask)
	gy, gx = np.gradient(filled)
	n = np.stack([-gx * den, gy * den, np.ones_like(gx)], -1)
	return n / np.linalg.norm(n, axis=-1, keepdims=True)


def fill(img, mask):
	"""Cette méthode permet de prolonger une carte hors des îlots par le texel couvert le plus proche (bavure des mipmaps)."""
	i = distance_transform_edt(~mask, return_distances=False, return_indices=True)
	return img[tuple(i)]


def mix(a, b, t):
	"""Cette méthode permet de mélanger deux couleurs ou cartes selon un masque."""
	t = np.asarray(t)
	a, b = np.asarray(a, float), np.asarray(b, float)
	return a + (b - a) * (t[..., None] if a.ndim > t.ndim or b.ndim > t.ndim or b.shape[-1:] == (3,) else t)


def load(mat, box):
	"""Cette méthode permet de lire la cuisson d'une carte : position en studs, normale, occlusion, arête, densité, masque."""
	d = np.load(os.path.join(BAKE, mat + ".npz"))
	lo = np.array(box["min"])
	pos = d["pos"].astype(float) * (np.array(box["max"]) - lo) + lo
	nrm = d["nrm"].astype(float) * 2 - 1
	mask = d["aux"][..., 2] > 0.5
	den = fill(np.where(d["den"] > 0, d["den"], np.median(d["den"][d["den"] > 0])), mask)
	return pos, nrm, fill(d["aux"][..., 0].astype(float), mask), fill(np.clip(d["aux"][..., 1].astype(float), 0, 1), mask), den, mask


def save(mat, color, rough, metal, normal, mask):
	"""Cette méthode permet d'écrire les quatre cartes d'une matière en PNG 8 bits, prolongées hors des îlots."""
	os.makedirs(OUT, exist_ok=True)
	for kind, a in (("Color", color / 255), ("Rough", rough), ("Metal", metal), ("Normal", normal * 0.5 + 0.5)):
		b = np.clip(np.round(fill(a, mask) * 255), 0, 255).astype(np.uint8)
		Image.fromarray(b).save(os.path.join(OUT, f"{mat}_{kind}.png"))


def marking(pos, tip, spur):
	"""Cette méthode permet de lire marking.png sur le plat, face A, à la place des inscriptions de la référence. Renvoie la
	couleur et l'opacité par texel."""
	d_ref, d_us = REF_SPUR - REF_TIP, spur - tip
	# nombre complexe image -> (−y, −z) : même sens que l'image (droite, bas)
	k = complex(*(-d_us)) / complex(*d_ref)
	at = lambda px: tip - np.array([(k * complex(*(np.array(px) - REF_TIP))).real, (k * complex(*(np.array(px) - REF_TIP))).imag])  # noqa: E731
	art = np.asarray(Image.open(os.path.join(HERE, "marking.png")).convert("RGBA"), dtype=np.float32)
	color, alpha = np.zeros(pos.shape), np.zeros(pos.shape[:2])
	# morceau de l'image, centre visé sur la référence (px), largeur visée (px), angle de lecture (degrés)
	for (x0, y0, x1, y1), centre, width, turn in (((490, 215, 962, 310), (357, 239), 58, -9), ((980, 184, 1216, 356), (411, 229), 38, -6), ((1328, 150, 1384, 210), (458, 197), 10, -6)):
		c = at(centre)
		a = np.angle(k) + np.radians(turn)
		right, down = -(pos[..., 1] - c[0]), -(pos[..., 2] - c[1])
		s = (x1 - x0) / (width * abs(k))
		u = (right * np.cos(a) + down * np.sin(a)) * s + (x0 + x1) / 2
		v = (-right * np.sin(a) + down * np.cos(a)) * s + (y0 + y1) / 2
		inside = (u > x0) & (u < x1) & (v > y0) & (v < y1) & (pos[..., 0] < -0.03)
		soft = max(0.4, s / 606 / 2)
		al = map_coordinates(gaussian_filter(art[..., 3], soft), [v, u], order=1) / 255 * inside
		premult = [map_coordinates(gaussian_filter(art[..., i] * art[..., 3] / 255, soft), [v, u], order=1) for i in range(3)]
		take = al > alpha
		color[take] = (np.stack(premult, -1) / np.maximum(al, 1e-3)[..., None])[take]
		alpha = np.maximum(alpha, al)
	return np.clip(color, 0, 255), alpha, at


def paint_blade(box, zones):
	"""Cette méthode permet de peindre la lame (plat et creux foncés satinés, biseaux clairs, fil poli) et l'anneau."""
	pos, _, ao, edge, den, mask = load("BLADE", box)
	z = zone_masks(zones["Blade"] + zones["Frame"])
	x, y, h = pos[..., 0], pos[..., 1], pos[..., 2]
	side = np.where(x > 0, 7.3, 0.0)
	total = np.maximum(sum(z.values()), 1e-3)
	color = sum(m[..., None] * np.array(COLOR.get(k, ANNEAU), float) for k, m in z.items()) / total[..., None]
	# vers la pointe, le biseau se resserre et se redresse : il rejoint peu à peu la teinte du fil
	color = mix(color, np.array(FIL, float), 0.55 * smooth(y, 1.15, 1.5) * z["biseau"])
	rough = sum(m * ROUGH.get(k, 0.52) for k, m in z.items()) / total
	metal = sum(m * METAL.get(k, 0.12) for k, m in z.items()) / total
	blade = np.clip(1 - z["frame"], 0, 1)
	dark = np.clip(z["plat"] + z["creux"] + z["gorge"], 0, 1)
	bright = np.clip(z["biseau"] + z["tranchant"], 0, 1)
	pts = pos[mask & (blade > 0.5)]
	tip = pts[pts[:, 2].argmin(), 1:]
	ring = pos[mask & (blade < 0.5)]
	spur = ring[ring[:, 1].argmin(), 1:]

	# acier : nuages larges, puis brossage fin en travers de la lame (rayons de l'arc du dos)
	clouds = sample(noise(512, 6, 18), y + side, h, 1 / 160)
	ang, rad = np.arctan2(h + 0.9333, y - 0.5823), np.hypot(y - 0.5823, h + 0.9333)
	brush = sample(noise(1024, 0.8) + 0.6 * noise(1024, 2), ang * 1.1 + side, rad / 14, 1 / 700)
	# moirage léger du creux : bandes obliques larges et irrégulières, comme sur la référence
	moire = np.sin((ang * 1.1 + 0.18 * clouds * 0.12 + rad * 0.35) * 2 * np.pi / 0.105) * smooth(clouds, -1.2, 1.0)
	color *= (1 + 0.055 * clouds + 0.006 * brush * dark + 0.022 * brush * bright + 0.05 * moire * z["creux"])[..., None]
	rough += 0.02 * clouds + 0.003 * brush

	# usure : bord du creux près du tranchant éraillé, arêtes du plat éclaircies, rayures
	near_cut = np.zeros_like(x)
	near_flat = np.zeros_like(x)
	uvpx = np.median(den[mask & (blade > 0.5)])
	cut = distance_transform_edt(z["tranchant"] < 0.5) / uvpx
	bev = distance_transform_edt(z["biseau"] < 0.5) / uvpx
	fray = sample(noise(1024, 0.9) + 0.8 * noise(1024, 3) + 0.6 * noise(1024, 12), y + side, h, 1 / 420)
	near_cut = (0.55 * np.exp(-cut / 0.009) + np.exp(-cut / 0.022) * smooth(fray, -0.4, 1.8)) * np.clip(z["creux"] + z["gorge"], 0, 1)
	near_flat = np.exp(-bev / 0.006) * smooth(fray, -0.6, 0.9) * z["plat"]
	worn = np.clip(0.42 * near_cut + 0.5 * near_flat, 0, 1)

	def along():
		"""Cette méthode permet de tirer un point dans le creux, plutôt vers le tranchant et le talon."""
		t, r = rng.uniform(0.35, 1.4), 0.685 + abs(rng.normal(0, 0.05))
		return 0.5823 + r * 1.1588 * np.cos(t), -0.9333 + r * 1.1588 * np.sin(t)

	fine = np.where(x > 0, on_canvas(scratches(170, (0.02, 0.11), along), y, h), on_canvas(scratches(170, (0.02, 0.11), along), y, h))
	worn = np.clip(worn + 0.3 * fine * dark, 0, 1)
	color = mix(color, np.array(TRANCHANT, float) * 0.88, worn)
	metal = mix(metal, np.full_like(metal, 0.7), worn)
	rough = mix(rough, np.full_like(rough, 0.36), worn)
	color *= (1 - 0.12 * fine * bright)[..., None]

	# anneau : arêtes adoucies et polies par le doigt
	ring_edge = smooth(edge, 0.02, 0.2) * z["frame"] * smooth(clouds, -1.8, 0.8)
	color = mix(color, np.array(ANNEAU_ARETE, float), 0.75 * ring_edge)
	metal = mix(metal, np.full_like(metal, 0.7), ring_edge * 0.7)

	ink, alpha, at = marking(pos, tip, spur)
	alpha = alpha * z["plat"] * (1 - 0.35 * smooth(fray, 0.6, 1.6))
	color = mix(color, ink, alpha)
	metal = mix(metal, np.zeros_like(metal), alpha)
	rough = mix(rough, np.full_like(rough, 0.6), alpha)
	color *= (0.72 + 0.28 * smooth(ao, 0.2, 0.95))[..., None]
	height = 0.000008 * brush - 0.0001 * fine
	save("BLADE", color, rough, metal, normals(np.where(mask, height, 0), den, mask), mask)
	return at


def paint_grip(box, zones, at):
	"""Cette méthode permet de peindre le manche : grain tressé, crans lisses gris, panneau strié, panneau quadrillé."""
	pos, nrm, ao, edge, den, mask = load("GRIP", box)
	z = zone_masks(zones["Handle"] + zones["HandleStuds"])
	total = np.maximum(sum(z.values()), 1e-3)
	x, y, h = np.abs(pos[..., 0]), pos[..., 1], pos[..., 2]
	base = {"corps": MANCHE, "dent": DENT, "strie": STRIE, "strie_fond": STRIE_FOND, "quadrille": QUADRILLE}
	color = sum(m[..., None] * np.array(base[k], float) for k, m in z.items()) / total[..., None]
	n = np.abs(nrm)
	flank = smooth(n[..., 0], 0.35, 0.6)
	# flancs : grain lu dans le plan du profil, incliné comme le manche ; dessus et dessous : lu en travers
	tilt = np.radians(-9)
	a, b = y * np.cos(tilt) + h * np.sin(tilt), -y * np.sin(tilt) + h * np.cos(tilt)
	across = [np.where(n[..., 2] > n[..., 1], *pair) for pair in zip(grain(y, x), grain(h, x))]
	g, rise = (s * flank + t * (1 - flank) for s, t in zip(grain(a, b), across))
	body = z["corps"]
	clouds = sample(noise(512, 5, 16), y, h + x, 1 / 160)
	# maille : haut éclairé, bas et sillon sombres
	color *= (1 + body * (0.24 * (g - 0.62) + 0.20 * (rise - 0.5)) + 0.045 * clouds)[..., None]

	# quadrillage : filets croisés à ±45° environ, carreaux de valeurs légèrement différentes
	p, q = (y * 0.80 + h * 0.60) / 0.024, (-y * 0.55 + h * 0.84) / 0.024
	line = np.minimum(np.abs(p - np.round(p)), np.abs(q - np.round(q)))
	groove = 1 - smooth(line, 0.02, 0.13)
	tile = np.mod(np.sin(np.floor(p + 0.5) * 12.9898 + np.floor(q + 0.5) * 78.233) * 43758.5453, 1)
	quad = z["quadrille"]
	color *= (1 + quad * (0.07 * (tile - 0.5) - 0.13 * groove))[..., None]

	for spot in ((671, 210), (733, 227), (844, 256)):  # vis noyées du panneau, à peine visibles
		c = at(spot)
		color *= (1 - 0.13 * quad * (1 - smooth(np.hypot(y - c[0], h - c[1]), 0.010, 0.016)))[..., None]

	# usure : arêtes et crêtes frottées, plus claires ; creux des doigts un peu plus sombres
	wear = smooth(edge, 0.03, 0.22) * smooth(clouds, -1.6, 1.0)
	color = mix(color, np.array((142, 136, 131), float), 0.45 * wear * np.clip(total, 0, 1))
	color *= (0.60 + 0.40 * smooth(ao, 0.15, 0.95))[..., None]
	# repère rouge du flanc, près de la garde
	dot = np.array(at((468, 217)))
	red = 1 - smooth(np.hypot(y - dot[0], h - dot[1]), 0.0085, 0.0115)
	red *= (n[..., 0] > 0.8) * body
	color = mix(color, np.array((196, 48, 44), float), red)
	rough = 0.72 - 0.05 * g * body - 0.10 * z["dent"] - 0.12 * z["strie"] + 0.02 * clouds - 0.12 * wear
	height = body * 0.0017 * g * (1 - red) + quad * (-0.0007 * groove) + 0.0002 * clouds
	save("GRIP", color, rough, np.zeros_like(rough), normals(np.where(mask, height, 0), den, mask), mask)


def main():
	"""Cette méthode permet de peindre les deux matières et d'afficher leurs valeurs moyennes."""
	with open(os.path.join(BAKE, "bbox.json"), encoding="utf-8") as fh:
		box = json.load(fh)
	with open(ZONES, encoding="utf-8") as fh:
		zones = json.load(fh)
	at = paint_blade(box, zones)
	paint_grip(box, zones, at)
	print("OK", OUT)


main()
