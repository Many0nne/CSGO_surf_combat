# Cette méthode permet de lister objets, triangles, matériaux et images d'un .blend candidat lorsqu'on remplit SOURCES.md
# (blender -b --factory-startup --disable-autoexec <fichier.blend> --python oeil_inventaire.py).
import bpy

print("=== INVENTAIRE", bpy.data.filepath)
dg = bpy.context.evaluated_depsgraph_get()
total = 0
for o in bpy.data.objects:
    ligne = f"  OBJ {o.name!r} type={o.type} parent={o.parent.name if o.parent else None} dim={tuple(round(d, 4) for d in o.dimensions)} loc={tuple(round(v, 4) for v in o.matrix_world.translation)}"
    if o.type == "MESH":
        me = o.data
        tris = sum(len(p.vertices) - 2 for p in me.polygons)
        ev = o.evaluated_get(dg).to_mesh()
        tris_ev = sum(len(p.vertices) - 2 for p in ev.polygons)
        o.evaluated_get(dg).to_mesh_clear()
        total += tris
        mods = [m.type for m in o.modifiers]
        mats = [s.material.name if s.material else None for s in o.material_slots]
        ligne += f" tris={tris} tris_modif={tris_ev} mods={mods} mats={mats} uv={[u.name for u in me.uv_layers]} keys={[k.name for k in me.shape_keys.key_blocks] if me.shape_keys else []}"
    print(ligne)
print("  TRIS_BASE_TOTAL", total)
for m in bpy.data.materials:
    if m.node_tree:
        types = sorted({n.type for n in m.node_tree.nodes})
        imgs = [n.image.name for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
        print(f"  MAT {m.name!r} users={m.users} noeuds={len(m.node_tree.nodes)} types={types} images={imgs}")
for im in bpy.data.images:
    print(f"  IMG {im.name!r} {tuple(im.size)} packed={bool(im.packed_file)} src={im.filepath!r}")
print("  TEXTES", [t.name for t in bpy.data.texts])
