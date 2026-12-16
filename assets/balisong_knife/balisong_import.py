"""Balisong « Butterfly Knife NOX Balisong » de Frobin_G (#725, étape 1) : import du GLB, pièces, pivots, pose.

  blender -b --factory-startup --python assets/balisong_knife/balisong_import.py -- <nox_balisong.glb>

Bibliothèque des autres scripts du dossier (place, set_pose, hook_textures...) ; lancé seul, donne les mesures, les
triangles par pièce et le contrôle de collision lame / manches sur toute la course.
Le modèle n'est pas retouché : rotation de repère, échelle uniforme et translation seulement.
- GLB regroupé par matériau, pas par pièce : `07___Default` = les deux manches (plaquettes G-10, platines, vis, clip,
  loquet), `03___Default` = l'acier de la lame (lame, goupille d'arrêt, goupille du talon). Les pièces se retrouvent en
  séparant les îlots soudés (arêtes + sommets confondus) et en les rangeant selon leur position (rules dans `classify`).
- Repère : celui du karambit (cgtrader_import.py) : 1 unité = 1 pouce, pointe vers +Y, dos vers +Z, épaisseur sur X.
  Les nœuds du GLB ne portent que des rotations (pose de présentation Sketchfab et Y haut de Collada) : on les ignore et
  on part du maillage tel qu'importé (longueur sur Z, lame vers +Z, épaisseur sur X, manches côte à côte sur Y).
- Échelle : NOX « Балисонг » 203-240405 (design A. Biryukov), longueur hors tout ouvert 227 mm (site NOX, Arsenator,
  knife-mag) ; le GLB mesure 2,0 unités.
- Origine : milieu des deux axes de pivot (Y, Z), milieu de l'épaisseur de la lame (X). Chaque manche a son origine sur
  son axe de pivot (axe X), le loquet sur sa goupille (axe X).
- Pivots : les vis Torx peintes en haut des plaquettes (find_pivots), pas les goupilles modélisées 9,7 mm plus bas, qui
  sont les butées des manches (« zen pins », en face des cercles sombres du talon). Contrôle : avec les vis, aucune face
  croisée sur la course et la pointe est couverte de 11,8 mm une fois fermé (la goupille d'arrêt de la lame se pose sur
  le manche) ; avec les goupilles, la pointe dépasse de 7,1 mm et les manches se croisent dès 30°.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
GLB = argv[0] if argv else ""
OVERALL_IN = 227 / 25.4  # longueur hors tout réelle, ouvert (pouces)
MAT_HANDLES, MAT_STEEL = "07___Default", "03___Default"
PIECES = ("Blade", "SafeHandle", "BiteHandle", "Latch")
TEX_SET = {"Blade": "Balisong_Blade", "SafeHandle": "Balisong_Handle", "BiteHandle": "Balisong_Handle", "Latch": "Balisong_Handle"}


def world_bbox(obs):
	"""Cette méthode permet de lire la boîte englobante monde (min, max) d'une liste d'objets maillés, depuis les sommets."""
	los, his = [], []
	for ob in obs:
		co = np.empty(len(ob.data.vertices) * 3)
		ob.data.vertices.foreach_get("co", co)
		m = np.array(ob.matrix_world)
		pts = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
		los.append(pts.min(axis=0))
		his.append(pts.max(axis=0))
	return Vector(np.min(los, axis=0)), Vector(np.max(his, axis=0))


def tri_count(ob):
	"""Cette méthode permet de compter les triangles d'un objet maillé."""
	ob.data.calc_loop_triangles()
	return len(ob.data.loop_triangles)


