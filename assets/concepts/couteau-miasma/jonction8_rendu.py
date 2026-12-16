# Jonction (#694), étape 2 reprise 8 : rendus de la scène J8<V> (jonction8_scene.py), en couleur (Cycles, matière de la
# chair) ou en gris (Workbench) : de l'œil au manche de face, gros plan de face de la ramification, 3/4 arme entière,
# gros plan 3/4 de la jonction, dos, profil.
#   blender -b --factory-startup --python jonction8_rendu.py -- <dossier> <A|B> <co|wb> [vues]
# Vues : oeilmanche, ramif, 34, 34z, dos, profil. Sorties : controle/jonction8_<V>_<mode>_<vue>.png
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, VAR, MODE = Path(ARGS[0]), ARGS[1], ARGS[2]
NOMV = VAR if VAR.startswith("J") else f"J8{VAR}"  # « A » → J8A ; un nom complet (J9) tel quel
VUES = ARGS[3].split(",") if len(ARGS) > 3 else ["oeilmanche", "ramif", "34", "34z", "dos", "profil"]
bpy.ops.wm.open_mainfile(filepath=str(ICI / "jonction" / NOMV / "miasma_jonction.blend"))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
if MODE == "wb":
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "SINGLE"
    sh.single_color = (0.62, 0.60, 0.58)
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = True
else:
    sc.cycles.samples = 48
sc.render.film_transparent = True


# Cette méthode permet de placer une caméra orthographique (direction de visée, haut, centre, hauteur de cadre).
def ortho(vise, haut, centre, hauteur, rx=900, ry=1200):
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


for vue in VUES:
    sc.render.use_border = False
    if vue in ("34", "34z"):
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        f = 2.0 if vue == "34z" else 1.0
        sc.render.resolution_x, sc.render.resolution_y = round(res34[0] * f), round(res34[1] * f)
        if vue == "34z":  # gros plan : même caméra, cadre restreint à la jonction
            sc.render.use_border = True
            sc.render.use_crop_to_border = True
            sc.render.border_min_x, sc.render.border_max_x = 0.30, 0.70
            sc.render.border_min_y, sc.render.border_max_y = 0.48, 0.80
    elif vue == "oeilmanche":
        ortho((0, 1, 0), (0, 0, 1), (-0.03, 0, -0.62), 2.3)
    elif vue == "ramif":
        ortho((0, 1, 0), (0, 0, 1), (0.0, 0, 0.08), 1.0, 900, 900)
    elif vue == "pointe":  # départ du tube / des veines à la pointe haute de la paupière (v 0,45 à 0,85)
        ortho((0, 1, 0), (0, 0, 1), (-0.066, 0, -1.365 + 0.66), 0.55, 900, 900)
    elif vue == "dos":
        ortho((0, -1, 0), (0, 0, 1), (0.0, 0, 0.12), 1.0, 900, 900)
    elif vue == "gp_bande":  # gros plan d'une veine du bandage (reprise 11), vue radiale à θ −50°, Z 0,13
        th_ = math.radians(-50)
        ortho(Vector((-math.sin(th_), math.cos(th_), 0)), (0, 0, 1), (0.17 * math.sin(th_), -0.17 * math.cos(th_), 0.13),
              0.22, 800, 800)
    elif vue == "gp_bras":  # gros plan d'un bras latéral de l'œil, de face, à la même échelle
        ortho((0, 1, 0), (0, 0, 1), (-0.066 - 0.53, 0, -1.365 + 0.56), 0.22, 800, 800)
    elif vue == "profilg":  # de gauche (−X), un peu plongeant (reprise 9)
        ortho(Vector((math.cos(math.radians(15)), 0, -math.sin(math.radians(15)))), (0, 0, 1), (0, 0, 0.05), 1.2, 900, 900)
    elif vue == "profil":  # de droite (+X), un peu plongeant
        ortho(Vector((-math.cos(math.radians(15)), 0, -math.sin(math.radians(15)))), (0, 0, 1), (0, 0, 0.05), 1.2, 900, 900)
    sc.render.filepath = str(ICI / "controle" / f"jonction8_{VAR}_{MODE}_{vue}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", vue)
print("FIN")
