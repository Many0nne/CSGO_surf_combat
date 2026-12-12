# Préparation Roblox (#694), étape 3 : contrôle de l'aller-retour du paquet d'export. La scène de rendu de l'étape 2
# (miasma_roblox_cuit.blend : lumières, caméra, monde) est vidée de ses pièces ; les FBX de roblox/export/ y sont
# réimportés, la rotation de 180° de tools/export_mesh_fbx.py est annulée, chaque pièce reçoit une Principled qui ne lit
# que ses PNG du paquet (l'œil : ses matières d'origine). Mesures pièce par pièce contre miasma_export.blend (sommets,
# faces retournées, normales de coin) ; rendu 3/4 Cycles → roblox/controle3/retour_34.png, roblox/retour.json.
#   blender -b --factory-startup --python roblox3_retour.py -- <dossier>
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

ICI = Path(sys.argv[sys.argv.index("--") + 1 :][0])
R = ICI / "roblox"
E = R / "export"
D = R / "controle3"
D.mkdir(exist_ok=True)
info = json.loads((E / "miasma.json").read_text(encoding="utf-8"))
PIECES = list(info["pieces"])

# référence : les pièces telles qu'exportées (avant la rotation du script d'export)
ref = {}
with bpy.data.libraries.load(str(E / "miasma_export.blend"), link=False) as (src, dst):
    dst.objects = list(PIECES)
for ob in dst.objects:
    me = ob.data
    cn_par_sommet = {}
    for li, l in enumerate(me.loops):
        cn_par_sommet.setdefault(l.vertex_index, []).append(np.array(ob.matrix_basis.to_3x3() @ me.corner_normals[li].vector))
    ref[ob.name] = {"co": np.array([tuple(ob.matrix_basis @ v.co) for v in me.vertices]),
                    "fn": np.array([tuple(ob.matrix_basis.to_3x3() @ p.normal) for p in me.polygons]),
                    "centres": np.array([tuple(ob.matrix_basis @ p.center) for p in me.polygons]),
                    "cn": cn_par_sommet, "tri": len(me.polygons),
                    "fcn": [[(np.array(ob.matrix_basis @ me.vertices[me.loops[li].vertex_index].co), np.array(ob.matrix_basis.to_3x3() @ me.corner_normals[li].vector)) for li in p.loop_indices] for p in me.polygons]}

bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
sc = bpy.context.scene
for o in list(bpy.data.objects):
    if o.type in ("MESH", "EMPTY"):
        bpy.data.objects.remove(o, do_unlink=True)
