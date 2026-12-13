"""Exporte les triangles projetés sur le plan (y, z) d'un maillage, en pouces, dans un .npy (N, 3, 2).

Usage : blender -b --factory-startup --python dump_tris.py -- stl <fichier.stl> <sortie.npy> <flips>
        blender -b --factory-startup --python dump_tris.py -- script <build_karambit.py> <sortie.npy>
stl : alignement ACP (épaisseur X, longueur Y), mm -> pouces, flips comme render_refs.py, centré sur sa boîte.
script : objets Karambit_* dans leur repère (pouces), sans transformation.
"""

import math
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1 :]
mode, src, out = argv[0], argv[1], argv[2]
for ob in list(bpy.data.objects):
	bpy.data.objects.remove(ob, do_unlink=True)


def tris_of(ob, mat):
	"""Cette méthode permet de lister les triangles (y, z) de ob une fois transformés par mat (3x3) et la matrice monde."""
	me = ob.data
	me.calc_loop_triangles()
	co = np.array([ob.matrix_world @ v.co for v in me.vertices])
	co = co @ np.array(mat).T
	idx = np.array([t.vertices[:] for t in me.loop_triangles])
	return co[idx][:, :, 1:3]


if mode == "stl":
	flips = argv[3] if len(argv) > 3 else ""
	bpy.ops.wm.stl_import(filepath=src)
	ob = bpy.context.selected_objects[0]
	pts = np.array([v.co for v in ob.data.vertices]) / 25.4
	c = pts.mean(axis=0)
	_, _, vt = np.linalg.svd(pts - c, full_matrices=False)
	rot = Matrix((Vector(np.cross(vt[0], vt[1])), Vector(vt[0]), Vector(vt[1])))
	if "y" in flips:
		rot = Matrix.Diagonal((-1, -1, 1)) @ rot
	if "z" in flips:
		rot = Matrix.Diagonal((-1, 1, -1)) @ rot
	if "r" in flips:
		rot = Matrix.Rotation(math.pi, 3, "X") @ rot
	q = (pts - c) @ np.array(rot).T
	mid = (q.min(axis=0) + q.max(axis=0)) / 2
	ob.data.vertices.foreach_set("co", (q - mid).astype(np.float32).ravel())
	ob.data.update()
	tris = tris_of(ob, Matrix.Identity(3))
else:
	ns = {"__name__": "__main__"}
	with open(src, encoding="utf-8") as f:
		exec(compile(f.read(), src, "exec"), ns)
	tris = np.concatenate([tris_of(o, Matrix.Identity(3)) for o in bpy.data.objects if o.name.startswith("Karambit_")])
np.save(out, tris)
print("[DUMP]", out, tris.shape, tris.reshape(-1, 2).min(axis=0), tris.reshape(-1, 2).max(axis=0))
