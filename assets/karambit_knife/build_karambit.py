"""Karambit : modèle Blender procédural, formes + UV (#695).

Lancé en arrière-plan (`blender -b --factory-startup --python build_karambit.py`) ou par `exec` dans Blender, suivi de
`make_textures.py` (même espace de noms) pour les cartes PBR.
Unités : 1 unité = 1 pouce (0,3125 stud à l'export, comme le Ka-Bar). Axes : pointe vers +Y, dos vers +Z, épaisseur sur X.
Origine : centre de la boîte du profil de référence.

Silhouette recalée sur le profil du karambit « k4p1 » (Printables 622790, BSD : 17,7 cm, 7,6 cm de haut), placé dans
ce repère par l'alignement de `profile_fit.py` / `dump_tris.py` (ACP, retourné de 180° autour de X) : points de contrôle
relevés sur son contour puis lissés (Catmull-Rom). Les détails sont les nôtres, pas ceux du modèle : crans arrondis
(rampe du pouce et arrière du dos), ergot en lobe arrondi derrière l'anneau, plaquettes en flèche, vis à empreinte ronde.
Trois objets, un par matériau : Karambit_Blade (lame), Karambit_Frame (soie pleine percée de l'anneau, vis : acier),
Karambit_Scales (plaquettes).
"""

import math

import bmesh
import bpy

SHARP_ANGLE = math.radians(35)


def smoothstep(a, b, x):
	"""Cette méthode permet de lisser une transition entre a et b lorsque x les traverse (0 avant a, 1 après b)."""
	t = max(0.0, min(1.0, (x - a) / (b - a)))
	return t * t * (3 - 2 * t)


def hermite(pts, y):
	"""Cette méthode permet de lire une courbe z(y) lissée (Hermite, tangentes de Catmull-Rom) lorsque pts est trié par y."""
	n = len(pts)
	if y <= pts[0][0]:
		return pts[0][1]
	if y >= pts[-1][0]:
		return pts[-1][1]
	i = 0
	while not (pts[i][0] <= y <= pts[i + 1][0]):
		i += 1

	def slope(j):
		a = max(j - 1, 0)
		b = min(j + 1, n - 1)
		return (pts[b][1] - pts[a][1]) / (pts[b][0] - pts[a][0])

	y0, z0 = pts[i]
	y1, z1 = pts[i + 1]
	h = y1 - y0
	t = (y - y0) / h
	m0 = slope(i) * h
	m1 = slope(i + 1) * h
	return (
		(2 * t**3 - 3 * t**2 + 1) * z0
		+ (t**3 - 2 * t**2 + t) * m0
		+ (-2 * t**3 + 3 * t**2) * z1
		+ (t**3 - t**2) * m1
	)


def spline(pts, step=0.02):
	"""Cette méthode permet de tracer une courbe Catmull-Rom passant par les points (y, z), échantillonnée tous les ~step pouces."""
	p = [pts[0]] + list(pts) + [pts[-1]]
	out = []
	for i in range(1, len(p) - 2):
		p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
		n = max(2, int(math.dist(p1, p2) / step))
		for k in range(n):
			t = k / n
			t2, t3 = t * t, t * t * t
			out.append(
				tuple(
					0.5 * (2 * p1[j] + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2 + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3)
					for j in (0, 1)
				)
			)
	out.append(tuple(pts[-1]))
	return out


def resample(poly, n):
	"""Cette méthode permet de rééchantillonner une polyligne en n+1 points régulièrement espacés le long de sa longueur."""
	cum = [0.0]
	for a, b in zip(poly, poly[1:]):
		cum.append(cum[-1] + math.dist(a, b))
	out, j = [], 0
	for i in range(n + 1):
		s = cum[-1] * i / n
		while j < len(cum) - 2 and cum[j + 1] < s:
			j += 1
		f = (s - cum[j]) / max(cum[j + 1] - cum[j], 1e-9)
		out.append(tuple(poly[j][k] + f * (poly[j + 1][k] - poly[j][k]) for k in (0, 1)))
	return out


def notches(poly, y0, y1, period, depth, up=False):
	"""Cette méthode permet de tailler des crans en créneaux réguliers (dents carrées de même largeur et même profondeur,
	flancs verticaux, R11 : comme la réf. de profil) dans une polyligne croissante en y, entre y0 et y1."""

	def base(y):
		for (ya, za), (yb, zb) in zip(poly, poly[1:]):
			if min(ya, yb) <= y <= max(ya, yb) and ya != yb:
				return za + (zb - za) * (y - ya) / (yb - ya)
		return poly[0][1] if y < poly[0][0] else poly[-1][1]

	sgn = 1 if up else -1
	out = [p for p in poly if p[0] <= y0]
	n = int((y1 - y0) / period)
	for k in range(n):
		ya, yb = y0 + k * period, y0 + (k + 0.5) * period  # creux sur la première moitié du pas, dent sur la seconde
		out += [(ya, base(ya)), (ya, base(ya) + sgn * depth), (yb, base(yb) + sgn * depth), (yb, base(yb))]
	out += [p for p in poly if p[0] >= y0 + n * period]
	return out


