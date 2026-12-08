"""Karambit (lame fixe, type Fox / Tecnica) : modèle Blender procédural, formes + UV (#695).

Lancé en arrière-plan (`blender -b --factory-startup --python build_karambit.py`) ou par `exec` dans Blender, suivi de
`make_textures.py` (même espace de noms) pour les cartes PBR.
Mêmes conventions que le Ka-Bar (`assets/kabar_knife/build_knife.py`) : 1 unité = 1 pouce, pointe vers +Y, dos de lame
vers +Z, épaisseur sur X, origine au pied de la lame (fin de la soie, ligne d'émouture). À l'export : 0,3125 stud par
pouce, comme le Ka-Bar (`assets/kabar_viewmodel/export_mesh.py`).
Références : photos Wikimedia Commons (`Karambit (Tecnica 1).jpg`, `Karambit (Istintiva).jpg`, `Karambits.jpg`,
`Modern Tactical Kerambit…jpg`) et le karambit de CS:GO (`csgo-couteaux-toutes-animations.mp4`, 5:21-5:38).
Trois objets, un par matériau : Karambit_Blade (lame), Karambit_Frame (soie pleine, anneau, vis : acier),
Karambit_Scales (plaquettes du manche).
"""

import math

import bmesh
import bpy

SHARP_ANGLE = math.radians(35)

# Longueur de lame : "A" = proportions réelles (corde 6,9 cm), "B" = proportion du karambit de CS:GO (corde ~7,8 cm).
# Choix à faire en vue du tireur ; la planche peut forcer la variante en définissant KARAMBIT_BLADE avant l'exec.
BLADE_VARIANT = globals().get("KARAMBIT_BLADE", "A")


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


def offset_outline(pts, d):
	"""Cette méthode permet de rentrer un contour fermé (y, z) de d vers l'intérieur (déplacement le long des normales lissées)."""
	n = len(pts)
	area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
	sign = 1.0 if area > 0 else -1.0  # sens trigonométrique : l'intérieur est à gauche des arêtes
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
	return out


def build_slab(bm, outline, half_w, radius, layers):
	"""Cette méthode permet de construire une plaque d'épaisseur 2*half_w au contour donné, arêtes arrondies de rayon radius.
	Renvoie les deux faces planes (triangulées : le contour peut être concave)."""
	profile = []
	for k in range(layers, -1, -1):
		a = math.pi / 2 * k / layers
		profile.append((-(half_w - radius + radius * math.sin(a)), radius * (1 - math.cos(a))))
	for k in range(layers + 1):
		a = math.pi / 2 * k / layers
		profile.append((half_w - radius + radius * math.sin(a), radius * (1 - math.cos(a))))
	sections = [[(x, y, z) for y, z in offset_outline(outline, inset)] for x, inset in profile]
	_, caps = loft(bm, sections)
	for f in caps:  # face plane : arêtes vives, sinon les normales lissées strient les longs triangles
		for e in f.edges:
			e.smooth = False
	bmesh.ops.triangulate(bm, faces=caps, quad_method="BEAUTY", ngon_method="EAR_CLIP")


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


# --- Lame : griffe en arc de cercle, dos sur l'arc extérieur, tranchant concave à l'intérieur ---------------------
BLADE_R = {"A": 2.10, "B": 2.35}[BLADE_VARIANT]  # rayon du dos (pouces) : corde 2,73 po (A) ou 3,10 po (B)
BLADE_SPINE_Z = 0.50  # dos au pied de la lame = dos de la soie
BLADE_SWEEP = math.radians(95)  # angle balayé : pointe vers le bas, un peu vers l'arrière (photos, CS:GO)
CENTER_Y, CENTER_Z = 0.0, BLADE_SPINE_Z - BLADE_R
# Hauteur de lame (dos - tranchant) selon la fraction d'arc : large au pied, effilée vers la pointe.
BLADE_H = [(0.0, 1.05), (0.3, 0.98), (0.6, 0.78), (0.82, 0.48), (0.94, 0.21), (1.0, 0.0)]
BLADE_TH = [(0.0, 0.085), (0.6, 0.08), (0.9, 0.055), (1.0, 0.03)]  # demi-épaisseur du dos
GRIND = 0.40  # hauteur du biseau principal (fraction de la hauteur de lame, réf. CS:GO)
THUMB_F, THUMB_W, THUMB_H = 0.08, 0.065, 0.08  # bosse d'appui du pouce sur le dos (fraction d'arc, largeur, relief)
CHOIL_F, CHOIL_W, CHOIL_D = 0.045, 0.022, 0.12  # creux non affûté au pied du tranchant


def blade_radii(f):
	"""Cette méthode permet de lire les rayons du dos et du tranchant (depuis le centre de l'arc) à la fraction d'arc f."""
	s_spine = BLADE_R + THUMB_H * math.exp(-(((f - THUMB_F) / THUMB_W) ** 2))
	choil = CHOIL_D * math.exp(-(((f - CHOIL_F) / CHOIL_W) ** 2))
	s_edge = BLADE_R - hermite(BLADE_H, f) + choil
	return s_spine, s_edge


