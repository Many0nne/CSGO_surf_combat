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
# Lame : une seule matière partout (couleur, métal, rugosité). Le clair du biseau vient de la lumière, jamais de la carte ;
# pas de métal, sinon le creux reflète le sol ; rugosité assez basse pour que le biseau s'allume, assez haute pour ne pas
# éblouir soleil dans le dos (essai de seize couples dans Studio). Seule la bande lissée entre biseau et creux (« plat »)
# est plus mate.
# Clarté réglée sur la vue de jeu (médiane de la lame de CS:GO au repos : 80 sur 255), où notre lame ne reçoit que le
# haut du ciel ; soleil en face, elle est donc plus claire que la référence de profil.
LAME, LAME_METAL, LAME_ROUGH = (152, 154, 138), 0.0, 0.235
PLAT, PLAT_ROUGH = (148, 149, 134), 0.42
ANNEAU, ANNEAU_ARETE = (50, 48, 44), (100, 97, 90)
MANCHE, DENT, STRIE, STRIE_FOND, QUADRILLE = (84, 84, 77), (100, 104, 101), (108, 112, 107), (66, 64, 59), (100, 101, 92)
# Motifs du manche mesurés sur la référence (spectre de la zone entière) : pas en pixels de l'image de profil, angle du
# trait en degrés (0 = horizontal, sens trigonométrique), poids
GRAIN = ((3.73, 179, 1.0), (3.81, 147, 0.97), (3.60, 32, 0.66))
QUADRILLAGE = ((6.13, 18), (6.30, 131))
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


def wave(x, y, pitch, angle):
	"""Cette méthode permet de calculer la phase (en tours) d'une famille de traits, en pixels de la référence (y vers le bas)."""
	t = np.radians(angle)
	return (x * np.sin(t) + y * np.cos(t)) / pitch


def grain(x, y, drift):
	"""Cette méthode permet de calculer le grain fin du manche : trois ondes croisées, mailles allongées à l'horizontale ;
	`drift` décale lentement les phases pour éviter une trame trop régulière. Renvoie un relief centré, écart type 1."""
	h = sum(w * np.cos(2 * np.pi * (wave(x, y, p, a) + 0.10 * drift * s)) for (p, a, w), s in zip(GRAIN, (1, -0.7, 0.5)))
	return h / np.sqrt(sum(w * w for *_, w in GRAIN) / 2)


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
	cols, rows = (np.nonzero(art[:, :960, 3].max(a) > 0)[0] for a in (0, 1))  # mot : à gauche de l'emblème
	WORD = (cols[0] - 4, rows[0] - 4, cols[-1] + 5, rows[-1] + 5)
	# morceau de l'image, centre visé sur la référence (px), largeur visée (px), angle de lecture (degrés)
	for (x0, y0, x1, y1), centre, width, turn in ((WORD, (371, 238), 34, -8), ((980, 184, 1216, 356), (411, 229), 38, -6), ((1328, 150, 1384, 210), (458, 197), 10, -6)):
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
	inv = lambda y, h: (-(y - tip[0]) - 1j * (h - tip[1])) / k + complex(*REF_TIP)  # noqa: E731
	return np.clip(color, 0, 255), alpha, at, inv


def paint_blade(box, zones):
	"""Cette méthode permet de peindre la lame, d'une seule matière hors bande lissée, et l'anneau."""
	pos, _, ao, edge, den, mask = load("BLADE", box)
	z = zone_masks(zones["Blade"] + zones["Frame"])
	x, y, h = pos[..., 0], pos[..., 1], pos[..., 2]
	side = np.where(x > 0, 7.3, 0.0)
	total = np.maximum(sum(z.values()), 1e-3)
	blade = np.clip(1 - z["frame"], 0, 1)
	flat = z["plat"] / total
	color = mix(mix(np.full(pos.shape, LAME, float), np.array(PLAT, float), flat), np.array(ANNEAU, float), 1 - blade)
	rough = mix(mix(np.full_like(x, LAME_ROUGH), np.full_like(x, PLAT_ROUGH), flat), np.full_like(x, 0.52), 1 - blade)
	metal = np.where(blade > 0.5, LAME_METAL, 0.12)
	pts = pos[mask & (blade > 0.5)]
	tip = pts[pts[:, 2].argmin(), 1:]
	ring = pos[mask & (blade < 0.5)]
	spur = ring[ring[:, 1].argmin(), 1:]

	# acier : nuages larges et moirage léger, les mêmes du biseau au tranchant (aucun effet propre à une facette)
	clouds = sample(noise(512, 6, 18), y + side, h, 1 / 160)
	ang, rad = np.arctan2(h + 0.9333, y - 0.5823), np.hypot(y - 0.5823, h + 0.9333)
	moire = np.sin((ang * 1.1 + 0.18 * clouds * 0.12 + rad * 0.35) * 2 * np.pi / 0.105) * smooth(clouds, -1.2, 1.0)
	steel = blade * (1 - flat)
	color *= (1 + 0.035 * clouds + 0.03 * moire * steel)[..., None]
	rough += 0.008 * clouds * steel
	fray = sample(noise(1024, 0.9) + 0.8 * noise(1024, 3), y + side, h, 1 / 420)

	def along():
		"""Cette méthode permet de tirer un point dans le creux, plutôt vers le tranchant et le talon."""
		t, r = rng.uniform(0.35, 1.4), 0.685 + abs(rng.normal(0, 0.05))
		return 0.5823 + r * 1.1588 * np.cos(t), -0.9333 + r * 1.1588 * np.sin(t)

	fine = np.where(x > 0, on_canvas(scratches(150, (0.02, 0.11), along), y, h), on_canvas(scratches(150, (0.02, 0.11), along), y, h))
	color *= (1 + 0.22 * fine * steel)[..., None]  # rayures fines : à peine plus claires que l'acier
	rough += 0.05 * fine * steel

	# anneau : arêtes adoucies et polies par le doigt
	ring_edge = smooth(edge, 0.02, 0.2) * z["frame"] * smooth(clouds, -1.8, 0.8)
	color = mix(color, np.array(ANNEAU_ARETE, float), 0.75 * ring_edge)
	metal = mix(metal, np.full_like(metal, 0.7), ring_edge * 0.7)

	ink, alpha, at, to_ref = marking(pos, tip, spur)
	alpha = alpha * z["plat"] * (1 - 0.35 * smooth(fray, 0.6, 1.6))
	color = mix(color, ink, alpha)
	metal = mix(metal, np.zeros_like(metal), alpha)
	rough = mix(rough, np.full_like(rough, 0.6), alpha)
	color *= (0.72 + 0.28 * smooth(ao, 0.2, 0.95))[..., None]
	height = -0.0001 * fine
	save("BLADE", color, rough, metal, normals(np.where(mask, height, 0), den, mask), mask)
	return at, to_ref


