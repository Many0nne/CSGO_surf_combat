"""Karambit CGTrader (#695, étape C2a) : découpe en pièces, Decimate par pièce (D2), planche avant / après en gros plan.

  blender -b --factory-startup --python assets/karambit_knife/cgtrader_lod.py -- <dossier_source> <dossier_sortie> [samples]

Variante B de cgtrader_import.py (même repère que le R12). Le FBX est fait de morceaux disjoints : corps du manche, anneau,
lame, deux panneaux striés et 502 plots du quadrillage. Chaque gros morceau est réduit selon REDUCE, les plots
sont gardés tels quels (décision de relecture C1 : pas de passage en carte de normales). Les normales du modèle d'origine
sont recopiées sur la version réduite (DataTransfer) : l'ombrage reste celui contre lequel sa carte de normales a été
cuite, la réduction ne fait pas apparaître de facettes.
Pièces de sortie (une MeshPart chacune, toutes sous 20 000 triangles) : Blade (lame), Frame (anneau), Handle (corps et
panneaux, porte la prise) et HandleStuds (plots du quadrillage).
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
NS = {"__name__": "cgtrader_import", "__file__": os.path.join(HERE, "cgtrader_import.py")}
with open(NS["__file__"], encoding="utf-8") as fh:
	exec(compile(fh.read(), NS["__file__"], "exec"), NS)
OUT, SAMPLES = NS["OUT"], NS["SAMPLES"]

# Réduction par morceau (relecture C1, D2) ; les morceaux sont reconnus par leur rang en nombre de triangles.
# ("collapse", n) : Decimate Collapse à environ n triangles. ("planar", deg) : seules les faces coplanaires à deg près sont
# fusionnées (dissolve_limit, coutures d'UV gardées), aucun sommet ne bouge, puis triangulation.
# C2a, essai 1 (Collapse : lame 1 500, anneau 2 500, panneaux 2 000) : bosse au milieu du plat de la lame, fil ondulé vers
# la pointe, stries étirées. Essai 2 (lame 3 000, panneaux 4 500) : bosse et stries toujours là, c'est le Collapse qui
# déplace ces surfaces. Essai 3 : planaire pour la lame et les panneaux, Collapse gardé pour le corps et l'anneau.
REDUCE = {"body": ("collapse", 8000), "ring": ("collapse", 3500), "blade": ("planar", 2.0), "panel": ("planar", 1.0)}
RANKS = ["body", "ring", "blade", "panel", "panel"]  # 23 292, 15 168, 10 800, 6 185, 6 185 triangles
PIECES = {"Blade": ("blade",), "Frame": ("ring",), "Handle": ("body", "panel"), "HandleStuds": ("stud",)}
STUD_MAX_VERTS = 100  # un plot du quadrillage a 21 sommets


def tri_count(ob):
	"""Cette méthode permet de compter les triangles d'un objet maillé."""
	ob.data.calc_loop_triangles()
	return len(ob.data.loop_triangles)


def bake_modifiers(ob):
	"""Cette méthode permet d'appliquer les modificateurs d'un objet (mesh évalué recopié) lorsque le contexte d'opérateur manque."""
	bpy.context.view_layer.update()
	dg = bpy.context.evaluated_depsgraph_get()
	mesh = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
	ob.modifiers.clear()
	ob.data = mesh


def split_loose(cg):
	"""Cette méthode permet de séparer le modèle en morceaux disjoints et de les étiqueter (body, ring, blade, panel, stud)."""
	for o in bpy.context.view_layer.objects:
		o.select_set(False)
	bpy.context.view_layer.objects.active = cg
	cg.select_set(True)
	with bpy.context.temp_override(active_object=cg, object=cg, selected_objects=[cg], selected_editable_objects=[cg]):
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_all(action="SELECT")
		bpy.ops.mesh.separate(type="LOOSE")
		bpy.ops.object.mode_set(mode="OBJECT")
	parts = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("Karambit_CG")]
	big = sorted([p for p in parts if len(p.data.vertices) >= STUD_MAX_VERTS], key=tri_count, reverse=True)
	if len(big) != len(RANKS):
		sys.exit(f"cgtrader_lod : {len(big)} gros morceaux, {len(RANKS)} attendus")
	labels = {p.name: kind for p, kind in zip(big, RANKS)}
	for p in parts:
		labels.setdefault(p.name, "stud")
	for p in big:
		d = p.dimensions
		print(f"[morceau] {labels[p.name]:5s} {tri_count(p):6d} tri  {d.x * 2.54:.2f} x {d.y * 2.54:.2f} x {d.z * 2.54:.2f} cm")
	return parts, labels


def decimate(part, method):
	"""Cette méthode permet de réduire une copie du morceau selon method (voir REDUCE) puis d'y recopier les normales de
	l'original ; renvoie la copie réduite."""
	dec = part.copy()
	dec.data = part.data.copy()
	dec.name = part.name + "_dec"
	bpy.context.scene.collection.objects.link(dec)
	kind, value = method
	if kind == "collapse":
		mod = dec.modifiers.new("Dec", "DECIMATE")
		mod.ratio = min(1.0, value / tri_count(part))
		bake_modifiers(dec)
	else:
		bm = bmesh.new()
		bm.from_mesh(dec.data)
		bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(value), verts=bm.verts[:], edges=bm.edges[:], delimit={"UV"})
		bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
		bm.to_mesh(dec.data)
		bm.free()
	dt = dec.modifiers.new("Normales", "DATA_TRANSFER")
	dt.object = part
	dt.use_loop_data = True
	dt.data_types_loops = {"CUSTOM_NORMAL"}
	# Planaire (sommets intacts) : coin le plus proche dont la face a la même orientation, sans mélanger les deux flancs
	# d'une rainure (essai 3 : POLYINTERP_NEAREST laissait des reflets en traînée sur les stries). Collapse (sommets
	# déplacés) : interpolation sur la face la plus proche (essai 4 : NEAREST_POLYNOR y faisait des plis sur l'anneau).
	dt.loop_mapping = "NEAREST_POLYNOR" if kind == "planar" else "POLYINTERP_NEAREST"
	bake_modifiers(dec)
	return dec