def blade_section(f):
	"""Cette méthode permet de calculer la section de lame à la fraction d'arc f : biseau plat sur 40 % de la hauteur à
	arête nette, micro-biseau au tranchant, dos chanfreiné."""
	s_spine, s_edge = blade_radii(f)
	h = max(s_spine - s_edge, 1e-4)
	th = hermite(BLADE_TH, f)
	eb = min(0.03, 0.2 * h)
	cv = min(0.03, 0.15 * h)
	ch = min(0.03, th * 0.6)
	right = [(0.010, s_edge + eb), (th, s_edge + GRIND * h), (th, s_spine - cv), (th - ch, s_spine)]
	left = [(-x, s) for x, s in reversed(right)]
	pts = [(0.0, s_edge)] + right + left
	theta = f * BLADE_SWEEP
	sy, cz = math.sin(theta), math.cos(theta)
	return [(x, CENTER_Y + s * sy, CENTER_Z + s * cz) for x, s in pts]


def blade_tip():
	"""Cette méthode permet de donner la position (y, z) de la pointe."""
	return CENTER_Y + BLADE_R * math.sin(BLADE_SWEEP), CENTER_Z + BLADE_R * math.cos(BLADE_SWEEP)


def build_blade(bm):
	"""Cette méthode permet de construire la lame, du pied (contre la soie) à la pointe, arêtes du biseau marquées vives."""
	steps = 60
	rings, _ = loft(bm, [blade_section(i / steps) for i in range(steps)], cap=False)
	bm.faces.new(list(reversed(rings[0])))
	ty, tz = blade_tip()
	tip = bm.verts.new((0.0, ty, tz))
	last = rings[-1]
	for k in range(len(last)):
		bm.faces.new((last[k], last[(k + 1) % len(last)], tip))
	for a, b in zip(rings, rings[1:]):  # lignes du biseau et du micro-biseau : arêtes nettes
		for k in (1, 2, 7, 8):
			e = bm.edges.get((a[k], b[k]))
			if e:
				e.smooth = False


# --- Manche : soie pleine (acier) prise entre deux plaquettes, courbé vers le tranchant, anneau au bout --------------
HANDLE_Y1 = -3.35  # bout arrière de la soie, arrêté dans l'anneau
HANDLE_TOP = [(-3.35, 0.42), (-1.7, 0.48), (0.0, 0.50), (0.4, 0.50)]  # dos de la soie avant courbure, à plat au pied de lame
# Ventre : trois creux de doigts, puis petite garde qui descend au pied de la lame (hauteur de lame 1,05 po).
HANDLE_BOT = [
	(-3.35, -0.40),
	(-2.75, -0.36),
	(-2.15, -0.46),
	(-1.6, -0.36),
	(-1.0, -0.46),
	(-0.45, -0.40),
	(-0.12, -0.49),
	(0.0, -0.55),
]
BEND = 0.38  # descente du bout arrière vers le tranchant (courbure en banane)
RING_Y, RING_Z = -3.9, -0.58  # centre de l'anneau
RING_R_IN, RING_R_OUT = 0.50, 0.76  # diamètre intérieur ~2,5 cm (un index ganté)
FRAME_TH = 0.085  # demi-épaisseur de la soie
RING_TH = FRAME_TH * 1.15  # demi-épaisseur de l'anneau (+15 % sur la tranche, réf. CS:GO)
SCALE_TH = 0.24  # demi-épaisseur du manche avec plaquettes
SCALE_MARGIN = 0.05  # soie visible autour des plaquettes (réf. 3)
SCALE_FRONT, SCALE_TIP, SCALE_BACK = -0.30, -0.10, -3.0  # avant des plaquettes en flèche (coins, pointe), arrière
SCREWS_Y = (-0.8, -2.55)


def bend(y):
	"""Cette méthode permet de calculer la descente du manche à l'abscisse y (0 au pied de la lame)."""
	return -BEND * (y / HANDLE_Y1) ** 2


def handle_top(y):
	"""Cette méthode permet de lire le dos de la soie à l'abscisse y."""
	return hermite(HANDLE_TOP, y) + bend(y)


def handle_bot(y):
	"""Cette méthode permet de lire le ventre de la soie à l'abscisse y."""
	return hermite(HANDLE_BOT, y) + bend(y)


def frange(a, b, n):
	"""Cette méthode permet de lister n+1 valeurs régulières de a à b inclus."""
	return [a + (b - a) * i / n for i in range(n + 1)]


def frame_outline():
	"""Cette méthode permet de tracer le contour (y, z) de la soie : dos d'avant en arrière, puis ventre d'arrière en avant."""
	top = [(y, handle_top(y)) for y in frange(0.0, HANDLE_Y1, 48)]
	bot = [(y, handle_bot(y)) for y in frange(HANDLE_Y1, 0.0, 64)]
	return top + bot