def loft(bm, sections, close_loop=False, cap=True):
	"""Cette méthode permet de relier des sections de même nombre de sommets (listes de (x, y, z)) en une coque.
	Boucle fermée si close_loop, sinon bouts bouchés (faces renvoyées) lorsque cap est vrai."""
	rings = [[bm.verts.new(p) for p in s] for s in sections]
	n = len(rings[0])
	pairs = list(zip(rings, rings[1:]))
	if close_loop:
		pairs.append((rings[-1], rings[0]))
	for a, b in pairs:
		for k in range(n):
			bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
	caps = []
	if cap and not close_loop:
		caps = [bm.faces.new(list(reversed(rings[0]))), bm.faces.new(rings[-1])]
	return rings, caps


def offset_outline(pts, d, keep_last_edge=False):
	"""Cette méthode permet de rentrer un contour fermé (y, z) de d vers l'intérieur (déplacement le long des normales lissées).
	Si keep_last_edge, le premier et le dernier point restent sur la droite qui les joint (bout coupé net, sans arrondi)."""
	n = len(pts)
	area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
	sign = 1.0 if area > 0 else -1.0
	out = []
	for i in range(n):
		(y0, z0), (y1, z1), (y2, z2) = pts[i - 1], pts[i], pts[(i + 1) % n]
		nx, nz = 0.0, 0.0
		for ay, az, by, bz in ((y0, z0, y1, z1), (y1, z1, y2, z2)):
			ly = math.hypot(by - ay, bz - az) or 1.0
			nx += -(bz - az) / ly * sign
			nz += (by - ay) / ly * sign
		ln = math.hypot(nx, nz) or 1.0
		out.append((y1 + d * nx / ln, z1 + d * nz / ln))
	if keep_last_edge and d:
		(ay, az), (by, bz) = pts[-1], pts[0]
		ly = math.hypot(by - ay, bz - az)
		uy, uz = (by - ay) / ly, (bz - az) / ly
		for i in (0, n - 1):
			t = (out[i][0] - ay) * uy + (out[i][1] - az) * uz
			out[i] = (ay + t * uy, az + t * uz)
	return out


def build_slab(bm, outline, half_w, radius, layers, holes=(), cut_last_edge=False, cap_fn=None):
	"""Cette méthode permet de construire une plaque d'épaisseur 2*half_w au contour donné (avec trous éventuels), arêtes
	arrondies de rayon radius ; les faces planes sont triangulées (contour concave, trous) et leurs bords marqués vifs.
	cut_last_edge : l'arête qui referme le contour reste un plan de coupe net (raccord avec la lame)."""
	profile = []
	for k in range(layers, -1, -1):
		a = math.pi / 2 * k / layers
		profile.append((-(half_w - radius + radius * math.sin(a)), radius * (1 - math.cos(a))))
	for k in range(layers + 1):
		a = math.pi / 2 * k / layers
		profile.append((half_w - radius + radius * math.sin(a), radius * (1 - math.cos(a))))
	loops = [(outline, 1.0)] + [(h, -1.0) for h in holes]  # un trou recule dans la matière quand l'arête s'arrondit
	cap_rings = {0: [], 1: []}
	for poly, sgn in loops:
		cut = cut_last_edge and sgn > 0
		sections = [[(x, y, z) for y, z in offset_outline(poly, sgn * inset, cut)] for x, inset in profile]
		rings, _ = loft(bm, sections, cap=False)
		cap_rings[0].append(rings[0])
		cap_rings[1].append(rings[-1])
	if cap_fn is not None:  # faces bouchées par cap_fn (une seule boucle, sans trou) : -x puis +x
		cap_fn(bm, cap_rings[0][0], -1)
		cap_fn(bm, cap_rings[1][0], 1)
		return
	for end in (0, 1):
		edges = []
		for ring in cap_rings[end]:
			n = len(ring)
			edges += [bm.edges.get((ring[k], ring[(k + 1) % n])) for k in range(n)]
		bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=False, edges=edges, normal=(1.0, 0.0, 0.0))
		for e in edges:
			e.smooth = False


