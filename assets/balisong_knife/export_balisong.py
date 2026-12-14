"""Exporte le balisong (#725) pour la publication : FBX des quatre MeshParts en studs, position ouverte (position de jeu).

  blender -b --factory-startup --python assets/balisong_knife/export_balisong.py -- <nox_balisong.glb> <sortie.fbx>

Même convention que export_otf.py (#722) et export_cgtrader.py (karambit) : 0,3125 stud par pouce, puis
tools/export_mesh_fbx.py (rotation de 180° autour de Z pour l'importeur Roblox). Origine commune : milieu des deux pivots.
Pièces : Blade, SafeHandle, BiteHandle, Latch ; transformations cuites dans les maillages (objets à l'identité), ouvert,
loquet tel que dans le GLB. Aucun décimage : 6 698 triangles en tout, le karambit en jeu en a 33 049.
Donne, pour le montage des Motor6D (étape 2), le centre de chaque pièce et ses axes de rotation, en studs, taille réelle
(avant le x1,3 du viewmodel), dans le repère Blender et le repère Roblox du Model inséré ((x, y, z) -> (-x, z, y) après
la rotation de 180° : à vérifier sur le Model publié, comme pour le karambit).
"""

import os
import sys

import bpy
from mathutils import Matrix

STUD_PER_INCH = 0.3125
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
argv = sys.argv[sys.argv.index("--") + 1 :]
FBX_OUT = argv[1]
NS = {"__name__": "balisong_import", "__file__": os.path.join(HERE, "balisong_import.py")}
with open(NS["__file__"], encoding="utf-8") as fh:
	exec(compile(fh.read(), NS["__file__"], "exec"), NS)


def fmt(v):
	"""Cette méthode permet d'écrire un vecteur en studs arrondis."""
	return "(" + ", ".join(f"{c:+.4f}" for c in v) + ")"


def main():
	"""Cette méthode permet de poser le balisong ouvert, de cuire les transformations en studs autour du milieu des pivots,
	d'afficher centres et axes de chaque pièce et d'écrire le FBX."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	pieces, info = NS["place"](argv[0])
	NS["set_pose"](pieces, 0.0)
	latch = pieces["Latch"]
	mw = latch.matrix_world.copy()
	latch.parent = None
	latch.matrix_world = mw
	scale = Matrix.Scale(STUD_PER_INCH, 4)
	for ob in pieces.values():
		ob.data.transform(scale @ ob.matrix_world)
		ob.matrix_world = Matrix.Identity(4)
		ob.data.update()
		a, b = NS["world_bbox"]([ob])
		c = (a + b) / 2
		print(f"[pièce] {ob.name:10s} centre (studs, Blender) {fmt(c)}  taille {fmt(b - a)}  tri {NS['tri_count'](ob)}")
		if ob.name in info["axes"]:
			p = info["axes"][ob.name] * STUD_PER_INCH
			print(f"[axe]   {ob.name:10s} axe X par {fmt(p)} (Blender, studs) ; depuis le centre de la pièce {fmt(p - c)}")
	sys.argv = ["blender", "--", FBX_OUT]
	with open(os.path.join(ROOT, "tools", "export_mesh_fbx.py"), encoding="utf-8") as fh:
		exec(fh.read(), {"__name__": "export_mesh_fbx"})
	print("OK", FBX_OUT, os.path.getsize(FBX_OUT), "octets")


main()
