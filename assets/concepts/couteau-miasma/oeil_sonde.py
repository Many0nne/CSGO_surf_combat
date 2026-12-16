# Cette méthode permet de sonder un .blend candidat (UV des maillages contre leur position, branchements des matières,
# clés de forme, pilotes, nœuds d'un groupe) lorsqu'on prépare un assemblage d'œil ; ne lance aucun script du fichier.
# blender -b --factory-startup --disable-autoexec <fichier.blend> --python oeil_sonde.py -- <groupe_a_detailler>
import sys

import bpy

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
for o in bpy.data.objects:
    if o.type != "MESH":
        continue
    me = o.data
    print("OBJ", o.name, "verts", len(me.vertices), "uv", [u.name for u in me.uv_layers])
    for uvl in me.uv_layers:
        xs, zs, us, vs = [], [], [], []
        for p in me.polygons:
            for li in p.loop_indices:
                co = me.vertices[me.loops[li].vertex_index].co
                uv = uvl.data[li].uv
                xs.append(co.x)
                zs.append(co.z)
                us.append(uv.x)
                vs.append(uv.y)
        n = len(us)
        # pente u = a*x + b et v = c*z + d par moindres carrés, et résidu : planaire de face si résidu faible
        for nom, a_, b_ in (("u~x", xs, us), ("v~z", zs, vs), ("u~z", zs, us), ("v~x", xs, vs)):
            mx, my = sum(a_) / n, sum(b_) / n
            sxx = sum((x - mx) ** 2 for x in a_)
            sxy = sum((x - mx) * (y - my) for x, y in zip(a_, b_))
            pente = sxy / sxx if sxx else 0
            res = (sum((y - my - pente * (x - mx)) ** 2 for x, y in zip(a_, b_)) / n) ** 0.5
            print(f"   {uvl.name} {nom}: pente={pente:.3f} origine={my - pente * mx:.4f} residu={res:.4f}")
        print(f"   {uvl.name} u[{min(us):.3f},{max(us):.3f}] v[{min(vs):.3f},{max(vs):.3f}]")
    if me.shape_keys:
        print("   CLES", [(k.name, round(k.value, 3)) for k in me.shape_keys.key_blocks])
        if me.shape_keys.animation_data:
            for d in me.shape_keys.animation_data.drivers:
                print("   PILOTE cle", d.data_path, d.driver.expression)
    print("   PROPS", {k: o[k] for k in o.keys() if not k.startswith("_")})
for m in bpy.data.materials:
    if not m.node_tree:
        continue
    print("MAT", m.name)
    for l in m.node_tree.links:
        print(f"   {l.from_node.name}.{l.from_socket.name} -> {l.to_node.name}.{l.to_socket.name}")
    for n in m.node_tree.nodes:
        if n.type == "TEX_IMAGE":
            print("   IMG", n.name, n.image.name if n.image else None, n.image.colorspace_settings.name if n.image else "")
for g in bpy.data.node_groups:
    if g.name not in args:
        continue
    print("GROUPE", g.name, len(g.nodes), "noeuds")
    if g.animation_data:
        for d in g.animation_data.drivers:
            print("   PILOTE", d.data_path, repr(d.driver.expression), [(v.name, [t.data_path for t in v.targets]) for v in d.driver.variables])
    entree = next(n for n in g.nodes if n.type == "GROUP_INPUT")
    for l in g.links:
        if l.from_node == entree:
            print(f"   ENTREE {l.from_socket.name} -> {l.to_node.name}({l.to_node.type}).{l.to_socket.name}")
