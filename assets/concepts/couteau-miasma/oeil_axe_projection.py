# Cette méthode permet de projeter, dans la caméra 3/4 de matiere_blender.py (750 × 1000), l'axe du manche (Y = 0) et le
# centre de l'œil (sur la face, Y = −0,1), lorsqu'on veut savoir où la pupille « regard caméra » tombe par rapport à l'axe.
# blender -b --factory-startup --python oeil_axe_projection.py -- <dossier> [x_oeil]
import json
import math
import sys
from pathlib import Path

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1])
args = sys.argv[sys.argv.index("--") + 2:]
M = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
oc = M["empties"]["OeilCentre"]["loc"]
xs = [float(a) for a in args] or [oc[0]]
sc = bpy.context.scene
sc.render.resolution_x, sc.render.resolution_y = 750, 1000
cd = bpy.data.cameras.new("C")
cam = bpy.data.objects.new("C", cd)
sc.collection.objects.link(cam)
sc.camera = cam
cible = Vector((0.0, 0.0, -1.2))
y_, p_ = math.radians(33.4), math.radians(3.0)
cpos = cible + Vector((-math.sin(y_) * math.cos(p_), -math.cos(y_) * math.cos(p_), math.sin(p_))) * 40
cam.location = cpos
cam.rotation_euler = (cible - cpos).to_track_quat("-Z", "Y").to_euler()
cd.type, cd.lens = "PERSP", 180
bpy.context.view_layer.update()


# Cette méthode permet de donner la position en pixels (x, y depuis le haut) d'un point du monde dans le rendu 3/4.
def px(p):
    v = world_to_camera_view(sc, cam, Vector(p))
    return v.x * 750, (1 - v.y) * 1000


a1, a2 = px((0, 0, 1.40)), px((0, 0, 0.10))
res = {"axe_haut": a1, "axe_bas": a2}
for x in xs:
    e = px((x, oc[1], oc[2]))
    # x de l'axe prolongé à la hauteur de l'œil
    t = (e[1] - a1[1]) / (a2[1] - a1[1])
    xa = a1[0] + t * (a2[0] - a1[0])
    # échelle locale : px par stud le long de l'horizontale de l'écran à la hauteur de l'œil
    e2 = px((x + 0.1, oc[1], oc[2]))
    k = math.hypot(e2[0] - e[0], e2[1] - e[1]) / 0.1 / math.cos(y_)
    res[f"oeil_x{x:+.4f}"] = {"px": e, "axe_px": xa, "ecart_px": e[0] - xa, "px_par_stud_ecran": k,
                             "ecart_stud_ecran": (e[0] - xa) / k}
print("AXE34", json.dumps(res))
