"""Exporte le karambit pour la publication : FBX des trois MeshParts (studs, centré sur les plaquettes) et cartes PBR.

  blender -b --factory-startup --python assets/karambit_knife/export_mesh.py -- <sortie.fbx>

Écrit aussi les cartes de make_textures.py dans assets/karambit_knife/textures (versionnées, Git LFS).
Unité du modèle : le pouce, 0,3125 stud par pouce comme le Ka-Bar (assets/kabar_viewmodel/export_mesh.py) : le karambit
fait 2,17 studs hors tout (17,7 cm). L'origine est le centre de la boîte des plaquettes : c'est la pièce `Handle` du
viewmodel, qui porte le Motor6D de la prise. tools/export_mesh_fbx.py compense l'importeur Roblox (Blender (x, y, z) ->
Roblox (x, z, -y) : pointe vers -Z local, dos vers +Y, épaisseur sur X, comme le Ka-Bar).
"""

import os
import sys

import bpy
from mathutils import Vector

STUD_PER_INCH = 0.3125

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))
out = sys.argv[sys.argv.index("--") + 1]
ns = {"__name__": "__main__", "TEX_DIR": os.path.join(here, "textures")}
for script in ("build_karambit.py", "make_textures.py"):
	with open(os.path.join(here, script), encoding="utf-8") as fh:
		exec(compile(fh.read(), script, "exec"), ns)

# Cette méthode permet de retirer le cube de la scène par défaut lorsque le FBX est exporté (sinon il devient un MeshPart de plus).
for ob in [o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("Karambit_")]:
	bpy.data.objects.remove(ob, do_unlink=True)

scales = bpy.data.objects["Karambit_Scales"]
pts = [v.co for v in scales.data.vertices]
center = Vector([(min(p[i] for p in pts) + max(p[i] for p in pts)) / 2 for i in range(3)])
print("centre des plaquettes (pouces)", tuple(round(c, 4) for c in center))

# Cette méthode permet de recentrer et de réduire chaque objet lorsque le modèle est exporté (sommets modifiés, pas l'objet).
for ob in [o for o in bpy.data.objects if o.type == "MESH"]:
	for v in ob.data.vertices:
		v.co = (v.co - center) * STUD_PER_INCH
	ob.data.update()
	pts = [v.co for v in ob.data.vertices]
	lo = Vector([min(p[i] for p in pts) for i in range(3)])
	hi = Vector([max(p[i] for p in pts) for i in range(3)])
	print(ob.name, "centre (studs, Blender)", tuple(round(c, 4) for c in (lo + hi) / 2), "taille", tuple(round(c, 4) for c in hi - lo))

sys.argv = ["blender", "--", out]
with open(os.path.join(root, "tools", "export_mesh_fbx.py"), encoding="utf-8") as fh:
	exec(fh.read(), {"__name__": "export_mesh_fbx"})
print("OK", out)
