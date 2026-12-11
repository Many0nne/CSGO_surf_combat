# Lame (#694), cassures, arrêt A : rendus en gris (Workbench) d'un niveau (cassures/<N>/miasma_jonction.blend) ou de
# la lame nue (J12) : arme entière au 3/4 (caméra de la scène), face, dos, profil de la lame entière, et deux gros
# plans de bord (bord gauche bas, entaille ; coin haut gauche et éclats du haut).
#   blender -b --factory-startup --python cassures_rendu.py -- <dossier> <A|B|nue>
#   → controle/cassures_<N>_<vue>.png
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, N = Path(ARGS[0]), ARGS[1]
f = ICI / "jonction" / "J12" / "miasma_jonction.blend" if N == "nue" else ICI / "cassures" / N / "miasma_jonction.blend"
bpy.ops.wm.open_mainfile(filepath=str(f))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
MODE = os.environ.get("CASSES_MODE", "wb")  # wb : gris ; co : couleur (Cycles, toutes les matières) ; masque
if MODE == "co":
    sc.render.engine = "CYCLES"
    sc.cycles.samples = int(os.environ.get("CASSES_ECH", "64"))
else:
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
    sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
if MODE == "masque":  # masque des matières : biseau poli en rouge, faces de cassure en vert, plat en bleu, reste noir
    sh.light, sh.color_type = "FLAT", "MATERIAL"
    sh.show_cavity, sh.show_shadows = False, False
    for m_ in bpy.data.materials:
        m_.diffuse_color = (0, 0, 0, 1)
    lame_ = sc.objects["Lame"]
    mats = {}
    for nom_, col_ in (("M_poli", (1, 0, 0, 1)), ("M_casse", (0, 1, 0, 1)), ("M_plat", (0, 0, 1, 1))):
        mats[nom_] = bpy.data.materials.new(nom_)
        mats[nom_].diffuse_color = col_
    n0 = len(lame_.data.materials)
    for nom_ in mats:
        lame_.data.materials.append(mats[nom_])
    casse_i = next((i for i, m_ in enumerate(lame_.data.materials) if m_ and m_.name.startswith("PierreCasse")), -1)
    for p_ in lame_.data.polygons:
        if p_.material_index == casse_i:
            p_.material_index = n0 + 1
        elif 0.2 < abs(p_.normal.y) < 0.993:
            p_.material_index = n0
        else:
            p_.material_index = n0 + 2
sc.render.film_transparent = True
SUF = "" if MODE == "wb" else f"_{MODE}"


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
        "face": lambda: ortho((0, 1, 0), (0, 0, 1), (-0.08, 0, -2.6), 6.6, 700, 1200),
        "dos": lambda: ortho((0, -1, 0), (0, 0, 1), (-0.08, 0, -2.6), 6.6, 700, 1200),
        "profil": lambda: ortho((-1, 0, 0), (0, 0, 1), (0, 0, -2.6), 6.6, 700, 1200),
        "gp1": lambda: ortho(Vector((-0.35, 1, 0.15)), (0, 0, 1), (-0.63, 0, -3.55), 0.9, 900, 900),
        "gp2": lambda: ortho(Vector((-0.35, 1, -0.25)), (0, 0, 1), (-1.25, 0, 0.15), 1.1, 900, 900),
        # reprise 1 : entaille (n° 8, 3/4 de face), groupe de petits éclats (n° 1 à 3), coin haut gauche
        "gpE": lambda: ortho(Vector((-0.45, -1, 0.2)), (0, 0, 1), (-0.63, 0, -3.55), 0.8, 900, 900),
        "gpF": lambda: ortho(Vector((-0.45, -1, 0.15)), (0, 0, 1), (-1.40, 0, -0.30), 0.6, 900, 900),
        "gpC": lambda: ortho(Vector((-0.4, -1, 0.35)), (0, 0, 1), (-1.15, 0, 0.45), 0.7, 900, 900)}
if len(ARGS) > 2:  # liste de vues demandée
    VUES = {k: v for k, v in VUES.items() if k in ARGS[2].split(",")}
for vue, place in VUES.items():
    if place is None:
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34
    else:
        place()
    sc.render.filepath = str(ICI / "controle" / f"cassures_{N}_{vue}{SUF}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", N, vue)
print("FIN")