def revolve_x(bm, profile, center, side, segs=24):
	"""Cette méthode permet de tourner un profil (rayon, hauteur) autour d'un axe parallèle à X posé en center, du côté side (±1)."""
	cy, cz, x0 = center
	rings = []
	for r, h in profile:
		x = side * (x0 + h)
		if r < 1e-6:
			rings.append([bm.verts.new((x, cy, cz))])
		else:
			rings.append([bm.verts.new((x, cy + r * math.cos(2 * math.pi * k / segs), cz + r * math.sin(2 * math.pi * k / segs))) for k in range(segs)])
	for a, b in zip(rings, rings[1:]):
		if len(a) == 1:
			for k in range(segs):
				bm.faces.new((a[0], b[(k + 1) % segs], b[k]))
		elif len(b) == 1:
			for k in range(segs):
				bm.faces.new((a[k], a[(k + 1) % segs], b[0]))
		else:
			for k in range(segs):
				bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k]))


# --- Profil (pouces), relevé sur la référence puis lissé -----------------------------------------------------------
PLUNGE_TOP, PLUNGE_BOT = (1.09, 1.26), (0.68, 0.11)  # pied de la lame (ligne d'émouture), dos et tranchant
TIP = (3.48, -1.50)
SPINE = [PLUNGE_TOP, (1.35, 1.20), (1.77, 1.05), (2.21, 0.81), (2.59, 0.51), (2.84, 0.24), (3.13, -0.18), (3.31, -0.57), (3.44, -1.06), TIP]
EDGE = [PLUNGE_BOT, (0.89, 0.13), (1.23, 0.13), (1.50, 0.10), (2.00, -0.04), (2.49, -0.28), (2.81, -0.53), (3.12, -0.85), (3.38, -1.26), TIP]
# Ventre du manche, de la garde vers l'anneau : chaque liste est un tronçon lisse, les jonctions sont des arêtes vives.
BELLY = [
	[PLUNGE_BOT, (0.64, 0.04), (0.52, 0.01), (0.41, 0.02)],  # garde côté tranchant
	[(0.41, 0.02), (0.37, 0.22), (0.29, 0.41), (0.15, 0.53), (-0.04, 0.61), (-0.26, 0.58), (-0.41, 0.49), (-0.50, 0.38)],  # creux 1
	[(-0.50, 0.38), (-0.64, 0.46), (-0.87, 0.49), (-1.12, 0.42), (-1.34, 0.25)],  # creux 2
	[(-1.34, 0.25), (-1.56, 0.31), (-1.74, 0.28), (-1.89, 0.18), (-1.99, 0.05), (-2.05, -0.10)],  # creux 3
	[(-2.05, -0.10), (-2.20, -0.29), (-2.38, -0.40), (-2.60, -0.46), (-2.80, -0.44), (-3.00, -0.34), (-3.16, -0.18)],  # anneau
	[(-3.16, -0.18), (-3.32, -0.08), (-3.43, 0.02), (-3.46, 0.12), (-3.40, 0.22), (-3.29, 0.31), (-3.19, 0.40)],  # ergot en lobe
]
# Dos du manche, de l'anneau vers la lame.
BACK = [
	[(-3.19, 0.40), (-3.00, 0.70), (-2.85, 0.92), (-2.62, 1.03), (-2.40, 1.09), (-2.15, 1.17), (-1.85, 1.28), (-1.40, 1.40), (-1.00, 1.46), (-0.60, 1.49), (-0.32, 1.49)],
	[(-0.32, 1.49), (-0.25, 1.43), (-0.18, 1.39)],  # marche avant la rampe du pouce
	[(-0.18, 1.39), (0.00, 1.32), (0.30, 1.28), (0.55, 1.29), (0.75, 1.34), (0.88, 1.40), (1.00, 1.40), (1.06, 1.36), PLUNGE_TOP],
]
BACK_NOTCHES = (-2.82, -2.02, 0.16, 0.07)  # crans de la bosse arrière (y0, y1, pas, profondeur) ; R10 : 5 crans, réf. de profil
THUMB_NOTCHES = (-0.26, 0.74, 0.10, 0.05)  # crans de la rampe du pouce ; R12 : une dizaine de grosses dents carrées (réf.)
MID_NOTCHES = (-1.62, -0.52, 0.075, 0.03)  # rangée du milieu du dos ; R12 : dents plus lisibles
RING_C, RING_R = (-2.625, 0.145), 0.475  # trou de l'anneau (diamètre 2,4 cm)

BLADE_TH = [(0.0, 0.095), (0.1, 0.085), (0.6, 0.08), (0.9, 0.05), (1.0, 0.03)]  # demi-épaisseur ; au pied = la soie
PLUNGE_R = 0.35  # rayon de la courbe de plongée : le biseau naît du haut de la garde et monte vers le dos
GRIND = 0.40  # (ancien) hauteur du biseau principal, fraction de la hauteur de lame
# R8 : grand biseau relevé sur la réf. de profil nette (karambit de CS:GO) : part de la largeur de lame, du tranchant à
# l'arête, selon la position le long de la lame (0 = pied, 1 = pointe)
GRIND_PROFILE = [(0.0, 0.52), (0.5, 0.81), (0.85, 0.85), (1.0, 0.85)]


