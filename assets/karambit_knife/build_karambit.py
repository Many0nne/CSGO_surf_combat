"""Karambit (lame fixe, type Fox / Tecnica) : modèle Blender procédural, forme seule (étape 1 de #695, sans UV ni textures).

Lancé en arrière-plan (`blender -b --factory-startup --python build_karambit.py`) ou par `exec` dans Blender.
Mêmes conventions que le Ka-Bar (`assets/kabar_knife/build_knife.py`) : 1 unité = 1 pouce, pointe vers +Y, dos de lame
vers +Z, épaisseur sur X, origine au pied de la lame (avant des plaquettes). Le Ka-Bar à l'échelle réelle (30 cm) sert
d'étalon : le karambit vise 17-20 cm hors tout, lame de 6-7 cm de corde.
Références : photos Wikimedia Commons (`Karambit (Tecnica 1).jpg`, `Karambit (Istintiva).jpg`, `Karambits.jpg`,
`Modern Tactical Kerambit…jpg`) et le karambit de CS:GO (`csgo-couteaux-toutes-animations.mp4`, 5:21-5:38).
Trois objets, un par matériau : Karambit_Blade (lame), Karambit_Frame (soie pleine + anneau, acier),
Karambit_Scales (plaquettes du manche).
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


def loft(bm, sections, close_loop=False, cap=True):
	"""Cette méthode permet de relier des sections de même nombre de sommets (listes de (x, y, z)) en une coque fermée.
	Boucle fermée (anneau) si close_loop, sinon les deux bouts sont bouchés par une face lorsque cap est vrai."""
	rings = [[bm.verts.new(p) for p in s] for s in sections]
	n = len(rings[0])
	pairs = list(zip(rings, rings[1:]))
	if close_loop:
		pairs.append((rings[-1], rings[0]))
	for a, b in pairs:
		for k in range(n):
			bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
	if cap and not close_loop:
		bm.faces.new(list(reversed(rings[0])))
		bm.faces.new(rings[-1])
	return rings


# --- Lame : griffe en arc de cercle, dos sur l'arc extérieur, tranchant concave à l'intérieur ---------------------
BLADE_R = 2.05  # rayon du dos (pouces)
BLADE_SPINE_Z = 0.47  # hauteur du dos au pied de la lame
BLADE_SWEEP = math.radians(95)  # angle balayé : pointe vers le bas, un peu vers l'arrière (photos, CS:GO)
CENTER_Y, CENTER_Z = 0.0, BLADE_SPINE_Z - BLADE_R
# Hauteur de lame (dos - tranchant) selon la fraction d'arc : large au pied, effilée vers la pointe.
BLADE_H = [(0.0, 0.92), (0.3, 0.88), (0.6, 0.72), (0.82, 0.45), (0.94, 0.2), (1.0, 0.0)]
BLADE_TH = [(0.0, 0.085), (0.6, 0.08), (0.9, 0.055), (1.0, 0.03)]  # demi-épaisseur du dos
BLADE_ROOT_BACK = 0.35  # la lame rentre sous les plaquettes (pouces), cachée


def blade_section(f):
	"""Cette méthode permet de calculer la section de lame à la fraction d'arc f (émouture plate, petit biseau, dos chanfreiné)."""
	h = hermite(BLADE_H, f)
	th = hermite(BLADE_TH, f)
	theta = f * BLADE_SWEEP
	s_spine = BLADE_R
	s_edge = BLADE_R - h
	eb = min(0.045, 0.25 * h)
	cv = min(0.03, 0.15 * h)
	ch = min(0.03, th * 0.6)
	right = [(0.012, s_edge + eb), (th, s_edge + 0.55 * h), (th, s_spine - cv), (th - ch, s_spine)]
	left = [(-x, s) for x, s in reversed(right)]
	pts = [(0.0, s_edge)] + right + left
	sy, cz = math.sin(theta), math.cos(theta)
	return [(x, CENTER_Y + s * sy, CENTER_Z + s * cz) for x, s in pts]


def build_blade(bm):
	"""Cette méthode permet de construire la lame (talon droit caché sous les plaquettes, puis l'arc jusqu'à la pointe)."""
	root = blade_section(0.0)
	mid = sum(p[2] for p in root) / len(root)
	sections = [[(x, y - BLADE_ROOT_BACK, mid + (z - mid) * 0.9) for x, y, z in root]]  # talon caché sous les plaquettes
	steps = 40
	sections += [blade_section(i / steps) for i in range(steps)]
	rings = loft(bm, sections, cap=False)
	bm.faces.new(list(reversed(rings[0])))
	theta = BLADE_SWEEP
	tip = bm.verts.new((0.0, CENTER_Y + BLADE_R * math.sin(theta), CENTER_Z + BLADE_R * math.cos(theta)))
	last = rings[-1]
	for k in range(len(last)):
		bm.faces.new((last[k], last[(k + 1) % len(last)], tip))


