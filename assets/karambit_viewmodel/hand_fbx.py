# hand_fbx.py
# FBX des pièces de la main gantée du Karambit (#695, S4) : un objet par pièce, triangles et normales par coin de la
# variante B de hand.json (hand_mesh.py), recentrés sur leur boîte. OUTIL DE TRAVAIL SEULEMENT : la main aide à créer
# les animations (poses de l'index, du pouce, des doigts) ; elle n'est jamais publiée ni livrée dans le viewmodel
# (décision de l'utilisateur, 10/12 : en jeu, le bras fin de base seul). Sert à l'ouvrir dans Blender ou à la montrer.
# Usage : blender -b --factory-startup --python assets/karambit_viewmodel/hand_fbx.py -- <hand.json> <sortie.fbx>
# Axes du dépôt (docs/assets.md) : Roblox (x, y, z) = Blender (x, z, -y), et rotation de 180° autour de Z avant l'export
# (l'importeur Roblox donne (-x, z, y) depuis un FBX brut), comme tools/export_mesh_fbx.py.
import json
import math
import sys

import bpy
from mathutils import Matrix

PIECES = ("Main", "Doigts", "DoigtsBout", "IndexBase", "IndexBout", "Pouce", "Manchette")


# Cette méthode permet de convertir un point du repère Roblox d'une pièce vers celui de Blender.
def to_blender(p):
	return (p[0], -p[2], p[1])


# Cette méthode permet de créer l'objet d'une pièce lorsque ses triangles et ses normales par coin sont lus :
# sommets recentrés sur la boîte, normales personnalisées (ombrage lisse des volumes arrondis, comme le rendu validé).
def make_piece(name, tris, normals):
	pts = [p for tri in tris for p in tri]
	lo = [min(p[i] for p in pts) for i in range(3)]
	hi = [max(p[i] for p in pts) for i in range(3)]
	c = [(lo[i] + hi[i]) / 2 for i in range(3)]
	verts = [to_blender([p[i] - c[i] for i in range(3)]) for p in pts]
	faces = [(3 * k, 3 * k + 1, 3 * k + 2) for k in range(len(tris))]
	mesh = bpy.data.meshes.new(name)
	mesh.from_pydata(verts, [], faces)
	mesh.update()
	corner = [to_blender(n) for tri in normals for n in tri]
	mesh.normals_split_custom_set([corner[li.vertex_index] for li in mesh.loops])
	for poly in mesh.polygons:
		poly.use_smooth = True
	obj = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(obj)
	return obj, [hi[i] - lo[i] for i in range(3)]


args = sys.argv[sys.argv.index("--") + 1 :]
data = json.load(open(args[0], encoding="utf-8"))
for o in list(bpy.data.objects):
	bpy.data.objects.remove(o)
objs = []
for name in PIECES:
	obj, size = make_piece(name, data["variants"]["B"][name], data["normals"]["B"][name])
	objs.append(obj)
	print("ok", name, len(data["variants"]["B"][name]), "triangles, boîte (Roblox)", [round(v, 4) for v in size])
turn = Matrix.Rotation(math.pi, 4, "Z")
for obj in objs:
	obj.matrix_world = turn @ obj.matrix_world
bpy.context.view_layer.update()
bpy.ops.export_scene.fbx(filepath=args[1], apply_scale_options="FBX_SCALE_ALL", object_types={"MESH"}, use_selection=False)
print("ok", args[1])
