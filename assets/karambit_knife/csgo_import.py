"""Pose, découpe et déplie le karambit CS:GO de Davidgnl7 (#695, CC BY 4.0, cf. SOURCE.md) pour le jeu.

  blender -b --factory-startup --python assets/karambit_knife/csgo_import.py -- <karambit_csgo.glb> <sortie.glb>

Repère de sortie (Blender) : x épaisseur, +y pointe, +z dos, en studs du viewmodel, origine = celle de la pièce `Handle`
de l'ancien modèle. L'export glTF donne (x, z, -y), le repère local Roblox de `Handle`. Le calage (échelle, angle,
décalage) superpose les deux profils, pour partir de la même prise en main.
Pièces : `Blade`, `Frame` (anneau et ergot), matière BLADE ; `Handle` (corps et crans du dos), `HandleStuds` (panneaux
strié et quadrillé), matière GRIP. À côté du .glb, `<sortie>_zones.json` donne la zone de chaque triangle
(biseaux, crans, stries) pour csgo_textures.py. Le maillage n'est ni réduit ni retouché ; ses UV d'origine
sont remplacées : la lame et l'anneau ont leurs deux faces séparées (skins), le manche superpose ses deux flancs (grain fin).
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

SRC, OUT = sys.argv[sys.argv.index("--") + 1 :][:2]
SCALE, ANGLE, SHIFT = 0.24782, math.radians(22.571), (-0.01105, 0.04478)
MID_X = (0.649985 - 0.076351) / 2  # plan médian du couteau dans le fichier source
MATERIAL = {"Blade": "BLADE", "Frame": "BLADE", "Handle": "GRIP", "HandleStuds": "GRIP"}
KINDS = ["corps", "dent", "strie_fond", "strie", "quadrille"]
# arêtes du maillage entre plat et creux, puis entre creux et tranchant, de la pointe au talon (y, z)
CREUX = [(1.7316, -0.8996), (1.7209, -0.8344), (1.7102, -0.7633), (1.6948, -0.6389), (1.6474, -0.5204), (1.523, -0.3307), (1.4139, -0.2359), (1.3215, -0.1696), (1.2563, -0.1328), (1.1342, -0.0783), (0.9742, -0.0356), (0.8889, -0.0261), (0.8119, -0.0226)]
TRANCHANT = [(1.7316, -0.902), (1.715, -0.8463), (1.6711, -0.7491), (1.6201, -0.6661), (1.5467, -0.5737), (1.4637, -0.4884), (1.3511, -0.4019), (1.2113, -0.3248), (1.0726, -0.2715), (0.96, -0.2419), (0.8415, -0.2276), (0.7289, -0.2229), (0.6791, -0.2229)]
ARC = (0.5823, -0.9333)  # centre du cercle qui suit le dos de la lame (y, z)
MARGIN = 0.002  # 2 px en 1024²


def components(me):
	"""Cette méthode permet de regrouper les faces par morceau connexe lorsque les sommets sont dédoublés aux arêtes."""
	co = np.array([v.co for v in me.vertices])
	_, inv = np.unique(np.round(co, 5), axis=0, return_inverse=True)
	inv = inv.ravel()
	parent = list(range(inv.max() + 1))

	def find(a):
		while parent[a] != a:
			parent[a] = parent[parent[a]]
			a = parent[a]
		return a

	for p in me.polygons:
		first = find(inv[p.vertices[0]])
		for v in p.vertices[1:]:
			parent[find(inv[v])] = first
	groups = {}
	for p in me.polygons:
		groups.setdefault(find(inv[p.vertices[0]]), []).append(p.index)
	return list(groups.values())


def piece_of(count, lo, hi):
	"""Cette méthode permet de nommer la pièce d'un morceau d'après son nombre de triangles et sa place (repère source)."""
	if count == 868:
		return "Blade"
	if count == 1328 or lo[1] > 4.0:
		return "Frame"
	# plaques et rainures posées sur les flancs : à moins de 0,1 d'épaisseur
	return "HandleStuds" if hi[0] - lo[0] < 0.1 else "Handle"


def fold(o):
	"""Cette méthode permet d'associer chaque face du flanc -x à sa jumelle du flanc +x lorsque le manche est symétrique.

	Renvoie {face : [(boucle, boucle jumelle), ...]} ; une face sans jumelle garde son propre dépliage."""
	me = o.data
	xs = [v.co.x for v in me.vertices]
	mid = min(xs) + max(xs)  # deux fois le plan médian : la pièce n'est pas centrée au millième près
	tree = KDTree(len(me.polygons))
	for p in me.polygons:
		tree.insert(p.center, p.index)
	tree.balance()
	pairs = {}
	for p in me.polygons:
		if p.center.x >= mid / 2 - 1e-3:
			continue
		for _, i, dist in tree.find_n((mid - p.center.x, p.center.y, p.center.z), 4):
			if dist > 2e-3:
				break
			other = me.polygons[i]
			match = []
			for l in p.loop_indices:
				a = me.vertices[me.loops[l].vertex_index].co
				near = min(other.loop_indices, key=lambda k: (me.vertices[me.loops[k].vertex_index].co - Vector((mid - a.x, a.y, a.z))).length)
				if (me.vertices[me.loops[near].vertex_index].co - Vector((mid - a.x, a.y, a.z))).length < 2e-3:
					match.append((l, near))
			if len({b for _, b in match}) == 3 and other.center.x > mid / 2 + 1e-3:
				pairs[p.index] = match
				break
	return pairs


def blade_zones(me):
	"""Cette méthode permet de classer les faces de la lame par biseau et d'y rendre les arêtes franches (les normales du
	fichier bavent d'un biseau à l'autre). Le classement lit l'orientation des faces par rapport au rayon de l'arc du dos."""
	polar = [sorted((math.atan2(z - ARC[1], y - ARC[0]), math.hypot(y - ARC[0], z - ARC[1])) for y, z in line) for line in (CREUX, TRANCHANT)]
	lines = [lambda a, q=q: float(np.interp(a, [t for t, _ in q], [r for _, r in q])) for q in polar]
	zones = []
	for p in me.polygons:
		c, n = p.center, p.normal
		r = Vector((0, c.y - ARC[0], c.z - ARC[1])).normalized()
		out = n.dot(r)
		ang, rad = math.atan2(c.z - ARC[1], c.y - ARC[0]), math.hypot(c.y - ARC[0], c.z - ARC[1])
		if c.y > 1.66 and rad < lines[0](ang):  # facettes de la pointe, côté creux
			zones.append("tranchant" if rad < lines[1](ang) + 0.01 or out > 0 else "creux")
		elif out < -0.25 and rad < lines[1](ang) + 0.004 and c.y > 0.69:
			zones.append("tranchant")
		elif c.y < 0.83 and c.z < -0.02 and (abs(n.x) < 0.97):
			zones.append("gorge")
		elif out < 0.3 and (rad > lines[0](ang) or c.y < 0.811 + (c.z + 0.0225) * 0.458):  # au-delà de la gorge : talon
			zones.append("plat")
		elif out > 0:
			zones.append("plat" if c.y < 0.885 else "biseau" if out < 0.7 or c.y < 0.93 else "fil")  # dessus du talon : foncé
		else:
			zones.append("creux")
	me.normals_split_custom_set_from_vertices([(0, 0, 0)] * len(me.vertices))
	if "custom_normal" in me.attributes:
		me.attributes.remove(me.attributes["custom_normal"])
	sides = {}
	for p in me.polygons:
		p.use_smooth = True
		for k in p.edge_keys:
			sides.setdefault(k, []).append(p.index)
	for e in me.edges:
		f = sides.get(tuple(sorted(e.vertices)), [])
		cut = len(f) == 2 and me.polygons[f[0]].normal.angle(me.polygons[f[1]].normal) > math.radians(45)
		e.use_edge_sharp = len(f) != 2 or zones[f[0]] != zones[f[1]] or cut
	return zones


def unwrap(group, mirrored):
	"""Cette méthode permet de déplier et ranger un groupe de pièces sur une carte ; `mirrored` superpose les deux flancs."""
	folds = {}
	for o in group:
		bpy.context.view_layer.objects.active = o
		bpy.ops.object.select_all(action="DESELECT")
		o.select_set(True)
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_all(action="SELECT")
		bpy.ops.mesh.remove_doubles(threshold=1e-6)
		bpy.ops.object.mode_set(mode="OBJECT")
		folds[o] = fold(o) if mirrored else {}
		for p in o.data.polygons:
			p.select = p.index not in folds[o]
		print(f"[pli] {o.name} {len(folds[o])} faces superposées sur {len(o.data.polygons)}")
	for o in group:
		o.select_set(True)
	bpy.context.tool_settings.mesh_select_mode = (False, False, True)
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.0, correct_aspect=True)
	bpy.ops.uv.select_all(action="SELECT")
	bpy.ops.uv.average_islands_scale()
	bpy.ops.uv.pack_islands(rotate=True, margin=MARGIN, margin_method="FRACTION", shape_method="CONCAVE")
	bpy.ops.object.mode_set(mode="OBJECT")
	for o in group:
		uv = o.data.uv_layers.active.data
		for match in folds[o].values():
			for a, b in match:
				uv[a].uv = uv[b].uv


def main():
	"""Cette méthode permet de construire les quatre pièces dépliées et d'écrire le .glb du couteau."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.gltf(filepath=SRC)
	ob = next(o for o in bpy.data.objects if o.type == "MESH")
	world = ob.matrix_world.copy()
	ob.parent = None
	ob.matrix_world = Matrix()
	ob.data.transform(world)
	me = ob.data
	co = np.array([v.co for v in me.vertices])
	slots = ["Blade", "Frame", "Handle", "HandleStuds"]
	me.materials.clear()
	for name in slots:
		me.materials.append(bpy.data.materials.new("part_" + name))
	tag = me.attributes.new("zone", "INT", "FACE")
	for faces in components(me):
		pts = co[[v for f in faces for v in me.polygons[f].vertices]]
		index = slots.index(piece_of(len(faces), pts.min(0), pts.max(0)))
		kind = {26: "dent", 188: "strie_fond", 308: "quadrille", 10: "strie", 16: "strie"}.get(len(faces), "corps")
		for f in faces:
			me.polygons[f].material_index = index
			tag.data[f].value = KINDS.index(kind)
	c, s = math.cos(ANGLE), math.sin(ANGLE)
	# (x, y, z) source, pointe vers -y -> pointe vers +y, tourné et mis à l'échelle dans le plan du profil
	pose = Matrix(((-SCALE, 0, 0, SCALE * MID_X), (0, -SCALE * c, -SCALE * s, SHIFT[0]), (0, -SCALE * s, SCALE * c, SHIFT[1]), (0, 0, 0, 1)))
	me.transform(pose)
	bpy.context.view_layer.objects.active = ob
	ob.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.mesh.select_all(action="SELECT")
	bpy.ops.mesh.separate(type="MATERIAL")
	bpy.ops.object.mode_set(mode="OBJECT")
	pieces = {}
	for o in [o for o in bpy.data.objects if o.type == "MESH"]:
		name = o.data.materials[o.data.polygons[0].material_index].name[5:]
		o.name = o.data.name = name
		pieces[name] = o
	for o in list(bpy.data.objects):
		if o.type != "MESH":
			bpy.data.objects.remove(o)
	mats = {n: bpy.data.materials.new(n) for n in ("BLADE", "GRIP")}
	for name, o in pieces.items():
		mats[MATERIAL[name]].use_nodes = True
		o.data.materials.clear()
		o.data.materials.append(mats[MATERIAL[name]])
		for p in o.data.polygons:
			p.material_index = 0
	for mat in mats:
		unwrap([o for n, o in pieces.items() if MATERIAL[n] == mat], mirrored=mat == "GRIP")
	zones = {}
	for name, o in pieces.items():
		me = o.data
		kinds = blade_zones(me) if name == "Blade" else [name.lower() if name == "Frame" else KINDS[t.value] for t in me.attributes["zone"].data]
		uv = me.uv_layers.active.data
		zones[name] = [[k, [[round(c, 5) for c in uv[l].uv] for l in p.loop_indices]] for k, p in zip(kinds, me.polygons)]
		me.attributes.remove(me.attributes["zone"])
	with open(os.path.splitext(OUT)[0] + "_zones.json", "w", encoding="utf-8") as fh:
		json.dump(zones, fh)
	for name, o in pieces.items():
		p = np.array([v.co for v in o.data.vertices])
		uv = np.array([d.uv for d in o.data.uv_layers.active.data])
		o.data.calc_loop_triangles()
		area = sum(t.area for t in o.data.loop_triangles)
		flat = sum(abs(np.cross(uv[t.loops[1]] - uv[t.loops[0]], uv[t.loops[2]] - uv[t.loops[0]])) / 2 for t in o.data.loop_triangles)
		print(f"[pièce] {name:12s} {len(o.data.loop_triangles)} tri  {p.min(0).round(3)} {p.max(0).round(3)}  {1024 * math.sqrt(flat / area):.0f} texels/stud  uv {uv.min():.3f}..{uv.max():.3f}")
	bpy.ops.object.select_all(action="SELECT")
	bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True, export_normals=True, export_tangents=False)
	print("OK", OUT)


main()