def components(me, weld=True):
	"""Cette méthode permet de découper un maillage en îlots (arêtes communes, et sommets confondus si weld) ; renvoie la
	liste des îlots, chacun = (indices de faces, coordonnées de ses sommets)."""
	n = len(me.vertices)
	parent = np.arange(n)

	def find(i):
		while parent[i] != i:
			parent[i] = parent[parent[i]]
			i = parent[i]
		return i

	def union(a, b):
		a, b = find(a), find(b)
		if a != b:
			parent[a] = b

	for e in me.edges:
		union(e.vertices[0], e.vertices[1])
	co = np.empty(n * 3)
	me.vertices.foreach_get("co", co)
	co = co.reshape(-1, 3)
	if weld:
		seen = {}
		for i, k in enumerate(map(tuple, np.round(co * 1e5).astype(np.int64))):
			if k in seen:
				union(i, seen[k])
			else:
				seen[k] = i
	roots = np.array([find(i) for i in range(n)])
	faces = {}
	for p in me.polygons:
		faces.setdefault(roots[p.vertices[0]], []).append(p.index)
	return [(f, co[roots == r]) for r, f in faces.items()]


def import_glb(path):
	"""Cette méthode permet d'importer le GLB et de ne garder que ses deux maillages, dans leur repère propre (rotations des
	nœuds ignorées) ; renvoie {matériau: objet}."""
	before = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=path)
	out = {}
	for ob in [o for o in bpy.data.objects if o.type == "MESH" and o not in before]:
		ob.parent = None
		ob.matrix_world = Matrix.Identity(4)
		out[ob.data.materials[0].name.split(".")[0]] = ob  # second import : « 07___Default.001 »
	for o in list(bpy.data.objects):
		if o.type == "EMPTY" and o not in before:
			bpy.data.objects.remove(o, do_unlink=True)
	return out


def classify(handles_ob):
	"""Cette méthode permet de ranger les îlots soudés du maillage des manches par pièce (repère du GLB) : les deux gros
	îlots sont les manches (côté -Y, côté +Y), celui de 100 à 200 faces au bout du manche est le loquet, la goupille du
	loquet (côté +Y) et tout le reste (clip, vis du clip) vont au manche de leur côté ; renvoie
	({côté: [faces]}, faces du loquet, centre (y, z) de la goupille du loquet)."""
	comps = components(handles_ob.data)
	sides = {-1: [], 1: []}
	latch, latch_pin = None, None
	big = [c for c in comps if len(c[0]) > 2000]
	assert len(big) == 2, f"{len(big)} manches trouvés au lieu de 2"
	for faces, co in comps:
		c = (co.min(0) + co.max(0)) / 2
		if 100 <= len(faces) <= 200 and c[2] < -0.9:
			assert latch is None, "deux loquets"
			latch = faces
			continue
		if len(faces) <= 20 and c[2] < -0.9 and c[1] > 0.03:
			latch_pin = (c[1], c[2])
		sides[1 if c[1] > 0 else -1] += faces
	assert latch is not None and latch_pin is not None, "loquet ou goupille introuvable"
	return sides, latch, latch_pin


# Vis de pivot : têtes Torx peintes en haut des plaquettes (pas de géométrie), centres relevés sur la carte de métal du
# matériau `07___Default` (disques clairs de 50 px, pixels 2048) : deux par manche, une par face.
PIVOT_SCREWS_PX = [(983.9, 68.9), (1504.7, 136.3), (1652.3, 292.5), (778.6, 1210.5)]


def uv_to_point(ob, u, v):
	"""Cette méthode permet de trouver le point du maillage (repère de l'objet) qui porte la coordonnée UV (u, v) lorsqu'on
	veut placer en 3D un détail peint dans la texture ; renvoie le point ou None."""
	me = ob.data
	me.calc_loop_triangles()
	uvl = me.uv_layers.active.data
	p = Vector((u, v, 0))
	for tri in me.loop_triangles:
		a, b, c = (Vector((*uvl[i].uv, 0)) for i in tri.loops)
		den = (b - a).cross(c - a).z
		if abs(den) < 1e-12:
			continue
		w1 = (p - a).cross(c - a).z / den
		w2 = (b - a).cross(p - a).z / den
		w0 = 1 - w1 - w2
		if min(w0, w1, w2) >= -1e-6:
			va, vb, vc = (me.vertices[i].co for i in tri.vertices)
			return va * w0 + vb * w1 + vc * w2
	return None


