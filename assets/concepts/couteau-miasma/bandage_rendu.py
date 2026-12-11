# Manche (#694), bandage, arrêt A : rendus en gris (Workbench) de l'actuel (cassures/R2B) ou d'une variante
# (bandage/<V>) : manche de face, de dos, de profil, arme entière au 3/4 (caméra de la scène), gros plan du raccord
# bandage / veines de la jonction.
#   blender -b --factory-startup --python bandage_rendu.py -- <dossier> <actuel|A|B>
#   → controle/bandage_<V>_<vue>.png
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, V = Path(ARGS[0]), ARGS[1]
f = ICI / "cassures" / "R2B" / "miasma_jonction.blend" if V == "actuel" else ICI / "bandage" / V / "miasma_jonction.blend"
bpy.ops.wm.open_mainfile(filepath=str(f))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
sc.render.engine = "BLENDER_WORKBENCH"
sh = sc.display.shading
sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
sc.render.film_transparent = True


# Cette méthode permet de placer une caméra orthographique (direction de visée, haut, centre, hauteur de cadre).
def ortho(vise, haut, centre, hauteur, rx=900, ry=900):
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = hauteur
    cam.location = Vector(centre) - Vector(vise).normalized() * 30
    q = Vector(vise).to_track_quat("-Z", "Y")
    cam.rotation_euler = q.to_euler()
    up_cam = q @ Vector((0, 1, 0))
    if up_cam.dot(Vector(haut)) < 0.99:
        ang = math.atan2(Vector(vise).normalized().dot(up_cam.cross(Vector(haut))), up_cam.dot(Vector(haut)))
        cam.rotation_euler.rotate_axis("Z", -ang)
    sc.render.resolution_x, sc.render.resolution_y = rx, ry


VUES = {"face": lambda: ortho((0, 1, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "dos": lambda: ortho((0, -1, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "profil": lambda: ortho((-1, 0, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "34": None,
        "34m": lambda: ortho(Vector((0.6, 1, -0.12)), (0, 0, 1), (0, 0, 0.90), 1.30, 700, 1050),
        "raccord": lambda: ortho(Vector((0.45, 1, -0.30)), (0, 0, 1), (0, 0, 0.40), 0.75, 900, 900)}
if len(ARGS) > 2:
    VUES = {k: v for k, v in VUES.items() if k in ARGS[2].split(",")}
for vue, place in VUES.items():
    if place is None:
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34
    else:
        place()
    sc.render.filepath = str(ICI / "controle" / f"bandage_{V}_{vue}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", V, vue)
print("FIN")
