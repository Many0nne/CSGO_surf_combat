# Jonction (#694), étape 2 reprise 2 : maillage de la souche depuis le squelette (jonction2r2_graphe.py).
# Modificateur Skin (rayon par sommet) → subdivision → union avec un manchon de fond mince (révolution, sous la gaine)
# → remaillage voxel → lissage laplacien. Sortie dense (la décimation à 6 000 triangles se fait dans jonction2_rendu.py).
#   blender -b --factory-startup --python jonction2r2_skin.py -- <dossier> [voxel] [lissage]
# Sortie : jonction/J2/R2/souche.npz (v, f), jonction/J2/R2/skin.blend.
import json
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI = Path(ARGS[0])
VOXEL = float(ARGS[1]) if len(ARGS) > 1 else 0.009
LISSE = int(ARGS[2]) if len(ARGS) > 2 else 4
D = ICI / "jonction" / "J2" / "R2"
g = json.loads((D / "graphe.json").read_text(encoding="utf-8"))
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

# ── squelette + Skin ──
me = bpy.data.meshes.new("Squelette")
me.from_pydata(g["V"], g["E"], [])
ob = bpy.data.objects.new("Squelette", me)
sc.collection.objects.link(ob)
bpy.context.view_layer.objects.active = ob
ob.select_set(True)
md = ob.modifiers.new("Skin", "SKIN")
md.use_smooth_shade = True
sv = me.skin_vertices[0].data
K_SUB = 0.70  # la subdivision ramène la coque du Skin à ≈ 0,70 × son rayon : on compense
for i, r in enumerate(g["R"]):
    k_ = 1.0 if g["roles"][i] == "laniere" else K_SUB  # les branches fines ne rétrécissent presque pas
    sv[i].radius = (r / k_, r / k_)
    sv[i].use_root = False
# une racine par composante connexe (sinon le Skin refuse la composante)
bm = bmesh.new()
bm.from_mesh(me)
bm.verts.ensure_lookup_table()
vu = set()
for v in bm.verts:
    if v.index in vu:
        continue
    pile = [v]
    comp = []
    while pile:
        x = pile.pop()
        if x.index in vu:
            continue
        vu.add(x.index)
        comp.append(x.index)
        pile += [e.other_vert(x) for e in x.link_edges]
    sv[max(comp, key=lambda i: g["R"][i])].use_root = True
bm.free()
ss = ob.modifiers.new("Sub", "SUBSURF")
ss.levels = 2
bpy.ops.object.modifier_apply(modifier="Skin")
bpy.ops.object.modifier_apply(modifier="Sub")
print("SKIN", len(ob.data.vertices), "sommets")

# ── manchon de fond (révolution, mince, sous les cordons ; couvre bague et col) ──
prof = [(0.170, -0.058), (0.205, -0.052), (0.214, -0.045), (0.214, 0.055), (0.185, 0.068), (0.160, 0.080)]
n = 48
vs, fs = [], []
for r, z in prof:
    for k in range(n):
        a = 2 * np.pi * k / n
        vs.append((r * np.sin(a), -r * np.cos(a), z))
for i in range(len(prof) - 1):
    for k in range(n):
        a, b = i * n + k, i * n + (k + 1) % n
        fs.append((a, b, b + n, a + n))
vs.append((0, 0, prof[0][1]))
vs.append((0, 0, prof[-1][1]))
for k in range(n):
    fs.append((len(vs) - 2, (k + 1) % n, k))
    fs.append((len(vs) - 1, (len(prof) - 1) * n + k, (len(prof) - 1) * n + (k + 1) % n))
m2 = bpy.data.meshes.new("Manchon")
m2.from_pydata(vs, [], fs)
o2 = bpy.data.objects.new("Manchon", m2)
sc.collection.objects.link(o2)
for o in sc.objects:
    o.select_set(o in (ob, o2))
bpy.context.view_layer.objects.active = ob
bpy.ops.object.join()

# ── fusion : remaillage voxel puis lissage ──
rm = ob.modifiers.new("Voxel", "REMESH")
rm.mode = "VOXEL"
rm.voxel_size = VOXEL
rm.adaptivity = 0.0
bpy.ops.object.modifier_apply(modifier="Voxel")
if LISSE:
    ls = ob.modifiers.new("Lisse", "LAPLACIANSMOOTH")
    ls.lambda_factor = 0.6
    ls.iterations = LISSE
    ls.use_volume_preserve = True
    bpy.ops.object.modifier_apply(modifier="Lisse")
# la lame retranchée : la moitié enterrée des cordons ne ressort pas de l'autre côté là où la lame est fine (arête)
sup = np.load(ICI / "jonction" / "J2" / "supports.npz")
ml = bpy.data.meshes.new("LameCoupe")
ml.from_pydata(sup["Lame_v"].tolist(), [], sup["Lame_f"].tolist())
ol = bpy.data.objects.new("LameCoupe", ml)
sc.collection.objects.link(ol)
bo = ob.modifiers.new("SansLame", "BOOLEAN")
bo.operation = "DIFFERENCE"
bo.object = ol
bo.solver = "EXACT"
bpy.context.view_layer.objects.active = ob
bpy.ops.object.modifier_apply(modifier="SansLame")
bpy.data.objects.remove(ol)
me = ob.data
me.calc_loop_triangles()
v = np.array([x.co[:] for x in me.vertices], np.float32)
f = np.array([t.vertices[:] for t in me.loop_triangles], np.int32)
np.savez_compressed(D / "souche.npz", v=v, f=f)
bpy.ops.wm.save_as_mainfile(filepath=str(D / "skin.blend"))
print("SOUCHE", len(v), "sommets", len(f), "triangles")
