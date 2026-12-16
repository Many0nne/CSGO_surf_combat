# Cette méthode permet de rendre l'arme entière en vue de face orthographique (Workbench, textures), avec l'œil d'une
# variante posé, et d'écrire la position en pixels du centre de la pupille au repos, lorsqu'on contrôle l'axe du manche.
# blender -b --factory-startup --python oeil3_axe_rendu.py -- <dossier> <oeil_V.blend> <sortie.png>
import json
import sys
from pathlib import Path

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1])
OEIL, SORTIE = sys.argv[sys.argv.index("--") + 2:][:2]
M = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
bpy.ops.wm.open_mainfile(filepath=str(ICI / "miasma_forme.blend"))
sc = bpy.context.scene
for o in [o for o in sc.objects if o.name == "OeilFantome" or o.name.startswith("EchelleR15")]:
    bpy.data.objects.remove(o)
with bpy.data.libraries.load(OEIL, link=False) as (src, dst):
    dst.objects = ["OeilGlobe", "OeilIris", "OeilCornee"]
for o in dst.objects:
    sc.collection.objects.link(o)
bpy.context.view_layer.update()
iris = sc.objects["OeilIris"]
c = iris.matrix_world.translation.copy()
z_top, z_bas = M["info"]["Z_top"], M["info"]["Z_bas"]
RX, RY = 640, 1200
sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = RX, RY, 100
cd = bpy.data.cameras.new("Face")
cam = bpy.data.objects.new("Face", cd)
sc.collection.objects.link(cam)
sc.camera = cam
cd.type = "ORTHO"
cd.ortho_scale = (z_top - z_bas) * 1.06
cam.location = Vector((0.0, -20.0, (z_top + z_bas) / 2))
cam.rotation_euler = (1.5707963, 0, 0)  # regarde +Y : face de l'œil (−Y) vers la caméra
bpy.context.view_layer.update()
# Cycles court (l'iris est une calotte à texture RVBA, que Workbench montre blanche), lampe de face et monde gris
sc.render.engine = "CYCLES"
sc.cycles.samples = 16
sc.cycles.device = "CPU"
sc.world = bpy.data.worlds.new("FondAxe")
sc.world.use_nodes = True
next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs["Strength"].default_value = 0.6
for o in [o for o in sc.objects if o.type == "LIGHT"]:
    bpy.data.objects.remove(o)
ld = bpy.data.lights.new("Face", "SUN")
ld.energy = 3.0
lo = bpy.data.objects.new("Face", ld)
sc.collection.objects.link(lo)
lo.rotation_euler = (1.35, 0, -0.35)
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.render.filepath = SORTIE
bpy.ops.render.render(write_still=True)


# Cette méthode permet de donner la position en pixels (depuis le haut) d'un point du monde dans le rendu de face.
def px(p):
    v = world_to_camera_view(sc, cam, Vector(p))
    return round(v.x * RX, 2), round((1 - v.y) * RY, 2)


pupille = c + iris.matrix_world.to_3x3() @ Vector((0, 0, 0.37))
print("AXEFACE", json.dumps({"pupille_px": px(pupille), "pupille_monde": list(pupille), "axe_haut_px": px((0, 0, 1.4)),
                             "axe_bas_px": px((0, 0, 0.1)), "px_par_stud": RY / cd.ortho_scale}))
