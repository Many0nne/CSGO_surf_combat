# Jonction (#694), étape 2 reprise 3 : maillage des brins (jonction3_brins.py) par le modificateur Skin. Chaque sommet a
# un rayon r et un relief h : l'axe est enfoncé de r − h sous la surface (bande : vers l'axe du manche ; face : vers +Y),
# pour que la section visible soit plate (largeur 2r, relief h). Skin → subdivision → remaillage voxel → lissage.
#   blender -b --factory-startup --python jonction3_brins_skin.py -- <dossier>
# Sortie : jonction/J3/souche.npz (v, f) : l'objet Racines, posé et décimé par jonction2_rendu.py (variante J3).
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1 :][0])
D = ICI / "jonction" / (sys.argv[sys.argv.index("--") + 2] if len(sys.argv) > sys.argv.index("--") + 2 else "J3")
g = json.loads((D / "brins.json").read_text(encoding="utf-8"))
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
K_SUB = 0.80  # la subdivision ramène la coque à ≈ 0,80 × son rayon pour ces branches fines
V = []
for p, r, h in zip(g["V"], g["R"], g["H"]):
    p = Vector(p)
    e = max(r - h, 0.0)
    if math.hypot(p.x, p.y) < 0.165:  # sur la face de la lame (dans l'empreinte du manche) : enfoncé vers +Y
        p.y += e
    else:  # sur la bande : enfoncé vers l'axe du manche
        n = Vector((p.x, p.y, 0)).normalized()
        p -= n * e
    V.append(p[:])
me = bpy.data.meshes.new("Brins")
me.from_pydata(V, g["E"], [])
ob = bpy.data.objects.new("Brins", me)
sc.collection.objects.link(ob)
bpy.context.view_layer.objects.active = ob
ob.select_set(True)
md = ob.modifiers.new("Skin", "SKIN")
sv = me.skin_vertices[0].data
for i, r in enumerate(g["R"]):
    sv[i].radius = (r / K_SUB, r / K_SUB)
    sv[i].use_root = False
# une racine par brin (premier sommet de chaque chaîne)
debuts = set(range(len(V))) - {b for a, b in g["E"]}
for i in debuts:
    sv[i].use_root = True
ss = ob.modifiers.new("Sub", "SUBSURF")
ss.levels = 2
bpy.ops.object.modifier_apply(modifier="Skin")
bpy.ops.object.modifier_apply(modifier="Sub")
rm = ob.modifiers.new("Voxel", "REMESH")
rm.mode, rm.voxel_size, rm.adaptivity = "VOXEL", 0.005, 0.0
bpy.ops.object.modifier_apply(modifier="Voxel")
ls = ob.modifiers.new("Lisse", "LAPLACIANSMOOTH")
ls.lambda_factor, ls.iterations, ls.use_volume_preserve = 0.5, 2, True
bpy.ops.object.modifier_apply(modifier="Lisse")
me = ob.data
me.calc_loop_triangles()
np.savez_compressed(D / "souche.npz", v=np.array([x.co[:] for x in me.vertices], np.float32),
                    f=np.array([t.vertices[:] for t in me.loop_triangles], np.int32))
print("BRINS", len(me.vertices), "sommets", len(me.loop_triangles), "triangles")