def grind_at(f):
	"""Cette méthode permet de lire la part de la largeur de lame occupée par le grand biseau à la position f."""
	for (f0, g0), (f1, g1) in zip(GRIND_PROFILE, GRIND_PROFILE[1:]):
		if f <= f1:
			return g0 + (g1 - g0) * (f - f0) / max(f1 - f0, 1e-9)
	return GRIND_PROFILE[-1][1]
BLADE_STEPS = 64
BLADE_H_MAX = 1.25  # hauteur de lame maximale couverte par la texture (pouces)
FRAME_TH = 0.095  # demi-épaisseur de la soie et de l'anneau (+15 % sur la tranche, réf. CS:GO)
SCALE_TH = 0.20  # demi-épaisseur du manche avec plaquettes (R9 : plus fin, comme la réf. de profil)
SCALE_MARGIN = -0.012  # revêtement qui déborde un peu de la soie : tout le manche est noir, comme la réf. (#695 R1)
SCALE_BACK, SCALE_FRONT, SCALE_TIP = -2.02, 0.40, 0.62  # de l'anneau jusqu'à la base de la lame (#695 R1)
# R9 : plaquettes jusqu'à la garde (bord avant parallèle au pied de la lame, en retrait de 0,05) et jusqu'au bord de
# l'anneau (arc concentrique au trou), comme le manche texturé de la réf. de profil
SCALE_FRONT_TOP, SCALE_FRONT_BOT = PLUNGE_TOP[0] - 0.07, PLUNGE_BOT[0] - 0.06
SCALE_RING_R = 0.80
SCREWS_Y = (-1.45, -0.30)


def outline_part(parts):
	"""Cette méthode permet d'enchaîner des tronçons lisses en une polyligne (sans doubler les jonctions)."""
	out = []
	for p in parts:
		out += spline(p)[(1 if out else 0) :]
	return out


def back_line():
	"""Cette méthode permet de tracer le dos du manche avec nos crans (arrière du dos et rampe du pouce)."""
	line = outline_part(BACK)
	line = notches(line, *BACK_NOTCHES)
	line = notches(line, *MID_NOTCHES)
	return notches(line, *THUMB_NOTCHES)


def frame_outline():
	"""Cette méthode permet de tracer le contour de la soie : ventre de la garde à l'ergot, dos jusqu'au pied de la lame,
	puis la ligne d'émouture qui referme le contour."""
	return outline_part(BELLY) + back_line()[1:]


def ring_hole():
	"""Cette méthode permet de tracer le trou de l'anneau."""
	cy, cz = RING_C
	return [(cy + RING_R * math.cos(2 * math.pi * k / 72), cz + RING_R * math.sin(2 * math.pi * k / 72)) for k in range(72)]


def as_function(poly):
	"""Cette méthode permet de lire une polyligne comme une fonction z(y) (interpolation linéaire, points triés par y)."""
	pts = sorted(poly)

	def f(y):
		for (y0, z0), (y1, z1) in zip(pts, pts[1:]):
			if y0 <= y <= y1:
				return z0 + (z1 - z0) * (y - y0) / max(y1 - y0, 1e-9)
		return pts[0][1] if y < pts[0][0] else pts[-1][1]

	return f


def scales_outline():
	"""Cette méthode permet de tracer le contour des plaquettes (R9) : de la garde (parallèle au pied de la lame) jusqu'au
	bord de l'anneau (arc concentrique au trou), en suivant le dos cranté et le ventre à creux de doigts."""
	top = as_function(back_line())
	bot = as_function(outline_part(BELLY[0:4]))
	m = SCALE_MARGIN

	def ys(a, b, n):
		return [a + (b - a) * i / n for i in range(n + 1)]

	cy, cz = RING_C

	def meet(f, lo, hi):
		"""Cette méthode permet de trouver où la courbe z = f(y) croise l'arc de l'anneau (rayon SCALE_RING_R)."""
		for _ in range(40):
			mid = (lo + hi) / 2
			if math.hypot(mid - cy, f(mid) - cz) < SCALE_RING_R:
				lo = mid
			else:
				hi = mid
		return hi

	yt = meet(lambda y: top(y) - m, cy, 0.0)
	yb = meet(lambda y: bot(y) + m, cy, 0.0)
	upper = [(SCALE_FRONT_TOP, top(SCALE_FRONT_TOP) - m)] + [(y, z - m) for y, z in reversed(back_line()) if yt < y < SCALE_FRONT_TOP] + [(yt, top(yt) - m)]
	a0 = math.atan2(top(yt) - m - cz, yt - cy)
	a1 = math.atan2(bot(yb) + m - cz, yb - cy)
	arc = [(cy + SCALE_RING_R * math.cos(a), cz + SCALE_RING_R * math.sin(a)) for a in ys(a0, a1, 24)[1:-1]]
	lower = [(y, bot(y) + m) for y in ys(yb, SCALE_FRONT_BOT, 120)]
	return upper + arc + lower