def paint_grip(box, zones, at, to_ref):
	"""Cette méthode permet de peindre le manche : grain tressé, crans lisses gris, panneau strié, panneau quadrillé."""
	pos, nrm, ao, edge, den, mask = load("GRIP", box)
	z = zone_masks(zones["Handle"] + zones["HandleStuds"])
	total = np.maximum(sum(z.values()), 1e-3)
	x, y, h = np.abs(pos[..., 0]), pos[..., 1], pos[..., 2]
	base = {"corps": MANCHE, "dent": DENT, "strie": STRIE, "strie_fond": STRIE_FOND, "quadrille": QUADRILLE}
	color = sum(m[..., None] * np.array(base[k], float) for k, m in z.items()) / total[..., None]
	n = np.abs(nrm)
	flank = smooth(n[..., 0], 0.35, 0.6)
	# flancs : grain lu dans l'image de profil ; dessus et dessous : même grain, lu en travers
	image = to_ref(y, h)
	scale = abs(to_ref(1.0, 0.0) - to_ref(0.0, 0.0))  # pixels de la référence par stud
	drift = sample(noise(512, 9), y, h, 1 / 160)
	across = grain(np.where(n[..., 2] > n[..., 1], image.real, image.imag), x * scale, drift)
	g = grain(image.real, image.imag, drift) * flank + across * (1 - flank)
	body = z["corps"]
	clouds = sample(noise(512, 5, 16), y, h + x, 1 / 160)
	color *= (1 + 0.075 * body * g + 0.035 * clouds)[..., None]

	# quadrillage : filets fins, carreaux de valeurs légèrement différentes
	p, q = (wave(image.real, image.imag, *f) for f in QUADRILLAGE)
	line = np.minimum(np.abs(p - np.round(p)), np.abs(q - np.round(q)))
	groove = 1 - smooth(line, 0.03, 0.17)
	tile = np.mod(np.sin(np.floor(p + 0.5) * 12.9898 + np.floor(q + 0.5) * 78.233) * 43758.5453, 1)
	quad = z["quadrille"]
	color *= (1 + quad * (0.045 * (tile - 0.5) - 0.065 * groove))[..., None]

	for spot in ((671, 210), (733, 227), (844, 256)):  # vis noyées du panneau, à peine visibles
		c = at(spot)
		color *= (1 - 0.13 * quad * (1 - smooth(np.hypot(y - c[0], h - c[1]), 0.010, 0.016)))[..., None]

	# usure : arêtes et crêtes frottées, plus claires ; creux des doigts un peu plus sombres
	wear = smooth(edge, 0.03, 0.22) * smooth(clouds, -1.6, 1.0)
	color = mix(color, np.array((118, 115, 107), float), 0.35 * wear * np.clip(total, 0, 1))
	color *= (0.60 + 0.40 * smooth(ao, 0.15, 0.95))[..., None]
	# repère rouge du flanc, près de la garde
	dot = np.array(at((468, 217)))
	red = 1 - smooth(np.hypot(y - dot[0], h - dot[1]), 0.0085, 0.0115)
	red *= (n[..., 0] > 0.8) * body
	color = mix(color, np.array((196, 48, 44), float), red)
	rough = 0.74 - 0.01 * g * body - 0.10 * z["dent"] - 0.12 * z["strie"] + 0.02 * clouds - 0.12 * wear
	height = body * 0.00035 * g * (1 - red) + quad * (-0.0005 * groove) + 0.0002 * clouds
	save("GRIP", color, rough, np.zeros_like(rough), normals(np.where(mask, height, 0), den, mask), mask)


def main():
	"""Cette méthode permet de peindre les deux matières et d'afficher leurs valeurs moyennes."""
	with open(os.path.join(BAKE, "bbox.json"), encoding="utf-8") as fh:
		box = json.load(fh)
	with open(ZONES, encoding="utf-8") as fh:
		zones = json.load(fh)
	paint_grip(box, zones, *paint_blade(box, zones))
	print("OK", OUT)


main()