def scales_outline():
	"""Cette méthode permet de tracer le contour des plaquettes : soie visible tout autour, avant en flèche, arrière arrondi."""
	m = SCALE_MARGIN
	top = [(y, handle_top(y) - m) for y in frange(SCALE_FRONT, SCALE_BACK, 36)]
	zt, zb = handle_top(SCALE_BACK) - m, handle_bot(SCALE_BACK) + m
	zc, hh = (zt + zb) / 2, (zt - zb) / 2
	back = [(SCALE_BACK - 0.13 * math.sin(t), zc + hh * math.cos(t)) for t in frange(0.0, math.pi, 12)[1:-1]]
	bot = [(y, handle_bot(y) + m) for y in frange(SCALE_BACK, SCALE_FRONT, 44)]
	tip = [(SCALE_TIP, (handle_top(SCALE_TIP) + handle_bot(SCALE_TIP)) / 2)]
	return top + back + bot + tip


def build_frame(bm):
	"""Cette méthode permet de construire la soie pleine, l'anneau et les vis des plaquettes (tout l'acier hors lame)."""
	build_slab(bm, frame_outline(), FRAME_TH, 0.02, 2)
	c = 0.03
	ring_sec = [
		(RING_TH - c, RING_R_IN),
		(RING_TH, RING_R_IN + c),
		(RING_TH, RING_R_OUT - c),
		(RING_TH - c, RING_R_OUT),
		(-RING_TH + c, RING_R_OUT),
		(-RING_TH, RING_R_OUT - c),
		(-RING_TH, RING_R_IN + c),
		(-RING_TH + c, RING_R_IN),
	]
	sections = []
	for k in range(64):
		a = 2 * math.pi * k / 64
		sections.append([(x, RING_Y + r * math.cos(a), RING_Z + r * math.sin(a)) for x, r in ring_sec])
	loft(bm, sections, close_loop=True)
	# Vis à tête plate chanfreinée, empreinte ronde, posées sur les deux faces des plaquettes.
	head = [(0.0, 0.010), (0.032, 0.010), (0.036, 0.020), (0.072, 0.020), (0.088, 0.008), (0.088, -0.01), (0.0, -0.01)]
	for y in SCREWS_Y:
		z = (handle_top(y) + handle_bot(y)) / 2
		for side in (1, -1):
			revolve_x(bm, head, (y, z, SCALE_TH), side)


def build_scales(bm):
	"""Cette méthode permet de construire les plaquettes : un pavé au contour du manche, arêtes largement arrondies."""
	build_slab(bm, scales_outline(), SCALE_TH, 0.09, 6)


# --- UV : projections planes par côté (x >= 0 à gauche de la texture, x < 0 à droite) -------------------------------
BLADE_UV = (-0.05, BLADE_SPINE_Z + 0.15 - 2.8, 2.8)  # (y0, z0, côté du carré couvert) : lame, texture 2:1
FRAME_UV = (-4.75, -1.55, 5.0)  # soie + anneau, texture 2:1
SCALES_UV = (-3.4, -1.3, 3.6)  # plaquettes, texture carrée (les deux faces se superposent)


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


def make_object(name, builder, uv_box, split, angle, mat, coll):
	"""Cette méthode permet de créer l'objet name (avec ses UV) dans coll en remplaçant l'ancien du même nom."""
	old = bpy.data.objects.get(name)
	if old:
		bpy.data.objects.remove(old, do_unlink=True)
	bm = bmesh.new()
	builder(bm)
	finish(bm, angle)
	uv_planar(bm, uv_box, split)
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	bm.free()
	mesh.materials.append(mat)
	ob = bpy.data.objects.new(name, mesh)
	coll.objects.link(ob)
	return ob


def report():
	"""Cette méthode permet d'afficher les mesures utiles (corde de lame, longueur hors tout) en pouces et en cm."""
	ty, tz = blade_tip()
	mid = (BLADE_SPINE_Z + handle_bot(0.0)) / 2
	chord = math.hypot(ty, tz - mid)
	total = max(ty, BLADE_R + CENTER_Y) - (RING_Y - RING_R_OUT)
	print(f"[karambit {BLADE_VARIANT}] corde {chord:.2f} po = {chord * 2.54:.1f} cm ; hors tout {total:.2f} po = {total * 2.54:.1f} cm")


def main():
	"""Cette méthode permet de (re)générer les trois objets du karambit dans la collection Karambit."""
	coll = bpy.data.collections.get("Karambit") or bpy.data.collections.new("Karambit")
	if coll.name not in bpy.context.scene.collection.children:
		bpy.context.scene.collection.children.link(coll)
	steel = material("Karambit_BladeSteel", (0.62, 0.63, 0.64), 1.0, 0.33)  # PBR de la M9 : métal 1, rugosité 0,3-0,4
	frame = material("Karambit_FrameSteel", (0.42, 0.42, 0.43), 1.0, 0.45)
	scales = material("Karambit_Scales", (0.05, 0.05, 0.055), 0.0, 0.70)
	make_object("Karambit_Blade", build_blade, BLADE_UV, True, SHARP_ANGLE, steel, coll)
	make_object("Karambit_Frame", build_frame, FRAME_UV, True, SHARP_ANGLE, frame, coll)
	make_object("Karambit_Scales", build_scales, SCALES_UV, False, math.radians(70), scales, coll)
	report()


main()