def handle_mid(y):
	"""Cette méthode permet de donner le milieu (z) du manche à l'abscisse y (pose des vis)."""
	top = as_function(outline_part(BACK))
	bot = as_function(outline_part(BELLY[1:4]))
	return (top(y) + bot(y)) / 2


# --- Lame : tendue entre la courbe du dos et celle du tranchant, sections droites à biseau net ---------------------
BLADE_UV_LOOPS = {}  # sommet -> (abscisse le long de la lame 0..1, hauteur au-dessus du tranchant en pouces)
BLADE_PROFILE = []  # (fraction le long de la lame, hauteur de lame, hauteur du biseau) : sert à la texture


def blade_sections():
	"""Cette méthode permet de calculer les sections de lame : de chaque point du tranchant au point du dos correspondant
	(même fraction de longueur), biseau plat sur GRIND de la hauteur à arête nette, micro-biseau, dos chanfreiné."""
	sp = resample(spline(SPINE, 0.01), BLADE_STEPS)
	edge_poly = spline(EDGE, 0.01)
	edge_len = sum(math.dist(a, b) for a, b in zip(edge_poly, edge_poly[1:]))
	ed = resample(edge_poly, BLADE_STEPS)
	out = []
	BLADE_PROFILE.clear()
	for i in range(BLADE_STEPS):
		f = i / BLADE_STEPS
		(sy, sz), (ey, ez) = sp[i], ed[i]
		h = math.hypot(sy - ey, sz - ez)
		th = hermite(BLADE_TH, f)
		eb, cv, ch = min(0.03, 0.2 * h), min(0.03, 0.15 * h), min(0.03, th * 0.6)
		d = f * edge_len  # distance au pied le long du tranchant
		k = min(d / PLUNGE_R, 1.0)
		g = max(grind_at(f) * h * math.sqrt(1 - (1 - k) ** 2), eb + 0.004)  # courbe de plongée (quart d'arc)
		ex = 0.010 + (th - 0.010) * (1 - smoothstep(0.0, PLUNGE_R, d))  # tranchant non affûté au pied, puis vif
		right = [(ex, eb / h), (th, g / h), (th, 1 - cv / h), (th - ch, 1.0)]
		left = [(-x, u) for x, u in reversed(right)]
		sec = [(0.0, 0.0)] + right + left
		out.append([(x, ey + u * (sy - ey), ez + u * (sz - ez), f, u * h) for x, u in sec])
		BLADE_PROFILE.append((f, h, g))
	BLADE_PROFILE.append((1.0, 0.0, 0.0))
	return out


def build_blade(bm):
	"""Cette méthode permet de construire la lame, du pied (contre la soie) à la pointe, arêtes du biseau marquées vives."""
	BLADE_UV_LOOPS.clear()
	sections = blade_sections()
	rings, _ = loft(bm, [[p[:3] for p in s] for s in sections], cap=False)
	for ring, sec in zip(rings, sections):
		for v, p in zip(ring, sec):
			BLADE_UV_LOOPS[v] = (p[3], p[4])
	bm.faces.new(list(reversed(rings[0])))
	tip = bm.verts.new((0.0, *TIP))
	BLADE_UV_LOOPS[tip] = (1.0, 0.0)
	last = rings[-1]
	for k in range(len(last)):
		bm.faces.new((last[k], last[(k + 1) % len(last)], tip))
	for a, b in zip(rings, rings[1:]):  # lignes du biseau et du micro-biseau : arêtes nettes
		for k in (1, 2, 7, 8):
			e = bm.edges.get((a[k], b[k]))
			if e:
				e.smooth = False


def build_frame(bm):
	"""Cette méthode permet de construire la soie pleine percée de l'anneau."""
	build_slab(bm, frame_outline(), FRAME_TH, 0.02, 1, holes=[ring_hole()], cut_last_edge=True)  # chanfrein net (1 pan) ; R12 : plus petit que les crans
	# R8 : plus de vis (absentes du manche de la réf. de profil)


