# Jonction (#694), étape 2 reprise 8 : scène de rendu J8<V> : arme assemblée avec la chair J8<V> (base.blend, écrite
# par matiere_blender.py) + les veines enroulées sur le manche (VeinesManche, jonction8_manche.py), avec les mêmes
# attributs que la chair (Couleur, Rugo, Fib, Zone, UV Fibres et Plan) et une copie de la matière « Chair » dont la
# carte de fibres est celle des veines du manche.
#   blender -b --factory-startup --python jonction8_scene.py -- <dossier> <A|B>   → jonction/J8<V>/miasma_jonction.blend
import os
import sys
from pathlib import Path

import bpy
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, VAR = Path(ARGS[0]), ARGS[1]
NOMV = VAR if VAR.startswith("J") else f"J8{VAR}"  # « A » → J8A ; un nom complet (J9) tel quel
D = ICI / "jonction" / NOMV
bpy.ops.wm.open_mainfile(filepath=str(D / "base.blend"))
sc = bpy.context.scene
assert sc.objects["Lame"].data.materials[0].name == "PierreA", "base sans la pierre A (étape « scene »)"
d = np.load(D / "veines_manche.npz")
me = bpy.data.meshes.new("VeinesManche")
me.from_pydata(d["v"].tolist(), [], d["f"].tolist())
me.validate()
n = len(me.vertices)
att = me.color_attributes.new("Couleur", "FLOAT_COLOR", "POINT")
att.data.foreach_set("color", np.c_[d["couleur"], np.ones(n)].ravel())
me.attributes.new("Rugo", "FLOAT", "POINT").data.foreach_set("value", d["rugo"])
me.attributes.new("Fib", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", np.c_[d["fib"], np.zeros(n)].ravel())
me.attributes.new("Zone", "FLOAT", "POINT").data.foreach_set("value", np.ones(n))
vi = np.zeros(len(me.loops), int)
me.loops.foreach_get("vertex_index", vi)
tuile, etire = float(os.environ.get("CHAIR_TEX_TUILE", "1.0")), float(os.environ.get("CHAIR_TEX_ETIRE", "2.0"))
me.uv_layers.new(name="Fibres").data.foreach_set("uv", np.c_[d["fib"][vi, 1] / tuile, d["fib"][vi, 0] * etire / tuile].ravel())
me.uv_layers.new(name="Plan").data.foreach_set("uv", d["uvp"][vi].ravel())
for p in me.polygons:
    p.use_smooth = True
ob = bpy.data.objects.new("VeinesManche", me)
sc.collection.objects.link(ob)
bour = sc.objects["Bourrelet"]
mw = ob.matrix_world.copy()
ob.parent = bour.parent
ob.matrix_world = mw
m = bour.data.materials[0].copy()
m.name = "ChairManche"
for nd_ in m.node_tree.nodes:
    if nd_.type == "TEX_IMAGE" and nd_.image and "fibres" in nd_.image.name.lower():
        nd_.image = bpy.data.images.load(str(D / "veines_manche_fibres.png"))
        nd_.image.colorspace_settings.name = "Non-Color"
        print("FIBRES remplacées")
me.materials.append(m)
bpy.ops.wm.save_as_mainfile(filepath=str(D / "miasma_jonction.blend"))
print("SCENE J8" + VAR, n, "sommets")
