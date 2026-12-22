"""Exporte le karambit CS:GO (#695) pour la publication : FBX des quatre MeshParts, déjà en studs du viewmodel.

  blender -b --factory-startup --python assets/karambit_knife/export_csgo.py -- <couteau.glb> <sortie.fbx> <pieces.json>

<couteau.glb> vient de csgo_import.py : repère local de l'ancien `Handle` CGTrader, échelle du jeu comprise (pas de × 1,3
à l'intégration). Roblox centre chaque MeshPart sur la boîte de son mesh : <pieces.json> donne ce centre et la taille,
dans le repère local Roblox (x, z, -y), pour poser les pièces sans relire le Model inséré (csgo_install.luau).
"""

import json
import os
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GLB, FBX, PIECES = sys.argv[sys.argv.index("--") + 1 :][:3]


def main():
	"""Cette méthode permet de relire le couteau posé, de mesurer ses pièces et d'écrire le FBX aux axes du dépôt."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.gltf(filepath=GLB)
	pieces = {}
	for ob in [o for o in bpy.data.objects if o.type == "MESH"]:
		pts = [ob.matrix_world @ v.co for v in ob.data.vertices]
		local = [(p.x, p.z, -p.y) for p in pts]
		lo, hi = [min(c) for c in zip(*local)], [max(c) for c in zip(*local)]
		pieces[ob.name] = {"at": [(a + b) / 2 for a, b in zip(lo, hi)], "size": [b - a for a, b in zip(lo, hi)]}
	assert sorted(pieces) == ["Blade", "Frame", "Handle", "HandleStuds"], sorted(pieces)
	with open(PIECES, "w", encoding="utf-8") as fh:
		json.dump(pieces, fh, indent=1)
	sys.argv = ["blender", "--", FBX]
	with open(os.path.join(ROOT, "tools", "export_mesh_fbx.py"), encoding="utf-8") as fh:
		exec(fh.read(), {"__name__": "export_mesh_fbx"})
	print("OK", FBX, os.path.getsize(FBX), "octets", json.dumps(pieces))


main()
