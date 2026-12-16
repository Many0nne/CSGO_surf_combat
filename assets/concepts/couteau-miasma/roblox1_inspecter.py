# Préparation Roblox (#694), étape 1 : inventaire de la scène haute (objets, parents, modificateurs, attributs, UV,
# matières, boîtes, empties), sans rien modifier.
#   blender -b --factory-startup --python roblox1_inspecter.py -- <scene.blend>
import sys

import bpy
from mathutils import Vector

bpy.ops.wm.open_mainfile(filepath=sys.argv[sys.argv.index("--") + 1])
dg = bpy.context.evaluated_depsgraph_get()
for ob in bpy.context.scene.objects:
    print("OBJ", ob.name, ob.type, "parent=", ob.parent.name if ob.parent else None, "loc=", tuple(round(v, 4) for v in ob.location),
          "rot=", tuple(round(v, 4) for v in ob.rotation_euler), "scale=", tuple(round(v, 4) for v in ob.scale),
          "hide_render=", ob.hide_render)
    if ob.type != "MESH":
        continue
    me = ob.data
    ev = ob.evaluated_get(dg).to_mesh()
    vs = [ob.matrix_world @ v.co for v in ev.vertices]
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    ntri = sum(len(p.vertices) - 2 for p in ev.polygons)
    print("   mods=", [(m.name, m.type) for m in ob.modifiers], "tri_eval=", ntri, "verts=", len(ev.vertices),
          "base_polys=", len(me.polygons))
    print("   bbox", tuple(round(v, 4) for v in mn), tuple(round(v, 4) for v in mx))
    print("   mats=", [m.name if m else None for m in me.materials], "uv=", [u.name for u in me.uv_layers])
    print("   attrs=", [(a.name, a.domain, a.data_type) for a in me.attributes if not a.name.startswith(".")])
    for m in me.materials:
        if m and m.use_nodes:
            imgs = [n.image.name + ":" + str(n.image.size[:]) for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
            types = sorted({n.type for n in m.node_tree.nodes})
            print("   MAT", m.name, "imgs=", imgs, "nodes=", types)
    ob.evaluated_get(dg).to_mesh_clear()
for k, v in bpy.context.scene.items():
    print("SCENEPROP", k, str(v)[:200])
