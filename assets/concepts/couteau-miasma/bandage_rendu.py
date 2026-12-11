# Manche (#694), bandage, arrêt A : rendus en gris (Workbench) de l'actuel (cassures/R2B) ou d'une variante
# (bandage/<V>) : manche de face, de dos, de profil, arme entière au 3/4 (caméra de la scène), gros plan du raccord
# bandage / veines de la jonction.
#   blender -b --factory-startup --python bandage_rendu.py -- <dossier> <actuel|A|B>
#   → controle/bandage_<V>_<vue>.png
import math
import os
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
MODE = os.environ.get("BANDAGE_MODE", "wb")  # wb : gris ; co : couleur (Cycles, toutes les matières) ; masque
if MODE == "co":
    sc.render.engine = "CYCLES"
    sc.cycles.samples = int(os.environ.get("BANDAGE_ECH", "64"))
else:
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
    sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
if MODE == "masque":  # plat du cuir rouge, tranches vert, pierre (PierreA) bleu, chair jaune, reste noir
    sh.light, sh.color_type = "FLAT", "MATERIAL"
    sh.show_cavity, sh.show_shadows = False, False
    mats = {}
    for nom_, col_ in (("M_noir", (0, 0, 0, 1)), ("M_cuir", (1, 0, 0, 1)), ("M_tranche", (0, 1, 0, 1)),
                       ("M_pierre", (0, 0, 1, 1)), ("M_chair", (1, 1, 0, 1))):
        mats[nom_] = bpy.data.materials.new(nom_)
        mats[nom_].diffuse_color = col_
    for ob_ in sc.objects:
        if ob_.type != "MESH":
            continue
        anciens = [m_.name if m_ else "" for m_ in ob_.data.materials]
        idx = [p_.material_index for p_ in ob_.data.polygons]
        tr_ = ob_.data.attributes.get("tranche")
        tr_ = [d_.value for d_ in tr_.data] if tr_ is not None and tr_.domain == "FACE" else None
        ob_.data.materials.clear()
        for nom_ in mats:
            ob_.data.materials.append(mats[nom_])
        for i_, p_ in enumerate(ob_.data.polygons):
            a_ = anciens[idx[i_]] if idx[i_] < len(anciens) else ""
            if ob_.name in ("Bande", "Poignee"):
                k_ = (2 if tr_[i_] > 0.75 else 0 if tr_[i_] > 0.25 else 1) if tr_ is not None else 1
            elif a_ == "PierreA":
                k_ = 3
            elif a_.startswith("Chair"):
                k_ = 4
            else:
                k_ = 0
            p_.material_index = k_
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


VUES = {"face": lambda: ortho((0, 1, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "dos": lambda: ortho((0, -1, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "profil": lambda: ortho((-1, 0, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
        "profilG": lambda: ortho((1, 0, 0.08), (0, 0, 1), (0, 0, 0.80), 1.75, 600, 1050),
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
    sc.render.filepath = str(ICI / "controle" / f"bandage_{V}_{vue}{SUF}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", V, vue)
print("FIN")
