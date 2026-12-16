# Jonction (#694), étape 2 : export des supports de la souche (lame, poignée, bande, chair) en coordonnées monde,
# modificateurs appliqués, depuis le fichier assemblé de l'étape 1.
#   blender -b --factory-startup --python jonction2_export.py -- <dossier> <jonction.blend>
# Sortie : jonction/J2/supports.npz (<nom>_v, <nom>_f pour chaque objet).
import sys
from pathlib import Path

import bpy
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, BLEND = Path(ARGS[0]), ARGS[1]
bpy.ops.wm.open_mainfile(filepath=BLEND)
dg = bpy.context.evaluated_depsgraph_get()
out = {}


# Cette méthode permet de lire un objet évalué (modificateurs appliqués) en sommets monde et triangles.
def lire(o):
    oe = o.evaluated_get(dg)
    me = oe.to_mesh()
    me.calc_loop_triangles()
    v = np.array([oe.matrix_world @ x.co for x in me.vertices], dtype=np.float32)
    f = np.array([t.vertices[:] for t in me.loop_triangles], dtype=np.int32)
    oe.to_mesh_clear()
    return v, f


for o in bpy.context.scene.objects:
    if o.type == "MESH":
        v, f = lire(o)
        out[o.name + "_v"], out[o.name + "_f"] = v, f
        print("OBJET", o.name, len(v), len(f))
(ICI / "jonction" / "J2").mkdir(parents=True, exist_ok=True)
np.savez_compressed(ICI / "jonction" / "J2" / "supports.npz", **out)
print("FIN")
