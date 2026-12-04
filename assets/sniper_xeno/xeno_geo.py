"""Outils de géométrie du sniper « créature » (#658), pour Blender sans interface : balayages (coques, tubes,
dents), ellipsoïdes, fusion par remaillage voxel, matériaux Workbench, passage de repère Roblox ↔ Blender.

Repère Blender du modèle : X à droite, +Y vers la gueule, +Z en haut, 1 unité = 1 stud. Roblox = (x, z, -y).
"""

import math

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

# Roblox (x, y, z) → Blender (x, -z, y)
P = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))


def rbx_to_bl(v):
	"""Cette méthode permet de passer un point ou un vecteur Roblox (triplet) dans le repère Blender."""
	return Vector((v[0], -v[2], v[1]))


def bl_to_rbx(v):
	"""Cette méthode permet de passer un point ou un vecteur Blender dans le repère Roblox (liste de 3 nombres)."""
	return [v[0], v[2], -v[1]]


def cframe(c):
	"""Cette méthode permet de lire une CFrame Roblox (12 composantes) en (rotation 3x3, translation), repère Roblox."""
	x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = c
	return Matrix(((r00, r01, r02), (r10, r11, r12), (r20, r21, r22))), Vector((x, y, z))


def relative(parent, child):
	"""Cette méthode permet d'exprimer une CFrame (rotation, translation) dans le repère d'une autre (parent⁻¹ · enfant)."""
	pr, pt = parent
	cr, ct = child
	inv = pr.transposed()
	return inv @ cr, inv @ (ct - pt)


def to_blender_matrix(rot, pos):
	"""Cette méthode permet de convertir une CFrame Roblox en matrice monde Blender pour un objet dont le maillage local
	est déjà en axes Blender (pièce construite en Blender) : P·R·Pᵀ, P·t."""
	m = (P @ rot @ P.transposed()).to_4x4()
	m.translation = P @ pos
	return m


def smoothstep(e0, e1, x):
	"""Cette méthode permet d'adoucir une transition entre e0 et e1 (0 avant, 1 après, dérivée nulle aux bords)."""
	t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
	return t * t * (3 - 2 * t)


def keyed(keys, y):
	"""Cette méthode permet d'interpoler en Catmull-Rom les valeurs d'une table de clés (y, v1, v2…) triée par y
	décroissant ou croissant, lorsqu'on échantillonne un profil de coque."""
	ks = sorted(keys, key=lambda k: k[0])
	if y <= ks[0][0]:
		return list(ks[0][1:])
	if y >= ks[-1][0]:
		return list(ks[-1][1:])
	for i in range(len(ks) - 1):
		if ks[i][0] <= y <= ks[i + 1][0]:
			break
	p0, p1, p2, p3 = ks[max(i - 1, 0)], ks[i], ks[i + 1], ks[min(i + 2, len(ks) - 1)]
	t = (y - p1[0]) / (p2[0] - p1[0])
	out = []
	for k in range(1, len(p1)):
		a, b, c, d = p0[k], p1[k], p2[k], p3[k]
		v = 0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
		# pas de dépassement : la valeur reste entre ses deux clés voisines
		out.append(min(max(v, min(b, c)), max(b, c)))
	return out


def catmull(points, steps):
	"""Cette méthode permet de lisser une polyligne de points de contrôle en courbe Catmull-Rom de `steps` points."""
	pts = [Vector(p) for p in points]
	n = len(pts)
	out = []
	for s in range(steps):
		u = s / (steps - 1) * (n - 1)
		i = min(int(u), n - 2)
		t = u - i
		p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, n - 1)]
		out.append(
			0.5
			* (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)
		)
	return out


def resample(points, step):
	"""Cette méthode permet de rééchantillonner une polyligne à pas constant (longueur d'arc) lorsqu'on balaie un tube."""
	pts = [Vector(p) for p in points]
	lengths = [0.0]
	for a, b in zip(pts, pts[1:]):
		lengths.append(lengths[-1] + (b - a).length)
	total = lengths[-1]
	count = max(2, int(total / step) + 1)
	out, j = [], 0
	for k in range(count):
		d = total * k / (count - 1)
		while j < len(pts) - 2 and lengths[j + 1] < d:
			j += 1
		seg = lengths[j + 1] - lengths[j]
		t = 0 if seg == 0 else (d - lengths[j]) / seg
		out.append(pts[j].lerp(pts[j + 1], t))
	return out