# --- Relief des faces du manche (R10), relevé sur la réf. de profil (pouces) ---------------------------------------------
# Creux de doigts en cuvette : centre (y, z), demi-axes, profondeur
# R12 : gouttes allongées inclinées vers l'avant (le haut de l'arc côté anneau), ouvertes en bas, même forme pour les trois
FINGER_CUPS = [(-0.16, 0.74, 0.40, 0.27, 0.10, -25.0), (-1.06, 0.64, 0.38, 0.26, 0.10, -25.0), (-1.74, 0.50, 0.30, 0.21, 0.095, -25.0)]
# (profondeur ≤ SCALE_TH - FRAME_TH : le fond des cuvettes reste au-dessus de la soie)
# Panneau strié en éventail sur la garde (rainures le long du manche) et plaque quadrillée au-dessus des creux 2 et 3 :
# contours (y, z) et surépaisseur
FAN_POLY = [(0.70, 1.36), (0.02, 1.32), (0.20, 1.10), (0.32, 0.92), (0.40, 0.72), (0.46, 0.50), (0.66, 0.50)]  # bord arrière concave, bande de G10 devant (réf.)
PLATE_POLY = [(-0.35, 1.34), (-1.90, 1.13), (-2.00, 0.96), (-1.92, 0.82), (-0.50, 0.86)]  # R12 : plus haute, coin loin de l'anneau  # coin arrière rentré (loin de l'anneau)  # R11 : de l'éventail aux crans de l'anneau, recoupée en arcs par les creux
FAN_RAISE, PLATE_RAISE = 0.035, 0.032
RELIEF_STEP = 0.12  # pas de la grille de points intérieurs en zone plane (pouces)
RELIEF_STEP_FINE = 0.03  # pas là où le relief varie (pentes) ; les arêtes nettes viennent des points posés sur les bords


def inside(poly, y, z):
	"""Cette méthode permet de savoir si le point (y, z) est dans le polygone poly (règle pair-impair)."""
	n, c = len(poly), False
	for i in range(n):
		(y0, z0), (y1, z1) = poly[i], poly[(i + 1) % n]
		if (z0 > z) != (z1 > z) and y < y0 + (z - z0) * (y1 - y0) / (z1 - z0):
			c = not c
	return c


BACK_FACET = (-2.00, -0.28, 0.11, 0.035)  # facette lisse le long du dos entre les deux séries de crans (y0, y1, largeur, chute)
_BACK_PTS = []


def back_facet(y, z):
	"""Cette méthode permet de donner la chute de la facette lisse du dos (pan incliné vers le bord, R11) en (y, z)."""
	y0, y1, width, drop = BACK_FACET
	if not (y0 < y < y1):
		return 0.0
	if not _BACK_PTS:
		_BACK_PTS.extend(outline_part(BACK))
	zt = as_function(_BACK_PTS)(y)
	dist = zt - z
	return -drop * (1 - dist / width) if 0 <= dist < width else 0.0


def cup_local(c, y, z):
	"""Cette méthode permet d'exprimer (y, z) dans le repère d'un creux (axes de son ellipse, unités de ses demi-axes) :
	u le long du grand axe, v le long du petit axe (> 0 vers le dos)."""
	cy, cz, a, b, _, ang = c
	t = math.radians(ang)
	dy, dz = y - cy, z - cz
	return (dy * math.cos(t) + dz * math.sin(t)) / a, (-dy * math.sin(t) + dz * math.cos(t)) / b


def relief(y, z):
	"""Cette méthode permet de donner le relief des faces du manche en (y, z) : < 0 creusé (cuvettes à parois franches et
	fond plat), > 0 en surépaisseur (panneau en éventail, plaque quadrillée)."""
	cup = 0.0
	in_cup = False
	rmin = 9.0
	for c in FINGER_CUPS:
		u, v = cup_local(c, y, z)
		r = math.hypot(u, v)
		rmin = min(rmin, r)
		in_cup = in_cup or r < 1.0
		rise = smoothstep(-0.55, 0.25, v)  # le fond remonte vers le ventre et s'y fond : pas de bord en bas
		cup = max(cup, c[4] * rise * (1 - smoothstep(0.95, 1.0, r)))  # paroi raide en haut, bord en arête vive
	if in_cup:  # tout l'intérieur d'un creux prime sur la plaque et l'éventail (bords nets, pas de déchirures)
		return -cup
	facet = back_facet(y, z)
	if facet:
		return facet
	if inside(FAN_POLY, y, z):
		return FAN_RAISE
	if inside(PLATE_POLY, y, z):  # la plaque s'abaisse en approchant d'un creux : pas de marche sous l'arc du bas (ouvert)
		return PLATE_RAISE * smoothstep(1.0, 1.2, rmin)
	return 0.0


