# Chair, étape 2 (#694), piste R : essai de l'outil « Dynamically Roots Growth (Modifer) » (Dennis Hafemann, BlenderKit,
# Royalty Free) sur un quadrant : départs sur le bord de la paupière, arrivées aux bouts des veines du plan.
#   blender -b --factory-startup --disable-autoexec --python chair_racines_test.py -- <dossier> <départs.json> <sortie.blend>
# Le fichier de l'outil est ouvert sans exécuter de script ; seul son groupe de nœuds est repris.
import json
import os
import sys

import bpy

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, PTS, SORTIE = ARGS[0], ARGS[1], ARGS[2]
E = os.environ.get
SRC = next(os.path.join(ICI, "chair", "racines_bk", f) for f in os.listdir(os.path.join(ICI, "chair", "racines_bk")) if f.endswith(".blend"))
bpy.ops.wm.read_factory_settings(use_empty=True)
with bpy.data.libraries.load(SRC, link=False) as (src, dst):
    dst.node_groups = [n for n in src.node_groups]
G = bpy.data.node_groups["Dynamically Roots Growth Modifier"]
d = json.load(open(PTS, encoding="utf-8"))
sc = bpy.context.scene


# Cette méthode permet de créer un objet maillage à partir de sommets (et de faces éventuelles), en coordonnées locales
# du plan de la face (x, z en studs, y = 0).
def maillage(nom, verts, faces=()):
    me = bpy.data.meshes.new(nom)
    me.from_pydata(verts, [], list(faces))
    ob = bpy.data.objects.new(nom, me)
    sc.collection.objects.link(ob)
    return ob


# surface : la face de la lame dans le quadrant, en grille fine (le modificateur pousse les racines le long d'elle)
g = d["grille"]
nx, nz = g["nx"], g["nz"]
vs = [(g["x0"] + i * g["pas"], 0.0, g["z0"] + j * g["pas"]) for j in range(nz) for i in range(nx)]
fs = [(j * nx + i, j * nx + i + 1, (j + 1) * nx + i + 1, (j + 1) * nx + i) for j in range(nz - 1) for i in range(nx - 1)]
surf = maillage("Surface", vs, fs)
# départs et arrivées en petits triangles (l'outil échantillonne des sommets de maillage)
tri = lambda pts: ([(x + dx, 0.0, z + dz) for x, z in pts for dx, dz in ((0, 0), (0.004, 0), (0, 0.004))],
                   [(3 * k, 3 * k + 1, 3 * k + 2) for k in range(len(pts))])
de = maillage("Departs", *tri(d["departs"]))
ar = maillage("Arrivees", *tri(d["arrivees"]))
md = surf.modifiers.new("Racines", "NODES")
md.node_group = G
reglages = {}
for it in G.interface.items_tree:
    if getattr(it, "in_out", None) != "INPUT" or it.socket_type == "NodeSocketGeometry":
        continue
    reglages[it.name] = it.identifier
pi = md.properties.inputs  # Blender 5 : entrées du modificateur par identifiant de socket, attribut .value
vals = json.loads(E("RAC_VALS", "{}"))
for nom, v in {"From Custom Object": de, "To Custom Object": ar, "Show Main Object": False, **vals}.items():
    if nom in reglages:
        try:
            getattr(pi, reglages[nom]).value = v
        except Exception as e:
            print("REGLAGE", nom, e)
for nom, ident in reglages.items():
    s_ = getattr(pi, ident, None)
    if s_ is not None:
        v = s_.value
        extra = ""
        if s_.bl_rna.properties["value"].type == "ENUM":
            extra = " choix=" + str([i.identifier for i in s_.bl_rna.properties["value"].enum_items])
        print("  ", nom, "=", v.name if hasattr(v, "name") else (tuple(v) if hasattr(v, "__len__") and not isinstance(v, str) else v), extra)
dg = bpy.context.evaluated_depsgraph_get()
ev = surf.evaluated_get(dg)
me = bpy.data.meshes.new_from_object(ev)
print("RESULTAT sommets", len(me.vertices), "faces", len(me.polygons))
res = bpy.data.objects.new("RacinesR", me)
sc.collection.objects.link(res)
for o in (surf, de, ar):
    bpy.data.objects.remove(o, do_unlink=True)
# vue de face orthographique (Workbench) pour juger le tracé
from mathutils import Vector  # noqa: E402

cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
sc.collection.objects.link(cam)
cam.data.type, cam.data.ortho_scale = "ORTHO", float(E("RAC_ORTHO", "2.6"))
cx, cz = (float(v) for v in E("RAC_CENTRE", "0.6,-1.0").split(","))
cam.location = (cx, -5, cz)
cam.rotation_euler = (1.5708, 0, 0)
sc.camera = cam
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "STUDIO"
sc.display.shading.color_type = "SINGLE"
sc.display.shading.single_color = (0.55, 0.12, 0.14)
sc.render.resolution_x = sc.render.resolution_y = 700
sc.render.filepath = SORTIE.replace(".blend", ".png")
bpy.ops.render.render(write_still=True)
bpy.ops.wm.save_as_mainfile(filepath=SORTIE)
print("ECRIT", SORTIE)
