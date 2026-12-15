# Chair, étape 2 (#694) : inventaire d'un .blend téléchargé, sans exécuter de script :
#   blender -b --factory-startup --disable-autoexec <fichier.blend> --python chair_bk_inspecter.py
# Liste objets (type, modificateurs et leurs entrées), groupes de nœuds géométriques (entrées, sorties, nombre de
# nœuds), textes (scripts embarqués) et pilotes.
import bpy

print("=== OBJETS")
for o in bpy.data.objects:
    mods = []
    for m in o.modifiers:
        e = ""
        if m.type == "NODES" and m.node_group:
            g = m.node_group
            vals = []
            for it in g.interface.items_tree:
                if getattr(it, "in_out", None) == "INPUT" and it.socket_type != "NodeSocketGeometry":
                    try:
                        v = m[it.identifier]
                        v = v.name if hasattr(v, "name") else (tuple(v) if hasattr(v, "__len__") and not isinstance(v, str) else v)
                    except (KeyError, TypeError):
                        v = "?"
                    vals.append(f"{it.name}={v}")
            e = f" groupe={g.name} entrées=" + ", ".join(vals)
        mods.append(f"{m.name}:{m.type}{e}")
    print(f"  {o.name} [{o.type}] parent={o.parent.name if o.parent else '-'} mods={mods}")
print("=== GROUPES DE NŒUDS")
for g in bpy.data.node_groups:
    if g.bl_idname != "GeometryNodeTree":
        continue
    ent = [(i.name, i.socket_type) for i in g.interface.items_tree if getattr(i, "in_out", None) == "INPUT"]
    sor = [(i.name, i.socket_type) for i in g.interface.items_tree if getattr(i, "in_out", None) == "OUTPUT"]
    print(f"  {g.name} : {len(g.nodes)} nœuds ; entrées {ent} ; sorties {sor}")
print("=== TEXTES", [t.name for t in bpy.data.texts])
print("=== PILOTES", sum(len(o.animation_data.drivers) for o in bpy.data.objects if o.animation_data))