def join(name, obs):
	"""Cette méthode permet de fusionner des objets en un seul nommé name (copies, les originaux restent)."""
	copies = []
	for o in obs:
		c = o.copy()
		c.data = o.data.copy()
		bpy.context.scene.collection.objects.link(c)
		copies.append(c)
	target = copies[0]
	if len(copies) > 1:
		with bpy.context.temp_override(active_object=target, object=target, selected_objects=copies, selected_editable_objects=copies):
			bpy.ops.object.join()
	target.name = name
	target.data.name = name
	return target


def build_pieces(cg):
	"""Cette méthode permet de produire les pièces d'origine (« <Pièce>_avant ») et réduites (« <Pièce> ») à partir du
	modèle en variante B ; renvoie (avant, après) en dictionnaires nom -> objet."""
	print(f"[CG] normales personnalisées dans le FBX : {cg.data.has_custom_normals}")
	parts, labels = split_loose(cg)
	reduced = {}
	for p in parts:
		kind = labels[p.name]
		reduced[p.name] = decimate(p, REDUCE[kind]) if kind in REDUCE else p
	before, after = {}, {}
	for piece, kinds in PIECES.items():
		src = [p for p in parts if labels[p.name] in kinds]
		before[piece] = join(piece + "_avant", src)
		after[piece] = join(piece, [reduced[p.name] for p in src])
	for o in set(parts) | set(reduced.values()):
		bpy.data.objects.remove(o, do_unlink=True)
	total_b = total_a = 0
	for piece in PIECES:
		nb, na = tri_count(before[piece]), tri_count(after[piece])
		total_b, total_a = total_b + nb, total_a + na
		print(f"[pièce] {piece:12s} avant {nb:6d}  après {na:6d}")
	print(f"[pièce] total        avant {total_b:6d}  après {total_a:6d}")
	return before, after


# Gros plans (nom, centre visé en pouces, direction de la caméra, largeur cadrée en pouces), repère du R12.
CLOSEUPS = [
	("lame_pointe", (0, 3.05, -0.95), (-1, 0.35, -0.35), 1.5),
	("lame_fil", (0, 2.0, -0.05), (-1, -0.25, -0.55), 2.2),
	("anneau", (0, -2.65, 0.15), (-1, -0.45, 0.3), 1.9),
	("panneau_strie", (0, 0.55, 0.85), (-1, 0.35, 0.3), 1.3),
	("creux", (0, -1.0, 0.55), (-1, 0.0, -0.55), 2.6),
	("plots", (0, -1.2, 1.05), (-1, 0.2, 0.45), 1.2),
]


def shoot_close(cam, path, center, direction, width):
	"""Cette méthode permet de rendre un gros plan en perspective (caméra à 15 pouces, focale réglée sur la largeur cadrée)."""
	d = Vector(direction).normalized()
	cam.location = Vector(center) + d * 15
	cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
	cam.data.type = "PERSP"
	cam.data.lens = 15 * 36 / width
	cam.data.clip_start, cam.data.clip_end = 0.1, 100
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	print("RENDU", path)


def raking_light():
	"""Cette méthode permet d'ajouter la lumière rasante venue du dessus des planches R11/R12 (render_materials.py, rasant=1)."""
	graze = bpy.data.objects.new("Rasant", bpy.data.lights.new("Rasant", "AREA"))
	graze.data.energy, graze.data.size = 900, 2.5
	graze.location = (-2.2, 2.0, 9.0)
	graze.rotation_euler = (Vector((0, -1.0, 0.8)) - graze.location).to_track_quat("-Z", "Y").to_euler()
	bpy.context.scene.collection.objects.link(graze)


def board(cam, before, after):
	"""Cette méthode permet de rendre chaque gros plan avant / après, en gris uni puis avec les cartes, même lumière rasante."""
	sc = bpy.context.scene
	sc.render.resolution_x, sc.render.resolution_y = 1200, 800
	gray = bpy.data.materials.new("Gris")
	gray.use_nodes = True
	bsdf = next(n for n in gray.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
	bsdf.inputs["Base Color"].default_value = (0.5, 0.5, 0.5, 1)
	bsdf.inputs["Roughness"].default_value = 0.45
	NS["hook_textures"](after["Handle"])  # même matériau partagé par toutes les pièces
	NS["cycles"]()
	raking_light()
	sc.cycles.samples = SAMPLES
	only_views = os.environ.get("KARAMBIT_VUES")  # ex. "panneau_strie,lame_fil" : ne refaire que ces gros plans
	for name, center, direction, width in CLOSEUPS:
		if only_views and name not in only_views.split(","):
			continue
		for tag, obs in (("avant", before), ("apres", after)):
			NS["only"](list(obs.values()))
			sc.view_layers[0].material_override = gray
			shoot_close(cam, os.path.join(OUT, f"gris_{name}_{tag}.png"), center, direction, width)
			sc.view_layers[0].material_override = None
			shoot_close(cam, os.path.join(OUT, f"mat_{name}_{tag}.png"), center, direction, width)


def main():
	"""Cette méthode permet de poser la variante B, de la découper et réduire, puis de rendre la planche avant / après."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	cg, _ = NS["place_b"](cam)
	before, after = build_pieces(cg)
	board(cam, before, after)


if __name__ == "__main__":
	main()
