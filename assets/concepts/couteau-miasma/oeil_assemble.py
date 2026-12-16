# Cette méthode permet de monter un assemblage d'œil (M1, M2) : globe de D allégé et ramené à R = 1, pupille vers −Y,
# UV en projection de face (u = 0,5 + x/2, v = 0,5 + z/2) pour la texture composée par oeil_compose.py, et cornée de
# verre de A, lorsqu'on veut le rendre au même cadrage que les candidats.
# blender -b --factory-startup --disable-autoexec --python oeil_assemble.py -- <dossier_script> <M1|M2>
import os
import sys

import bpy
from mathutils import Matrix, Vector

RACINE, NOM = sys.argv[sys.argv.index("--") + 1 :][:2]
CAND = os.path.join(RACINE, "oeil", "candidats")
DOSSIER = os.path.join(RACINE, "oeil", "assemblages", NOM)
TRIS_GLOBE = int(os.environ.get("OEIL_TRIS_GLOBE", "1000"))

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)


# Cette méthode permet de charger un objet d'un .blend candidat et d'en figer le maillage évalué (clés de forme,
# modificateurs voulus) dans un nouvel objet, lorsqu'on récupère une pièce sans ses dépendances.
def recuperer(lettre, nom_objet, sans_modifs=()):
    dossier = os.path.join(CAND, lettre)
    blend = next(f for f in os.listdir(dossier) if f.endswith(".blend"))
    with bpy.data.libraries.load(os.path.join(dossier, blend), link=False) as (src, dst):
        dst.objects = [nom_objet]
    o = dst.objects[0]
    bpy.context.scene.collection.objects.link(o)
    for m in list(o.modifiers):
        if m.type in sans_modifs:
            o.modifiers.remove(m)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    me.transform(o.matrix_world)
    neuf = bpy.data.objects.new(f"{lettre}_{nom_objet}", me)
    bpy.context.scene.collection.objects.link(neuf)
    bpy.data.objects.remove(o, do_unlink=True)
    return neuf


# globe : objet « Iris » de D (sphère texturée complète), recentré sur son centre de sphère, R = 1
globe = recuperer("D", "Iris")
vs = [v.co for v in globe.data.vertices]
mn = Vector([min(v[i] for v in vs) for i in range(3)])
mx = Vector([max(v[i] for v in vs) for i in range(3)])
r = (mx.x - mn.x) / 2
centre = Vector(((mn.x + mx.x) / 2, mx.y - r, (mn.z + mx.z) / 2))  # arrière sphérique, avant (−Y) aplati sous la cornée
globe.data.transform(Matrix.Scale(1 / r, 4) @ Matrix.Translation(-centre))
globe.name = "OeilGlobe"
me = globe.data
# le globe de D est troué à la pupille (D avait un second globe derrière) : on voyait l'intérieur, en gris, à travers
# un disque plus grand que la pupille peinte ; bords libres refermés
import bmesh  # noqa: E402

bm = bmesh.new()
bm.from_mesh(me)
bords = [e for e in bm.edges if e.is_boundary]
bmesh.ops.holes_fill(bm, edges=bords, sides=0)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
bm.to_mesh(me)
bm.free()
print("TROUS bords refermés", len(bords))
while me.uv_layers:
    me.uv_layers.remove(me.uv_layers[0])
uv = me.uv_layers.new(name="Face")
for p in me.polygons:
    arriere = p.center.y > 0.05
    for li in p.loop_indices:
        co = me.vertices[me.loops[li].vertex_index].co
        uv.data[li].uv = (0.01, 0.01) if arriere else (0.5 + co.x / 2, 0.5 + co.z / 2)
if me.shape_keys:
    globe.shape_key_clear()
tris0 = sum(len(p.vertices) - 2 for p in me.polygons)
dec = globe.modifiers.new("Allege", "DECIMATE")
dec.ratio = min(1.0, TRIS_GLOBE / tris0)
dg = bpy.context.evaluated_depsgraph_get()
me2 = bpy.data.meshes.new_from_object(globe.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
globe.modifiers.clear()
globe.data = me2
for p in me2.polygons:
    p.use_smooth = True
tris_globe = sum(len(p.vertices) - 2 for p in me2.polygons)

# cornée : coque de verre de A, base sans subdivision, à l'échelle du globe de A (R 0,01737)
cornee = recuperer("A", "Lens_01", sans_modifs={"SUBSURF"})
cornee.data.transform(Matrix.Scale(1 / 0.01737, 4))
cornee.name = "OeilCornee"
for p in cornee.data.polygons:
    p.use_smooth = True
# coque humide sans réfraction (Roblox n'en fait pas, et le verre grossissait l'iris et grisait la pupille) :
# transparent + reflet brillant pondéré par Fresnel
mc = bpy.data.materials.new("Cornee_humide")
mc.use_nodes = True
nc = mc.node_tree
for n in list(nc.nodes):
    if n.type != "OUTPUT_MATERIAL":
        nc.nodes.remove(n)
sortie = next(n for n in nc.nodes if n.type == "OUTPUT_MATERIAL")
fr = nc.nodes.new("ShaderNodeFresnel")
fr.inputs["IOR"].default_value = 1.376
tr = nc.nodes.new("ShaderNodeBsdfTransparent")
gl = nc.nodes.new("ShaderNodeBsdfGlossy")
gl.inputs["Roughness"].default_value = 0.03
mix = nc.nodes.new("ShaderNodeMixShader")
nc.links.new(fr.outputs[0], mix.inputs[0])
nc.links.new(tr.outputs[0], mix.inputs[1])
nc.links.new(gl.outputs[0], mix.inputs[2])
nc.links.new(mix.outputs[0], sortie.inputs["Surface"])
cornee.data.materials.clear()
cornee.data.materials.append(mc)
cornee.visible_shadow = False  # le reflet rasant de la coque dessinait une ombre nette sur le globe
tris_cornee = sum(len(p.vertices) - 2 for p in cornee.data.polygons)

# matière du globe : couleur et normales composées, sclère humide
mat = bpy.data.materials.new(f"Oeil_{NOM}")
mat.use_nodes = True
nt = mat.node_tree
bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs["Roughness"].default_value = 0.45
bsdf.inputs["Specular IOR Level"].default_value = 0.2  # l'humidité est portée par la coque ; sinon pupille grisée
tc = nt.nodes.new("ShaderNodeTexImage")
tc.image = bpy.data.images.load(os.path.join(DOSSIER, "couleur.png"))
tc.image.pack()
nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
tn = nt.nodes.new("ShaderNodeTexImage")
tn.image = bpy.data.images.load(os.path.join(DOSSIER, "normales.png"))
tn.image.colorspace_settings.name = "Non-Color"
tn.image.pack()
nm = nt.nodes.new("ShaderNodeNormalMap")
nm.uv_map = "Face"
nm.inputs["Strength"].default_value = float(os.environ.get("OEIL_NORMALES", "0.4"))  # 1 : aspect froissé (M2)
nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
me2.materials.clear()
me2.materials.append(mat)

racine = bpy.data.objects.new(f"Oeil_{NOM}", None)
bpy.context.scene.collection.objects.link(racine)
globe.parent = racine
cornee.parent = racine
for d in (bpy.data.libraries,):
    for lib in list(d):
        d.remove(lib)
chemin = os.path.join(DOSSIER, f"{NOM}.blend")
bpy.ops.wm.save_as_mainfile(filepath=chemin, compress=True)
print(f"ASSEMBLE {NOM} globe {tris0} -> {tris_globe} tris, cornee {tris_cornee} tris, total {tris_globe + tris_cornee} -> {chemin}")