DEMI_TOUR = Matrix.Rotation(math.pi, 4, "Z")
res = {"pieces": {}}
for nom in PIECES:
    avant = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(E / f"{nom}.fbx"))
    neufs = [o for o in bpy.data.objects if o not in avant and o.type == "MESH"]
    if len(neufs) != 1:
        res["pieces"][nom] = {"erreur": f"{len(neufs)} maillages importés"}
        continue
    ob = neufs[0]
    ob.name = nom
    ob.matrix_world = DEMI_TOUR.inverted() @ ob.matrix_world  # annule la rotation de l'export
    bpy.context.view_layer.update()
    me = ob.data
    co = np.array([tuple(ob.matrix_world @ v.co) for v in me.vertices])
    fn = np.array([tuple((ob.matrix_world.to_3x3() @ p.normal).normalized()) for p in me.polygons])
    rf = ref[nom]
    # sommets : écart au plus proche sommet de la référence (l'ordre peut changer)
    from mathutils.kdtree import KDTree

    kd = KDTree(len(rf["co"]))
    for i, c in enumerate(rf["co"]):
        kd.insert(c, i)
    kd.balance()
    d = np.array([kd.find(c)[2] for c in co])
    # faces retournées : chaque face importée contre la face de référence au centre le plus proche
    cen = np.array([tuple(ob.matrix_world @ p.center) for p in me.polygons])
    kdf = KDTree(len(rf["fn"]))
    for i, c in enumerate(rf["centres"]):
        kdf.insert(c, i)
    kdf.balance()
    idx = np.array([kdf.find(c)[1] for c in cen])
    dots = np.einsum("ij,ij->i", fn, rf["fn"][idx])
    # normales de coin : angle médian / max entre la normale importée et la normale de référence du sommet le plus proche
    cn_imp = np.array([tuple((ob.matrix_world.to_3x3() @ c.vector).normalized()) for c in me.corner_normals])
    vi = np.array([me.loops[i].vertex_index for i in range(len(me.loops))])
    ref_vi = np.array([kd.find(co[v])[1] for v in vi])
    ref_cn_par_sommet = rf["cn"]
    ang_f = []  # coin par coin : même face (centre le plus proche), même position
    for i_, p_ in enumerate(me.polygons):
        for li_ in p_.loop_indices:
            pos_ = np.array(ob.matrix_world @ me.vertices[me.loops[li_].vertex_index].co)
            n_ = np.array((ob.matrix_world.to_3x3() @ me.corner_normals[li_].vector).normalized())
            pr_, nr_ = min(rf["fcn"][idx[i_]], key=lambda t: np.linalg.norm(t[0] - pos_))
            ang_f.append(float(np.degrees(np.arccos(np.clip(np.dot(n_, nr_ / np.linalg.norm(nr_)), -1, 1)))))
    ang = []
    for k, n in enumerate(cn_imp):
        cands = ref_cn_par_sommet.get(int(ref_vi[k]), [])
        if cands:
            ang.append(min(float(np.degrees(np.arccos(np.clip(np.dot(n, c / np.linalg.norm(c)), -1, 1)))) for c in cands))
    res["pieces"][nom] = {"triangles": len(me.polygons), "triangles_reference": rf["tri"],
                          "ecart_sommets_max": round(float(d.max()), 6), "faces_retournees": int((dots < 0).sum()),
                          "normales_coin_ecart_med_deg": round(float(np.median(ang)), 3),
                          "normales_coin_ecart_max_deg": round(float(np.max(ang)), 3),
                          "normales_coin_ecart_p999_deg": round(float(np.percentile(ang, 99.9)), 3),
                          "coins_plus_de_5_deg": int((np.array(ang) > 5).sum()),
                          "par_face_ecart_max_deg": round(max(ang_f), 3), "par_face_coins_plus_de_5_deg": int((np.array(ang_f) > 5).sum()),
                          "uv": [u.name for u in me.uv_layers]}
    print("RETOUR", nom, json.dumps(res["pieces"][nom]))
    # matière : les PNG du paquet seulement (l'œil : matières d'origine, cartes non cuites)
    cartes = info["pieces"][nom]["cartes"]
    if nom.startswith("Oeil"):
        mat = bpy.data.materials.get({"OeilGlobe": "OeilSclere", "OeilIris": "OeilIris", "OeilCornee": "OeilCornee"}[nom])
    else:
        mat = bpy.data.materials.new("Retour_" + nom)
        mat.use_nodes = True
        nt = mat.node_tree
        b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for s, entree, espace in (("Couleur", "Base Color", "sRGB"), ("Rugosite", "Roughness", "Non-Color"), ("Normales", None, "Non-Color")):
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.load(str(E / cartes[s]))
            t.image.colorspace_settings.name = espace
            if entree:
                nt.links.new(t.outputs["Color"], b.inputs[entree])
            else:
                nm = nt.nodes.new("ShaderNodeNormalMap")
                nm.uv_map = me.uv_layers[0].name
                nt.links.new(t.outputs["Color"], nm.inputs["Color"])
                nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    me.materials.clear()
    me.materials.append(mat)
res["pieces_importees"] = sum(1 for v in res["pieces"].values() if "erreur" not in v)
# rendu 3/4 : réglages et caméra de la scène de l'étape 2 (roblox2_rendu.py, vue « 34 »)
sc.render.engine = "CYCLES"
sc.cycles.samples = 96
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "ONEAPI"
    prefs.get_devices()
    for d_ in prefs.devices:
        d_.use = d_.type == "ONEAPI"
    sc.cycles.device = "GPU"
except Exception as e:  # noqa: BLE001
    print("CYCLES processeur", e)
sc.render.film_transparent = True
sc.render.filepath = str(D / "retour_34.png")
bpy.ops.render.render(write_still=True)
(R / "retour.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print("FIN", res["pieces_importees"])
