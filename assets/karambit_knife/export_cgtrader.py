"""Exporte le karambit CGTrader (variante B, réduit selon D2) pour la publication : FBX des quatre MeshParts en studs.

  blender -b --factory-startup --python assets/karambit_knife/export_cgtrader.py -- <dossier_source> <dossier_travail> 0 <sortie.fbx>

Même convention que export_mesh.py (R12) : 0,3125 stud par pouce, origine au centre de la boîte de la pièce `Handle`
(corps du manche et panneaux, celle qui porte le Motor6D de la prise), puis tools/export_mesh_fbx.py (rotation de 180°
autour de Z pour l'importeur Roblox). Donne aussi le centre de chaque pièce par rapport à `Handle` et le décalage de la
prise par rapport au R12 (centre de ses plaquettes, origine de son `Handle`), à reporter sur le Motor6D à l'intégration.
"""

import os
import sys

import bpy
from mathutils import Matrix

STUD_PER_INCH = 0.3125
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
argv = sys.argv[sys.argv.index("--") + 1 :]
FBX_OUT = argv[3]  # argv[2] : nombre d'échantillons, lu par cgtrader_import.py (sans effet ici)
NS = {"__name__": "cgtrader_lod", "__file__": os.path.join(HERE, "cgtrader_lod.py")}
with open(NS["__file__"], encoding="utf-8") as fh:
	exec(compile(fh.read(), NS["__file__"], "exec"), NS)
bbox = NS["NS"]["world_bbox"]


def center(obs):
	"""Cette méthode permet de lire le centre de la boîte englobante (sommets) d'une liste d'objets."""
	lo, hi = bbox(obs)
	return (lo + hi) / 2


def main():
	"""Cette méthode permet de construire les pièces réduites, mesurer le décalage de la prise et écrire le FBX en studs."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	cg, r12 = NS["NS"]["place_b"](cam)
	r12_origin = center([o for o in r12 if o.name.startswith("Karambit_Scales")])
	before, after = NS["build_pieces"](cg)
	origin = center([after["Handle"]])
	off = origin - r12_origin
	print(f"[prise] origine Handle R12 (centre des plaquettes, po) {tuple(round(c, 4) for c in r12_origin)}")
	print(f"[prise] origine Handle CGTrader (po) {tuple(round(c, 4) for c in origin)}")
	print(f"[prise] décalage CGTrader - R12 : po {tuple(round(c, 4) for c in off)}  studs (Blender x, y, z) {tuple(round(c * STUD_PER_INCH, 4) for c in off)}")
	keep = set(after.values())
	for o in list(bpy.data.objects):
		if o not in keep:
			bpy.data.objects.remove(o, do_unlink=True)
	for ob in keep:
		ob.data.transform(Matrix.Scale(STUD_PER_INCH, 4) @ Matrix.Translation(-origin))
		ob.data.update()
		lo, hi = bbox([ob])
		print(f"[pièce] {ob.name:12s} centre (studs, Blender) {tuple(round(c, 4) for c in (lo + hi) / 2)}  taille {tuple(round(c, 4) for c in hi - lo)}  tri {NS['tri_count'](ob)}")
	sys.argv = ["blender", "--", FBX_OUT]
	with open(os.path.join(ROOT, "tools", "export_mesh_fbx.py"), encoding="utf-8") as fh:
		exec(fh.read(), {"__name__": "export_mesh_fbx"})
	print("OK", FBX_OUT, os.path.getsize(FBX_OUT), "octets")


main()
