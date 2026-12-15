# Préparation Roblox (#694), étape 1 : rendus Workbench de la version haute (collection Haut) et basse (Bas) de
# roblox/miasma_roblox.blend, aux mêmes cadrages : gris (lumière studio, cavités) et masque (silhouette blanche à plat).
#   blender -b --factory-startup --python roblox1_rendu.py -- <dossier> <gris|masque> [vues]
#   → roblox/controle/<H|B>_<vue>_<mode>.png
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, MODE = Path(ARGS[0]), ARGS[1]
R = ICI / "roblox"
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox.blend"))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
sc.render.engine = "BLENDER_WORKBENCH"
sh = sc.display.shading
if MODE == "masque":
    sh.light, sh.color_type, sh.single_color = "FLAT", "SINGLE", (1, 1, 1)
    sh.show_cavity, sh.show_shadows = False, False
    sc.view_settings.view_transform = "Standard"
else:
    sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
    sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
sc.render.film_transparent = True
for ob in sc.objects:  # rien d'autre que l'arme dans les masques (empties et lumières ne se rendent pas en Workbench)
    pass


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


# arme entière : 7,75 de haut (Z -5,76 à 1,98) ; cadres ortho en hauteur, 1 px = hauteur / ry
VUES = {"face": lambda: ortho((0, 1, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 1100, 2200),
        "dos": lambda: ortho((0, -1, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 1100, 2200),
        "profil": lambda: ortho((-1, 0, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 1100, 2200),
        "profilG": lambda: ortho((1, 0, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 1100, 2200),
        "34": None,
        "jonction": lambda: ortho(Vector((0.45, 1, -0.30)), (0, 0, 1), (0, 0, 0.02), 0.85, 1000, 1000),
        "jonction_dos": lambda: ortho(Vector((-0.45, -1, -0.30)), (0, 0, 1), (0, 0, 0.02), 0.85, 1000, 1000),
        "jonction_profil": lambda: ortho(Vector((-1, 0.25, -0.2)), (0, 0, 1), (0, 0, 0.02), 0.85, 1000, 1000),
        "manche": lambda: ortho(Vector((0.6, 1, -0.12)), (0, 0, 1), (0, 0, 0.85), 1.35, 800, 1200),
        "oeil": lambda: ortho(Vector((-0.25, 1, 0.1)), (0, 0, 1), (-0.07, 0, -1.37), 1.3, 1000, 1000),
        "casse": lambda: ortho(Vector((0.3, 1, 0.2)), (0, 0, 1), (0.45, 0, -3.3), 1.6, 1000, 1000)}
if len(ARGS) > 2:
    VUES = {k: v for k, v in VUES.items() if k in ARGS[2].split(",")}
HAUT, BAS = bpy.data.collections["Haut"], bpy.data.collections["Bas"]
for vue, place in VUES.items():
    if place is None:
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34[0] * 2, res34[1] * 2
    else:
        place()
    for ver, coll_on, coll_off in (("H", HAUT, BAS), ("B", BAS, HAUT)):
        coll_on.hide_render, coll_off.hide_render = False, True
        sc.render.filepath = str(R / "controle" / f"{ver}_{vue}_{MODE}.png")
        bpy.ops.render.render(write_still=True)
    print("RENDU", vue, MODE, sc.render.resolution_x, sc.render.resolution_y,
          cam.data.ortho_scale if cam.data.type == "ORTHO" else "persp")
print("FIN")
