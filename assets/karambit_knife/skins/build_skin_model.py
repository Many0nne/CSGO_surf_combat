"""Construit le karambit redéplié pour la chaîne des skins (#769) : un .glb à la taille du jeu, deux matériaux.

  blender -b --factory-startup --python assets/karambit_knife/skins/build_skin_model.py -- \
    <dossier_source_cgtrader> <dossier_travail> 0 <lame.fbx> <sortie.glb>      (~35 s)

Repart des pièces de export_cgtrader.py (studs, origine au centre de `Handle`) et y pose les UV redépliés de `Blade` et
`Frame` (`blade_uv.npz`, écrit une fois par tools/skins/repack_uv.py --max-len 3 --margin-px 5 : son packer n'est pas
déterministe, d'où les UV gardés) ; ceux du manche ne changent pas. Le .npz ne contient que des UV : le dépôt est public
et la licence du modèle n'en permet pas la redistribution, le .blend n'est donc pas versionné.
<sortie.glb> : agrandi de 1,3 (échelle du couteau dans le viewmodel) ; axes de la Handle du jeu (x épaisseur, y dos,
-z pointe). Matériaux BLADE (Blade, Frame) et GRIP (Handle, HandleStuds), les deux séries de cartes d'un skin (common.py).
<lame.fbx> : FBX de `Blade` et `Frame` redépliés, prêt à publier.
"""

import os
import sys

import bpy
import numpy as np
from mathutils import Matrix

SCALE = 1.3
MAPS_OF = {"BLADE": ("Blade", "Frame"), "GRIP": ("Handle", "HandleStuds")}
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
argv = sys.argv[sys.argv.index("--") + 1 :]
FBX, GLB = os.path.abspath(argv[3]), os.path.abspath(argv[4])


def run(path, name, args):
	"""Cette méthode permet d'exécuter un script Blender du dépôt avec ses propres arguments."""
	sys.argv = ["blender", "--", *args]
	with open(path, encoding="utf-8") as fh:
		exec(compile(fh.read(), path, "exec"), {"__name__": name, "__file__": path})


def apply_uv(ob, data):
	"""Cette méthode permet de poser les UV redépliés d'une pièce, triangle par triangle, après avoir vérifié que ses UV
	d'origine sont bien ceux contre lesquels le dépliage a été fait."""
	me = ob.data
	me.calc_loop_triangles()
	loops = np.array([t.loops[:] for t in me.loop_triangles])
	layer = me.uv_layers.active.uv
	uv = np.empty(len(me.loops) * 2, np.float32)
	layer.foreach_get("vector", uv)
	uv = uv.reshape(-1, 2)
	old, new = data[ob.name + "_old"], data[ob.name + "_new"]
	if len(loops) != len(old) or np.abs(uv[loops] - old).max() > 1e-4:
		sys.exit(f"build_skin_model : {ob.name} ne correspond pas à blade_uv.npz (source ou réduction différente)")
	uv[loops] = new
	layer.foreach_set("vector", uv.ravel())
	me.update()


run(os.path.join(ROOT, "assets", "karambit_knife", "export_cgtrader.py"), "export_cgtrader", argv[:4])
uvs = np.load(os.path.join(HERE, "blade_uv.npz"))
for part in MAPS_OF["BLADE"]:
	apply_uv(bpy.data.objects[part], uvs)
run(os.path.join(ROOT, "tools", "export_mesh_fbx.py"), "export_mesh_fbx", [FBX, "--only", "Blade,Frame"])
for name, parts in MAPS_OF.items():
	mat = bpy.data.materials.new(name)
	mat.use_nodes = True
	for part in parts:
		ob = bpy.data.objects[part]
		ob.data.transform(Matrix.Scale(SCALE, 4))
		ob.data.materials.clear()
		ob.data.materials.append(mat)
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", export_materials="EXPORT", export_animations=False)
print("[build_skin_model]", GLB)