def relief_cap(bm, ring, sign):
	"""Cette méthode permet de boucher une face du manche (côté sign de x) par une triangulation de Delaunay contrainte :
	le contour (sommets de ring) reste en place, des points intérieurs en grille (plus serrée là où le relief varie) sont
	décalés en x selon relief(y, z)."""
	from mathutils import Vector
	from mathutils.geometry import delaunay_2d_cdt

	outline = [(v.co.y, v.co.z) for v in ring]
	n = len(outline)
	ys = [p[0] for p in outline]
	zs = [p[1] for p in outline]
	samples = outline + [((outline[k][0] + outline[(k + 1) % n][0]) / 2, (outline[k][1] + outline[(k + 1) % n][1]) / 2) for k in range(n)]

	def far_from_edge(y, z, d):
		return all((y - a) ** 2 + (z - b) ** 2 > d * d for a, b in samples)

	def near_feature_edge(y, z):
		"""Cette méthode permet d'écarter la grille des bords des creux, de la plaque et de l'éventail : seules les paires de
		points posés sur ces bords les dessinent (sinon triangles effilés et bords déchirés)."""
		for c in FINGER_CUPS:
			u, v = cup_local(c, y, z)
			r = math.hypot(u, v)
			if v > -0.4 and abs(r - 0.975) * min(c[2], c[3]) < 0.022:
				return True
		for poly in (PLATE_POLY, FAN_POLY):
			for (ya, za), (yb, zb) in zip(poly, poly[1:] + poly[:1]):
				dy, dz = yb - ya, zb - za
				t = max(0.0, min(1.0, ((y - ya) * dy + (z - za) * dz) / (dy * dy + dz * dz)))
				if math.hypot(y - ya - t * dy, z - za - t * dz) < 0.022 and all(math.hypot(*cup_local(c, y, z)) > 1.25 for c in FINGER_CUPS):
					return True
		return False

	pts = []
	for step, fine in ((RELIEF_STEP, False), (RELIEF_STEP_FINE, True)):
		row = 0
		z = min(zs) + step / 2
		while z < max(zs):
			y = min(ys) + step / 2 + (step / 2 if row % 2 else 0)
			while y < max(ys):
				if inside(outline, y, z):
					if fine:
						vals = [relief(y + dy, z + dz) for dy, dz in ((0, 0), (step, 0), (-step, 0), (0, step), (0, -step))]
						keep = max(vals) - min(vals) > 0.007
					else:
						keep = True
					if keep and far_from_edge(y, z, step * 0.45) and not near_feature_edge(y, z):
						pts.append((y, z))
				y += step
			z += step * 0.866
			row += 1
	# points posés de part et d'autre des bords (haut des creux, plaque, éventail) : arêtes nettes, sans marches d'escalier
	rim = []
	for cy, cz, ra, rb, _, ang in FINGER_CUPS:
		t = math.radians(ang)
		m = max(12, int(2 * math.pi * max(ra, rb) / 0.026))
		for k in range(m):
			a = 2 * math.pi * k / m
			if math.sin(a) < -0.3:  # arc du haut seulement : en bas, le creux se fond dans le ventre
				continue
			for f in (0.95, 1.0):
				u, v = ra * f * math.cos(a), rb * f * math.sin(a)
				rim.append((cy + u * math.cos(t) - v * math.sin(t), cz + u * math.sin(t) + v * math.cos(t)))
	for poly in (PLATE_POLY, FAN_POLY):
		for (ya, za), (yb, zb) in zip(poly, poly[1:] + poly[:1]):
			ln = math.hypot(yb - ya, zb - za)
			ny, nz = -(zb - za) / ln, (yb - ya) / ln
			for k in range(max(2, int(ln / 0.026))):
				t = (k + 0.5) / max(2, int(ln / 0.026))
				for o in (-0.006, 0.006):
					q = (ya + (yb - ya) * t + ny * o, za + (zb - za) * t + nz * o)
					if all(math.hypot(*cup_local(c, *q)) > 1.25 for c in FINGER_CUPS):  # le creux prime : pas de points mêlés près de son arc
						rim.append(q)
	pts += [p for p in rim if inside(outline, *p) and far_from_edge(p[0], p[1], 0.018)]
	coords = [Vector(p) for p in outline + pts]
	edges = [(k, (k + 1) % n) for k in range(n)]
	out_coords, _, out_faces, orig_verts, _, _ = delaunay_2d_cdt(coords, edges, [], 1, 1e-7)
	verts = []
	for k, co in enumerate(out_coords):
		src = [i for i in orig_verts[k] if i < n]
		if src:
			verts.append(ring[src[0]])
		else:
			d = relief(co.x, co.y)
			verts.append(bm.verts.new((sign * (SCALE_TH + d), co.x, co.y)))
	for f in out_faces:
		vs = [verts[i] for i in f]
		if sign < 0:
			vs.reverse()
		face = bm.faces.new(vs)
		face.smooth = True
	for v in ring:  # le contour des faces reste une arête vive
		for e in v.link_edges:
			if all(o in ring for o in e.verts):
				e.smooth = False