def find_pivots(handles_ob):
	"""Cette méthode permet de trouver les deux axes de pivot (repère du GLB) : position le long du couteau (z) = centre des
	vis Torx peintes en haut de chaque manche (moyenne des deux faces), hauteur (y) = celle des zen pins modélisés, sur
	l'axe du manche (le relevé dans la texture est à ±0,3 mm près ; fermé, le fil frôlait le fond du canal) ;
	renvoie {côté: (y, z)}."""
	pts = {-1: [], 1: []}
	for px, py in PIVOT_SCREWS_PX:
		p = uv_to_point(handles_ob, px / 2048, 1 - py / 2048)
		assert p is not None, f"vis de pivot introuvable en {px, py}"
		pts[1 if p.y > 0 else -1].append(p)
	assert all(len(v) == 2 for v in pts.values()), "deux vis par manche attendues"
	zen = find_zen_pins(handles_ob)
	return {s: (zen[s][0], sum(p.z for p in v) / 2) for s, v in pts.items()}


def find_zen_pins(handles_ob):
	"""Cette méthode permet de trouver les goupilles d'arrêt des manches (« zen pins », repère du GLB) : petits îlots non
	soudés, longs sur X, près de Z = -0,03, en face des cercles sombres du talon ; renvoie {côté: (y, z)}. Ce ne sont
	pas les pivots : en les prenant pour axes, la pointe dépasse des manches fermés et les manches se croisent."""
	boxes = {-1: [], 1: []}
	for faces, co in components(handles_ob.data, weld=False):
		lo, hi = co.min(0), co.max(0)
		s, c = hi - lo, (lo + hi) / 2
		if max(s) < 0.045 and s[0] > 0.03 and -0.07 < c[2] < 0.01 and abs(c[1]) > 0.03:
			boxes[1 if c[1] > 0 else -1].append((lo, hi))
	piv = {}
	for side, bs in boxes.items():
		assert bs, f"pivot introuvable côté {side}"
		lo = np.min([b[0] for b in bs], axis=0)
		hi = np.max([b[1] for b in bs], axis=0)
		piv[side] = ((lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
	return piv


def edge_side(steel_ob):
	"""Cette méthode permet de dire de quel côté (±Y du GLB) est le tranchant : au milieu de la lame, le bord le plus mince
	en X est le fil ; renvoie +1 ou -1."""
	co = np.array([v.co[:] for v in steel_ob.data.vertices])
	mid = co[(co[:, 2] > 0.4) & (co[:, 2] < 0.7)]
	ylo, yhi = mid[:, 1].min(), mid[:, 1].max()
	thick_lo = np.ptp(mid[mid[:, 1] < ylo + 0.01][:, 0])
	thick_hi = np.ptp(mid[mid[:, 1] > yhi - 0.01][:, 0])
	return 1 if thick_hi < thick_lo else -1


def piece_from(src, name, faces):
	"""Cette méthode permet de créer l'objet d'une pièce en copiant src et en ne gardant que les faces données."""
	ob = src.copy()
	ob.data = src.data.copy()
	ob.name = ob.data.name = name
	ob.rotation_mode = "XYZ"  # l'importeur glTF laisse QUATERNION : rotation_euler serait ignorée
	bpy.context.scene.collection.objects.link(ob)
	keep = set(faces)
	bm = bmesh.new()
	bm.from_mesh(ob.data)
	bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
	bm.to_mesh(ob.data)
	bm.free()
	return ob


def place(path=GLB, pivots="vis"):
	"""Cette méthode permet d'importer le balisong, de le découper en pièces et de le poser dans le repère du jeu (pouces,
	origine entre les pivots, chaque manche et le loquet tournant autour de leur axe X) ; renvoie (pièces, infos).
	pivots = "goupilles" pose les axes sur les zen pins (variante rejetée, pour la planche de comparaison)."""
	meshes = import_glb(path)
	h, s = meshes[MAT_HANDLES], meshes[MAT_STEEL]
	sides, latch_faces, latch_pin = classify(h)
	zen_glb = find_zen_pins(h)
	piv = find_pivots(h) if pivots == "vis" else zen_glb
	edge = edge_side(s)  # +1 : fil du côté +Y du GLB
	pieces = {
		"Blade": piece_from(s, "Blade", range(len(s.data.polygons))),
		"BiteHandle": piece_from(h, "BiteHandle", sides[edge]),  # manche qui se referme sur le fil
		"SafeHandle": piece_from(h, "SafeHandle", sides[-edge]),
		"Latch": piece_from(h, "Latch", latch_faces),
	}
	latch_side = 1 if latch_pin[0] > 0 else -1
	for o in (h, s):
		bpy.data.objects.remove(o, do_unlink=True)
	# Repère du jeu : y_jeu = z_glb (pointe), z_jeu = dos = -edge * y_glb, x_jeu = y_jeu x z_jeu.
	rot = Matrix(((edge * 1, 0, 0), (0, 0, 1), (0, -edge, 0))).to_4x4()
	assert abs(rot.determinant() - 1) < 1e-6
	lo, hi = world_bbox(list(pieces.values()))
	k = OVERALL_IN / (hi.z - lo.z)
	to_game = lambda y, z: Vector((0, z, -edge * y))  # point (y, z) du GLB -> (x, y, z) du jeu, avant échelle
	blo, bhi = world_bbox([pieces["Blade"]])
	mid_x = (rot @ ((blo + bhi) / 2)).x
	pv = {name: to_game(*piv[side]) for name, side in (("BiteHandle", edge), ("SafeHandle", -edge))}
	origin = (pv["BiteHandle"] + pv["SafeHandle"]) / 2
	origin.x = mid_x
	m = Matrix.Scale(k, 4) @ Matrix.Translation(-origin) @ rot
	axes = {}
	for name, ob in pieces.items():
		ob.data.transform(m)
		ob.data.update()
	for name in ("BiteHandle", "SafeHandle"):
		axes[name] = Vector((0, *(k * (pv[name] - origin))[1:]))
	axes["Latch"] = Vector((0, *(k * (to_game(*latch_pin) - origin))[1:]))
	for name, p in axes.items():  # origine de l'objet sur son axe de rotation (X)
		ob = pieces[name]
		ob.data.transform(Matrix.Translation(-p))
		ob.location = p
	holder = "BiteHandle" if latch_side == edge else "SafeHandle"
	bpy.context.view_layer.update()
	latch = pieces["Latch"]
	latch.parent = pieces[holder]
	latch.matrix_parent_inverse = pieces[holder].matrix_world.inverted()
	zen = [Vector((0, *(k * (to_game(*zp) - origin))[1:])) for zp in zen_glb.values()]
	info = {"scale": k, "axes": axes, "latch_holder": holder, "edge_glb": edge, "zen_pins": zen}
	return pieces, info


# Sens de fermeture (rotation autour de +X, degrés) : le manche du fil (BiteHandle, côté -Z) passe par -Z, celui du dos
# (SafeHandle, côté +Z) par +Z ; chacun s'écarte de la lame avant de se rabattre de 180° sur elle.
CLOSE_SIGN = {"BiteHandle": 1, "SafeHandle": -1}


def set_pose(pieces, t_bite, t_safe=None, latch=None):
	"""Cette méthode permet de poser les manches à une fraction de leur course (0 = ouvert, position de jeu ; 1 = fermé,
	rabattus de 180° sur la lame) et le loquet (0 = tel que dans le GLB, en travers du bout des manches ouverts ; 1 =
	retourné de 180° sur son axe, en travers du bout des manches fermés) ; par défaut le loquet suit la fermeture."""
	t_safe = t_bite if t_safe is None else t_safe
	latch = (1.0 if min(t_bite, t_safe) >= 1 else 0.0) if latch is None else latch
	for name, t in (("BiteHandle", t_bite), ("SafeHandle", t_safe)):
		pieces[name].rotation_euler = (math.radians(180 * t) * CLOSE_SIGN[name], 0, 0)
	pieces["Latch"].rotation_euler = (math.radians(180 * latch) * CLOSE_SIGN["BiteHandle"], 0, 0)
	bpy.context.view_layer.update()


def bvh(ob):
	"""Cette méthode permet de construire l'arbre BVH monde d'un objet maillé (pour les tests de collision)."""
	mw = ob.matrix_world
	return BVHTree.FromPolygons([mw @ v.co for v in ob.data.vertices], [list(p.vertices) for p in ob.data.polygons])


def overlaps(a, b, axes, near=0.3):
	"""Cette méthode permet de compter les paires de faces qui se croisent entre deux pièces, en séparant celles qui sont à
	moins de near pouces d'un axe de pivot (goupilles qui traversent la lame, attendues) ; renvoie (près, loin, zone loin)."""
	pairs = bvh(a).overlap(bvh(b))
	near_n, far = 0, []
	for i, _ in pairs:
		c = a.matrix_world @ a.data.polygons[i].center
		if min((Vector((0, c.y, c.z)) - p).length for p in axes) < near:
			near_n += 1
		else:
			far.append(c)
	zone = None
	if far:
		ys = [c.y for c in far]
		zone = (min(ys), max(ys))
	return near_n, len(far), zone


def sweep(pieces, info, steps=12):
	"""Cette méthode permet de contrôler toute la course (ouvert -> fermé) : faces croisées lame / manches / loquet et
	manche / manche, avec la zone touchée ; affiche une ligne par position. Les maillages sont des coques ouvertes double
	face : un contact rasant (lame posée dans le canal, manches fermés l'un contre l'autre) compte aussi, d'où les coupes
	de section_segments pour juger la position fermée."""
	piv = [info["axes"]["BiteHandle"], info["axes"]["SafeHandle"]]
	for i in range(steps + 1):
		t = i / steps
		set_pose(pieces, t)
		parts = []
		for a, b in (("Blade", "BiteHandle"), ("Blade", "SafeHandle"), ("Blade", "Latch"), ("SafeHandle", "Latch"), ("BiteHandle", "SafeHandle")):
			n, f, z = overlaps(pieces[a], pieces[b], piv)
			parts.append(f"{a}/{b} {n + f}" + (f" (y {z[0] * 25.4:.0f}..{z[1] * 25.4:.0f} mm)" if z else ""))
		print(f"[course] {180 * t:5.1f}° : " + " ; ".join(parts))
	set_pose(pieces, 0)


def section_segments(ob, y0):
	"""Cette méthode permet de couper un objet par le plan y = y0 (repère monde) et de renvoyer les segments de la coupe en
	(x, z), en mm, pour dessiner les sections de la position fermée."""
	mw = ob.matrix_world
	ob.data.calc_loop_triangles()
	V = np.array([(mw @ v.co)[:] for v in ob.data.vertices])
	segs = []
	for t in ob.data.loop_triangles:
		P = V[list(t.vertices)]
		d = P[:, 1] - y0
		pts = []
		for i in range(3):
			j = (i + 1) % 3
			if (d[i] < 0) != (d[j] < 0):
				pts.append(P[i] + (P[j] - P[i]) * (d[i] / (d[i] - d[j])))
		if len(pts) == 2:
			segs.append([[float(pts[0][0] * 25.4), float(pts[0][2] * 25.4)], [float(pts[1][0] * 25.4), float(pts[1][2] * 25.4)]])
	return segs


def hook_textures(pieces, tex_dir):
	"""Cette méthode permet de donner à chaque pièce son matériau branché sur ses cartes 1024 (Color, Metal, Rough,
	Normal ; jeu Blade pour la lame, Handle pour manches et loquet) ; la couleur est le nœud actif (vue Workbench)."""
	mats = {}
	for name, ob in pieces.items():
		prefix = TEX_SET.get(name, "Balisong_Handle")
		if prefix not in mats:
			mats[prefix] = make_material(tex_dir, prefix)
		ob.data.materials.clear()
		ob.data.materials.append(mats[prefix])


def make_material(tex_dir, prefix):
	"""Cette méthode permet de créer un matériau Principled branché sur les quatre cartes <prefix>_<carte>.png."""
	mat = bpy.data.materials.new(prefix + "_Mat")
	mat.use_nodes = True
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

	def tex(kind, srgb):
		node = nt.nodes.new("ShaderNodeTexImage")
		node.image = bpy.data.images.load(os.path.join(tex_dir, f"{prefix}_{kind}.png"))
		node.image.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
		return node

	nm = nt.nodes.new("ShaderNodeNormalMap")
	nt.links.new(tex("Normal", False).outputs["Color"], nm.inputs["Color"])
	nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
	nt.links.new(tex("Metal", False).outputs["Color"], bsdf.inputs["Metallic"])
	nt.links.new(tex("Rough", False).outputs["Color"], bsdf.inputs["Roughness"])
	color = tex("Color", True)
	nt.links.new(color.outputs["Color"], bsdf.inputs["Base Color"])
	nt.nodes.active = color
	return mat


def main():
	"""Cette méthode permet de poser le balisong et d'afficher ses mesures, ses pièces, ses axes et le contrôle de course."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	pieces, info = place()
	mm = 25.4
	lo, hi = world_bbox(list(pieces.values()))
	d = hi - lo
	print(f"[balisong] échelle {info['scale']:.4f} po par unité du GLB ; hors tout {d.y * mm:.1f} mm, hauteur {d.z * mm:.1f} mm, épaisseur {d.x * mm:.1f} mm ; fil côté {info['edge_glb']:+d}Y du GLB")
	for name, ob in pieces.items():
		a, b = world_bbox([ob])
		s = b - a
		print(f"[balisong] {name:10s} {tri_count(ob):5d} tri  {s.y * mm:6.1f} x {s.z * mm:5.1f} x {s.x * mm:5.1f} mm (long. x haut. x ép.)  Y {a.y:.3f}..{b.y:.3f} po")
	print(f"[balisong] total {sum(tri_count(o) for o in pieces.values())} tri")
	blo, bhi = world_bbox([pieces["Blade"]])
	hlo, hhi = world_bbox([pieces["BiteHandle"], pieces["SafeHandle"]])
	print(f"[balisong] lame hors des manches (ouvert) {(bhi.y - hhi.y) * mm:.1f} mm, manches {(hhi.y - hlo.y) * mm:.1f} mm")
	mid = [v.co for v in pieces["Blade"].data.vertices if 2.0 < v.co.y < 3.0]
	print(f"[balisong] lame au milieu : hauteur {(max(v.z for v in mid) - min(v.z for v in mid)) * mm:.1f} mm, épaisseur {(max(v.x for v in mid) - min(v.x for v in mid)) * mm:.1f} mm")
	for name, p in info["axes"].items():
		print(f"[axe] {name:10s} axe X par (y {p.y:+.4f}, z {p.z:+.4f}) po = (y {p.y * mm:+.2f}, z {p.z * mm:+.2f}) mm")
	for p in info["zen_pins"]:
		print(f"[axe] zen pin (butée, pas un pivot) (y {p.y * mm:+.2f}, z {p.z * mm:+.2f}) mm")
	print(f"[axe] le loquet tourne avec {info['latch_holder']} ; fermeture : BiteHandle +180° autour de +X (par -Z), SafeHandle -180° (par +Z)")
	set_pose(pieces, 1.0)
	_, bhi = world_bbox([pieces["Blade"]])
	_, hhi = world_bbox([pieces["BiteHandle"], pieces["SafeHandle"]])
	print(f"[fermé] pointe y {bhi.y * mm:.1f} mm, bout des manches y {hhi.y * mm:.1f} mm : pointe {'couverte' if hhi.y >= bhi.y else 'dépasse'} de {abs(hhi.y - bhi.y) * mm:.1f} mm")
	set_pose(pieces, 0.0)
	sweep(pieces, info)


if __name__ == "__main__":
	main()
