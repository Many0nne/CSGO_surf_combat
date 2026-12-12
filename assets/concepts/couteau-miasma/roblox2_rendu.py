# Préparation Roblox (#694), étape 2 : rendus Cycles haut | bas avec cartes, même lumière (lumières de la scène) et mêmes
# cadrages, depuis roblox/miasma_roblox_cuit.blend ; plus un masque par matière haute (Workbench, couleur de matière à
# plat) pour les mesures de couleur.
#   blender -b --factory-startup --python roblox2_rendu.py -- <dossier> <couleur|masque> [vues]
#   → roblox/controle2/<H|B>_<vue>.png, roblox/controle2/M_<vue>.png
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, MODE = Path(ARGS[0]), ARGS[1]
R = ICI / "roblox"
D = R / "controle2"
D.mkdir(exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
sc.render.film_transparent = True
# couleurs des masques : une par matière haute (la cornée, transparente, ne compte pas)
MASQUE = {"PierreA": (1, 0, 0), "PierreCasse": (0, 1, 0), "Chair": (0, 0, 1), "ChairManche": (1, 1, 0), "CuirUse": (1, 0, 1),
          "PierreSombre": (0, 1, 1), "OeilSclere": (1, 1, 1), "OeilIris": (0.5, 0.5, 0.5)}
if MODE == "masque":
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "FLAT", "MATERIAL"
    sh.show_cavity, sh.show_shadows = False, False
    sc.view_settings.view_transform = "Standard"
    for m in bpy.data.materials:
        m.diffuse_color = (*MASQUE.get(m.name, (0, 0, 0)), 1)
    bpy.data.objects["OeilCornee_H"].hide_render = True
else:
    if os.environ.get("ROBLOX_SPEC"):  # diagnostic : réflexion des pierres hautes fixée (Roblox n'a pas ce réglage)
        for m in bpy.data.materials:
            if m.name.startswith("Pierre") and m.use_nodes:
                b_ = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
                s_ = b_.inputs["Specular IOR Level"]
                for lk in list(s_.links):
                    m.node_tree.links.remove(lk)
                s_.default_value = float(os.environ["ROBLOX_SPEC"])
    sc.render.engine = "CYCLES"
    sc.cycles.samples = int(os.environ.get("ROBLOX_ECH", "96"))
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "ONEAPI"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = d.type == "ONEAPI"
        sc.cycles.device = "GPU"
    except Exception as e:  # noqa: BLE001
        print("CYCLES processeur", e)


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


VUES = {"34": None,
        "face": lambda: ortho((0, 1, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 550, 1100),
        "dos": lambda: ortho((0, -1, 0), (0, 0, 1), (0, 0, -1.89), 8.0, 550, 1100),
        "oeil": lambda: ortho(Vector((-0.25, 1, 0.1)), (0, 0, 1), (-0.07, 0, -1.37), 1.3, 900, 900),
        "jonction": lambda: ortho(Vector((0.45, 1, -0.30)), (0, 0, 1), (0, 0, 0.02), 0.85, 900, 900),
        "jonction_dos": lambda: ortho(Vector((-0.45, -1, -0.30)), (0, 0, 1), (0, 0, 0.02), 0.85, 900, 900),
        "manche": lambda: ortho(Vector((0.6, 1, -0.12)), (0, 0, 1), (0, 0, 0.85), 1.35, 600, 900),
        "casse": lambda: ortho(Vector((0.3, 1, 0.2)), (0, 0, 1), (0.45, 0, -3.3), 1.6, 900, 900)}
if len(ARGS) > 2:
    VUES = {k: v for k, v in VUES.items() if k in ARGS[2].split(",")}
HAUT, BAS = bpy.data.collections["Haut"], bpy.data.collections["Bas"]
VERSIONS = (("M", HAUT, BAS),) if MODE == "masque" else (("H", HAUT, BAS), ("B", BAS, HAUT))
for vue, place in VUES.items():
    if place is None:
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34
    else:
        place()
    for ver, on, off in VERSIONS:
        on.hide_render, off.hide_render = False, True
        sc.render.filepath = str(D / f"{ver}_{vue}.png")
        bpy.ops.render.render(write_still=True)
        print("RENDU", ver, vue)
print("FIN")