def frames(points, up=Vector((0, 0, 1))):
	"""Cette méthode permet de calculer des repères (tangente, côté, normale) transportés le long d'une courbe, sans
	torsion, la normale de départ étant la plus proche de `up`."""
	n = len(points)
	tangents = [(points[min(i + 1, n - 1)] - points[max(i - 1, 0)]).normalized() for i in range(n)]
	t0 = tangents[0]
	normal = up - t0 * up.dot(t0)
	if normal.length < 1e-4:
		normal = Vector((1, 0, 0)) - t0 * t0.x
	normal.normalize()
	out = []
	prev = t0
	for t in tangents:
		normal = prev.rotation_difference(t) @ normal
		normal = (normal - t * normal.dot(t)).normalized()
		out.append((t, t.cross(normal), normal))
		prev = t
	return out


def sweep(bm, points, ring, segments, up=Vector((0, 0, 1)), caps=(True, True), frame_list=None):
	"""Cette méthode permet de balayer une section le long d'une courbe dans un bmesh : `ring(i, angle)` rend l'écart
	(côté, normale) du point de section ; les bouts sont fermés en éventail. Renvoie les anneaux de sommets."""
	fr = frame_list or frames(points, up)
	rings = []
	for i, (p, (t, side, nrm)) in enumerate(zip(points, fr)):
		verts = []
		for j in range(segments):
			u, v = ring(i, 2 * math.pi * j / segments)
			verts.append(bm.verts.new(p + side * u + nrm * v))
		rings.append(verts)
	for a, b in zip(rings, rings[1:]):
		for j in range(segments):
			k = (j + 1) % segments
			bm.faces.new((a[j], a[k], b[k], b[j]))
	for end, flag in ((0, caps[0]), (-1, caps[1])):
		if flag:
			c = bm.verts.new(points[end])
			r = rings[end]
			for j in range(segments):
				bm.faces.new((r[j], r[(j + 1) % segments], c))
	return rings


def superellipse(a, bu, bd, n=2.4):
	"""Cette méthode permet de donner l'écart (côté, normale) d'une section super-elliptique à l'angle `th` : demi-largeur
	a, demi-hauteurs bu (dessus) et bd (dessous), exposant n (2 = ellipse, plus = plus carré)."""

	def at(th):
		c, s = math.cos(th), math.sin(th)
		u = a * math.copysign(abs(c) ** (2 / n), c)
		v = (bu if s > 0 else bd) * math.copysign(abs(s) ** (2 / n), s)
		return u, v

	return at


def hull(bm, keys, y0, y1, steps, segments, mod=None, x=0.0, n=2.4, round_ends=0.12):
	"""Cette méthode permet de construire une coque le long de Y (de y0 à y1) à partir d'une table de profil
	(y, centre z, demi-largeur, demi-hauteur dessus, dessous) ; `mod(y, th, u, v)` déforme la section (sillons, côtes).
	Les bouts sont arrondis en calotte sur `round_ends` : pas de face plate qui ferait une marche après la fusion."""
	ys = [y0 + (y1 - y0) * i / (steps - 1) for i in range(steps)]
	pts, profs = [], []
	for y in ys:
		zc, a, bu, bd = keyed(keys, y)
		d = min(abs(y - y0), abs(y1 - y))
		f = max(0.03, math.sqrt(1 - (1 - min(d, round_ends) / round_ends) ** 2)) if round_ends else 1.0
		pts.append(Vector((x, y, zc)))
		profs.append((a * f, bu * f, bd * f))
	fr = [(Vector((0, 1 if y1 > y0 else -1, 0)), Vector((1 if y1 > y0 else -1, 0, 0)), Vector((0, 0, 1)))] * steps

	def ring(i, th):
		a, bu, bd = profs[i]
		u, v = superellipse(a, bu, bd, n)(th)
		if mod:
			u, v = mod(ys[i], th, u, v)
		return u, v

	return sweep(bm, pts, ring, segments, frame_list=fr)


def tube(bm, points, radius, segments=10, step=0.02, up=Vector((0, 0, 1)), caps=(True, True), bump=None, flat=1.0):
	"""Cette méthode permet de balayer un tube le long d'une courbe lissée : `radius(t)` (t de 0 à 1 le long de la
	courbe), `bump(t, angle)` multiplie le rayon (anneaux, rides), `flat` aplatit la section suivant la normale."""
	pts = resample(points, step)
	n = len(pts)

	def ring(i, th):
		t = i / (n - 1)
		r = radius(t) * (bump(t, th) if bump else 1.0)
		return r * math.cos(th), r * math.sin(th) * flat

	return sweep(bm, pts, ring, segments, up=up, caps=caps)


