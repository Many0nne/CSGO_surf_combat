# Jonction (#694), étape 2 reprise 10 : deux mesures à l'œil, par vue.
# 1. Silhouette : l'arme en noir sur blanc, de face et de dos, cadrée sur la jonction (controle/jonction10_<V>_sil_<vue>.png).
#    Le rayon de l'angle comblé (calculé ensuite par jonction10_planche_mesures.py) se lit sur ces images.
# 2. Part de support visible (bandage, poignée, lame) dans la bande de ±0,10 autour de la ligne manche / lame : un rayon
#    par pixel (pas de 4) depuis la caméra de chaque vue ; parmi les points touchés à moins de 0,10 de la ligne, part de
#    ceux qui ne sont pas une veine.
#   blender -b --factory-startup --python jonction10_mesures_vue.py -- <dossier> <J9|J10>  → jonction/<V>/vues.json
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, NOMV = Path(ARGS[0]), ARGS[1]
bpy.ops.wm.open_mainfile(filepath=str(ICI / "jonction" / NOMV / "miasma_jonction.blend"))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
dg = bpy.context.evaluated_depsgraph_get()
HL = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))["haut_lame"]
HX, HZ = np.array(HL["X"]), np.array(HL["Z"])
PG, PD = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
ztop = lambda x: float(np.polyval(PG, x) if x < HX[0] else np.polyval(PD, x) if x > HX[-1] else np.interp(x, HX, HZ))
VEINES = ("Bourrelet", "VeinesManche")
SUPPORTS = ("Bande", "Poignee", "Lame", "Pommeau")


# Cette méthode permet de construire l'arbre BVH d'un objet de la scène en coordonnées du monde.
def bvh(nom):
    ob = sc.objects[nom].evaluated_get(dg)
    me = ob.to_mesh()
    t = BVHTree.FromPolygons([ob.matrix_world @ v.co for v in me.vertices], [tuple(p.vertices) for p in me.polygons])
    ob.to_mesh_clear()
    return t


# ligne : bord bas du bandage (tour complet) et bord haut de la lame de 0,17 à 0,27 de chaque côté, face et dos
B_BANDE, B_LAME = bvh("Bande"), bvh("Lame")
ligne = []
for k in range(720):
    th = math.radians(k * 0.5)
    d = Vector((math.sin(th), -math.cos(th), 0))
    hit = B_BANDE.ray_cast(Vector((0, 0, ztop(0.168 * math.sin(th)) + 0.004)) + d * 0.5, -d, 1.0)
    if hit[0] is not None:
        ligne.append(hit[0])
for sy in (-1, 1):
    for x in list(np.arange(-0.27, -0.17, 0.004)) + list(np.arange(0.17, 0.27, 0.004)):
        hit = B_LAME.ray_cast(Vector((float(x), sy * 1.0, ztop(float(x)) - 0.004)), Vector((0, -sy, 0)), 2.0)
        if hit[0] is not None:
            ligne.append(hit[0])
kd = KDTree(len(ligne))
for i, p in enumerate(ligne):
    kd.insert(p, i)
kd.balance()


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


C15, S15 = math.cos(math.radians(15)), math.sin(math.radians(15))
VUES = {"face": lambda: ortho((0, 1, 0), (0, 0, 1), (0, 0, 0.06), 0.8),
        "34": None,
        "dos": lambda: ortho((0, -1, 0), (0, 0, 1), (0, 0, 0.06), 0.8),
        "profil_droit": lambda: ortho((-C15, 0, -S15), (0, 0, 1), (0, 0, 0.06), 0.8),
        "profil_gauche": lambda: ortho((C15, 0, -S15), (0, 0, 1), (0, 0, 0.06), 0.8)}
res = {}
for vue, place in VUES.items():
    if place is None:
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34
    else:
        place()
    bpy.context.view_layer.update()
    mw = cam.matrix_world
    fr = [mw @ v for v in cam.data.view_frame(scene=sc)]  # haut droit, bas droit, bas gauche, haut gauche
    rx, ry = sc.render.resolution_x, sc.render.resolution_y
    vise = (mw.to_3x3() @ Vector((0, 0, -1))).normalized()
    n_v, n_s = 0, 0
    pas = 4 if vue != "34" else 2
    for py in range(0, ry, pas):
        for px in range(0, rx, pas):
            fx, fy = (px + 0.5) / rx, (py + 0.5) / ry
            haut = fr[3].lerp(fr[0], fx)
            bas = fr[2].lerp(fr[1], fx)
            p_img = haut.lerp(bas, fy)
            if cam.data.type == "ORTHO":
                o, d = p_img - vise * 5, vise
            else:
                o, d = mw.translation.copy(), (p_img - mw.translation).normalized()
            hit, loc, _, _, ob, _ = sc.ray_cast(dg, o, d, distance=100)
            if not hit or kd.find(loc)[2] > 0.10:
                continue
            if ob.name in VEINES:
                n_v += 1
            elif ob.name in SUPPORTS:
                n_s += 1
    res[vue] = {"points_bande_10": n_v + n_s, "part_support_visible": round(n_s / max(n_v + n_s, 1), 3)}
    if vue in ("face", "dos"):  # silhouette noire sur blanc
        sc.render.engine = "BLENDER_WORKBENCH"
        sh = sc.display.shading
        sh.light, sh.color_type, sh.single_color = "FLAT", "SINGLE", (0, 0, 0)
        sh.show_cavity, sh.show_shadows = False, False
        sc.render.film_transparent = False
        sc.world.color = (1, 1, 1)
        sh.background_type = "WORLD"
        sc.render.filepath = str(ICI / "controle" / f"jonction10_{NOMV}_sil_{vue}.png")
        bpy.ops.render.render(write_still=True)
        # même silhouette sans les veines : le contour nu du manche et du bord de lame, pour la mesure de l'angle
        for n_ in VEINES:
            sc.objects[n_].hide_render = True
        sc.render.filepath = str(ICI / "controle" / f"jonction10_{NOMV}_silnu_{vue}.png")
        bpy.ops.render.render(write_still=True)
        for n_ in VEINES:
            sc.objects[n_].hide_render = False
        res[vue]["silhouette"] = {"centre": [0, 0.06], "echelle": 0.8, "res": [rx, ry], "vise": list(vise)}
    print("VUE", NOMV, vue, res[vue]["part_support_visible"], res[vue]["points_bande_10"])
(ICI / "jonction" / NOMV / "vues.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print("FIN")