def build_scales(bm):
	"""Cette méthode permet de construire les plaquettes : un pavé au contour du manche, arêtes vives (R9), faces
	sculptées (R10) : creux de doigts en cuvette, panneau en éventail et plaque quadrillée en surépaisseur ; le contour
	CS:GO ne bouge pas."""
	build_slab(bm, scales_outline(), SCALE_TH, 0.015, 2, cap_fn=relief_cap)  # arrondi du bord ; R12 : plus petit que les crans


# --- UV ---------------------------------------------------------------------------------------------------------------
FRAME_UV = (-3.6, -0.75, 4.8)  # (y0, z0, côté) : soie + anneau, projection plane, texture 2:1 (un côté par moitié)
SCALES_UV = (-2.55, -0.85, 3.7)  # plaquettes, texture carrée (les deux faces se superposent) ; R9 : agrandie


def uv_planar(bm, box, split):
	"""Cette méthode permet de projeter les faces sur le plan (y, z) dans le carré box ; si split, chaque côté (signe de x)
	prend une moitié de la texture."""
	y0, z0, size = box
	uv = bm.loops.layers.uv.verify()
	for f in bm.faces:
		right = sum(v.co.x for v in f.verts) >= 0
		for loop in f.loops:
			c = loop.vert.co
			u = (c.y - y0) / size
			if split:
				u = u * 0.5 + (0.0 if right else 0.5)
			loop[uv].uv = (u, (c.z - z0) / size)


def uv_blade(bm, _box=None, _split=None):
	"""Cette méthode permet de déplier la lame en bande : u = position le long de la lame, v = hauteur au-dessus du
	tranchant (même échelle partout) ; côté droit (x >= 0) en bas de la texture, côté gauche en haut."""
	uv = bm.loops.layers.uv.verify()
	for f in bm.faces:
		right = sum(v.co.x for v in f.verts) >= 0
		for loop in f.loops:
			t, hgt = BLADE_UV_LOOPS[loop.vert]
			loop[uv].uv = (t, hgt / BLADE_H_MAX * 0.5 + (0.0 if right else 0.5))


def finish(bm, angle):
	"""Cette méthode permet d'orienter les normales vers l'extérieur et de marquer vives les arêtes plus anguleuses que angle."""
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
	for f in bm.faces:
		f.smooth = True
	for e in bm.edges:
		if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > angle:
			e.smooth = False


def material(name, rgb, metallic, rough):
	"""Cette méthode permet de créer un matériau Principled (couleur de vue = couleur de base) lorsqu'il n'existe pas encore."""
	mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
	mat.diffuse_color = (*rgb, 1.0)
	mat.use_nodes = True
	bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
	bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
	bsdf.inputs["Metallic"].default_value = metallic
	bsdf.inputs["Roughness"].default_value = rough
	return mat


def make_object(name, builder, uv_fn, uv_args, angle, mat, coll):
	"""Cette méthode permet de créer l'objet name (avec ses UV) dans coll en remplaçant l'ancien du même nom ; renvoie
	l'objet et son nombre de triangles."""
	old = bpy.data.objects.get(name)
	if old:
		bpy.data.objects.remove(old, do_unlink=True)
	bm = bmesh.new()
	builder(bm)
	finish(bm, angle)
	uv_fn(bm, *uv_args)
	tris = sum(len(f.verts) - 2 for f in bm.faces)
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	bm.free()
	mesh.materials.append(mat)
	ob = bpy.data.objects.new(name, mesh)
	coll.objects.link(ob)
	return ob, tris


def main():
	"""Cette méthode permet de (re)générer les trois objets du karambit dans la collection Karambit et d'en donner le poids."""
	coll = bpy.data.collections.get("Karambit") or bpy.data.collections.new("Karambit")
	if coll.name not in bpy.context.scene.collection.children:
		bpy.context.scene.collection.children.link(coll)
	steel = material("Karambit_BladeSteel", (0.62, 0.63, 0.64), 1.0, 0.33)  # PBR de la M9 : métal 1, rugosité 0,3-0,4
	frame = material("Karambit_FrameSteel", (0.51, 0.515, 0.52), 1.0, 0.37)  # même acier que la lame
	scales = material("Karambit_Scales", (0.05, 0.05, 0.055), 0.0, 0.70)
	counts = {}
	for name, builder, uv_fn, uv_args, angle, mat in (
		("Karambit_Blade", build_blade, uv_blade, (), SHARP_ANGLE, steel),
		("Karambit_Frame", build_frame, uv_planar, (FRAME_UV, True), SHARP_ANGLE, frame),
		("Karambit_Scales", build_scales, uv_planar, (SCALES_UV, False), math.radians(32), scales),  # R11 : arêtes des creux nettes
	):
		_, counts[name] = make_object(name, builder, uv_fn, uv_args, angle, mat, coll)
	print(f"[karambit] triangles {counts} total {sum(counts.values())}")


main()