def ellipsoid(bm, center, radii, segments=16, rings=10, rot=None):
	"""Cette méthode permet d'ajouter un ellipsoïde (centre, demi-axes, rotation facultative) au bmesh."""
	m = Matrix.Translation(Vector(center)) @ (rot.to_4x4() if rot else Matrix.Identity(4))
	m = m @ Matrix.Diagonal((radii[0], radii[1], radii[2], 1))
	bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=1.0, matrix=m)


def wrinkle(scale, amount, seed=0.0):
	"""Cette méthode permet de rendre une fonction de rides (bruit de Perlin) pour `tube(bump=…)` : rayon × (1 ± amount)."""

	def at(t, th):
		return 1.0 + amount * noise.noise(Vector((t * scale, math.cos(th) * 1.5 + seed, math.sin(th) * 1.5)))

	return at


def rings_bump(count, depth, sharp=3.0):
	"""Cette méthode permet de rendre une fonction d'anneaux réguliers (segments, vertèbres) pour `tube(bump=…)`."""

	def at(t, th):
		return 1.0 + depth * (abs(math.sin(math.pi * t * count)) ** sharp)

	return at


def mesh_object(name, bm, material=None, collection=None):
	"""Cette méthode permet de créer l'objet Blender d'un bmesh (normales recalculées, ombrage lisse) et de lui
	donner son matériau."""
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	me = bpy.data.meshes.new(name)
	bm.to_mesh(me)
	bm.free()
	obj = bpy.data.objects.new(name, me)
	(collection or bpy.context.scene.collection).objects.link(obj)
	me.shade_smooth()
	if material:
		me.materials.append(material)
	return obj


def apply_modifiers(obj):
	"""Cette méthode permet d'appliquer la pile de modificateurs d'un objet sans contexte d'interface (mode -b)."""
	bpy.context.view_layer.update()
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
	old = obj.data
	obj.modifiers.clear()
	obj.data = me
	me.name = obj.name
	if old.users == 0:
		bpy.data.meshes.remove(old)


def triangles(obj):
	"""Cette méthode permet de compter les triangles d'un objet maillé (polygone à n côtés = n - 2 triangles)."""
	return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def fuse(obj, voxel, smooth=10, target=None):
	"""Cette méthode permet de fondre les volumes qui se chevauchent d'un objet en une seule peau (remaillage voxel),
	de l'adoucir puis de la réduire à `target` triangles lorsqu'on veut des transitions organiques sans couture."""
	rem = obj.modifiers.new("Fusion", "REMESH")
	rem.mode = "VOXEL"
	rem.voxel_size = voxel
	rem.use_smooth_shade = True
	if smooth:
		sm = obj.modifiers.new("Lissage", "SMOOTH")
		sm.factor = 0.7
		sm.iterations = smooth
	apply_modifiers(obj)
	reduce(obj, target)


def reduce(obj, target):
	"""Cette méthode permet de réduire un objet à `target` triangles au plus (décimation par fusion d'arêtes)."""
	tris = triangles(obj)
	if target and tris > target:
		dec = obj.modifiers.new("Reduction", "DECIMATE")
		dec.ratio = target / tris
		dec.use_collapse_triangulate = True
		apply_modifiers(obj)
	obj.data.shade_smooth()


def material(name, color, roughness=0.4, metallic=0.0, emission=None, alpha=1.0):
	"""Cette méthode permet de créer un matériau lisible en Workbench (couleur d'affichage) et en rendu (Principled)."""
	mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
	mat.diffuse_color = (*color, alpha)
	mat.roughness = roughness
	mat.metallic = metallic
	mat.use_nodes = True
	bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
	bsdf.inputs["Base Color"].default_value = (*color, 1)
	bsdf.inputs["Roughness"].default_value = roughness
	bsdf.inputs["Metallic"].default_value = metallic
	if emission:
		bsdf.inputs["Emission Color"].default_value = (*emission, 1)
		bsdf.inputs["Emission Strength"].default_value = 3.0
	if alpha < 1:
		bsdf.inputs["Alpha"].default_value = alpha
	return mat


def rounded_block(name, size, radius, collection=None, material_=None):
	"""Cette méthode permet de créer un bloc aux arêtes arrondies (comme tools/anim/thin_arms_mesh.py : biseau de 5
	segments) de dimensions `size` (Blender) centré sur l'origine, lorsqu'on pose les bras fins dans une planche."""
	bm = bmesh.new()
	bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((size[0], size[1], size[2], 1)))
	bmesh.ops.bevel(bm, geom=bm.verts[:] + bm.edges[:], offset=radius, segments=5, affect="EDGES", profile=0.5)
	return mesh_object(name, bm, material_, collection)