# --- Manche : soie pleine (acier) prise entre deux plaquettes, courbé vers le tranchant, anneau au bout --------------
HANDLE_Y1 = -3.4  # bout arrière de la soie, arrêté au bord de l'anneau
SCALES_Y1 = -3.15  # bout arrière des plaquettes (l'anneau prend le relais)
HANDLE_TOP = [(-3.4, 0.40), (-1.7, 0.44), (0.0, 0.47)]  # dos du manche avant courbure
# Ventre du manche : trois creux de doigts (index dans l'anneau, majeur / annulaire / auriculaire dessous).
HANDLE_BOT = [(-3.4, -0.40), (-2.75, -0.36), (-2.15, -0.46), (-1.6, -0.36), (-1.0, -0.46), (-0.5, -0.38), (0.0, -0.45)]
BEND = 0.38  # descente du bout arrière vers le tranchant (courbure en banane)
RING_Y, RING_Z = -3.9, -0.58  # centre de l'anneau
RING_R_IN, RING_R_OUT = 0.50, 0.76  # diamètre intérieur ~2,5 cm (un index ganté)
FRAME_TH = 0.085  # demi-épaisseur de la soie et de l'anneau
SCALE_TH = 0.24  # demi-épaisseur du manche avec plaquettes


def bend(y):
	"""Cette méthode permet de calculer la descente du manche à l'abscisse y (0 au pied de la lame)."""
	return -BEND * (y / HANDLE_Y1) ** 2


def handle_profile(y, inset=0.0):
	"""Cette méthode permet de lire le dos et le ventre du manche à l'abscisse y, rentrés de inset (plaquettes)."""
	return hermite(HANDLE_TOP, y) + bend(y) - inset, hermite(HANDLE_BOT, y) + bend(y) + inset


def rounded_section(half_w, top, bot, r, segs=4):
	"""Cette méthode permet de tracer un rectangle (x, z) à coins arrondis de rayon r, dans le sens trigonométrique."""
	r = min(r, half_w * 0.95, (top - bot) / 2 * 0.95)
	pts = []
	corners = [(half_w - r, top - r, 0), (-half_w + r, top - r, 90), (-half_w + r, bot + r, 180), (half_w - r, bot + r, 270)]
	for cx, cz, a0 in corners:
		for k in range(segs + 1):
			a = math.radians(a0 + 90 * k / segs)
			pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
	return pts


def build_frame(bm):
	"""Cette méthode permet de construire la soie pleine (bande d'acier visible entre les plaquettes) et l'anneau."""
	ys = [HANDLE_Y1 + (0.0 - HANDLE_Y1) * i / 30 for i in range(31)]
	sections = []
	for y in ys:
		top, bot = handle_profile(y)
		sections.append([(x, y, z) for x, z in rounded_section(FRAME_TH, top, bot, 0.03, 2)])
	loft(bm, sections)
	# Anneau : section rectangulaire chanfreinée balayée autour de l'axe X.
	ring_sec = [
		(FRAME_TH - 0.03, RING_R_IN),
		(FRAME_TH, RING_R_IN + 0.03),
		(FRAME_TH, RING_R_OUT - 0.03),
		(FRAME_TH - 0.03, RING_R_OUT),
		(-FRAME_TH + 0.03, RING_R_OUT),
		(-FRAME_TH, RING_R_OUT - 0.03),
		(-FRAME_TH, RING_R_IN + 0.03),
		(-FRAME_TH + 0.03, RING_R_IN),
	]
	sections = []
	for k in range(48):
		a = 2 * math.pi * k / 48
		sections.append([(x, RING_Y + r * math.cos(a), RING_Z + r * math.sin(a)) for x, r in ring_sec])
	loft(bm, sections, close_loop=True)


def build_scales(bm):
	"""Cette méthode permet de construire les plaquettes (volume arrondi autour de la soie, bout arrière arrondi)."""
	n = 30
	sections = []
	for i in range(n + 1):
		y = SCALES_Y1 + (0.0 - SCALES_Y1) * i / n
		top, bot = handle_profile(y, inset=0.03)
		# Bouts arrondis : la plaquette s'amincit sur les derniers 0,15 pouce.
		end = min(smoothstep(0.0, 0.15, y - SCALES_Y1), smoothstep(0.0, 0.10, -y))
		w = FRAME_TH + 0.01 + (SCALE_TH - FRAME_TH - 0.01) * (0.35 + 0.65 * end)
		sections.append([(x, y, z) for x, z in rounded_section(w, top, bot, 0.14, 4)])
	loft(bm, sections)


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


def make_object(name, builder, angle, mat, coll):
	"""Cette méthode permet de créer l'objet name dans coll en remplaçant l'ancien du même nom."""
	old = bpy.data.objects.get(name)
	if old:
		bpy.data.objects.remove(old, do_unlink=True)
	bm = bmesh.new()
	builder(bm)
	finish(bm, angle)
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	bm.free()
	mesh.materials.append(mat)
	ob = bpy.data.objects.new(name, mesh)
	coll.objects.link(ob)
	return ob


def main():
	"""Cette méthode permet de (re)générer les trois objets du karambit dans la collection Karambit."""
	coll = bpy.data.collections.get("Karambit") or bpy.data.collections.new("Karambit")
	if coll.name not in bpy.context.scene.collection.children:
		bpy.context.scene.collection.children.link(coll)
	steel = material("Karambit_BladeSteel", (0.55, 0.56, 0.57), 1.0, 0.35)
	frame = material("Karambit_FrameSteel", (0.42, 0.42, 0.43), 1.0, 0.40)
	scales = material("Karambit_Scales", (0.06, 0.06, 0.065), 0.0, 0.55)
	make_object("Karambit_Blade", build_blade, SHARP_ANGLE, steel, coll)
	make_object("Karambit_Frame", build_frame, SHARP_ANGLE, frame, coll)
	make_object("Karambit_Scales", build_scales, math.radians(70), scales, coll)


main()
