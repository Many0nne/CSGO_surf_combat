# Jonction (#694), étape 2 reprise 9 : part de la ligne manche / lame cachée par les veines, par lancer de rayons
# depuis chaque caméra. La ligne : le bord bas du bandage, sur tout le tour du manche (échantillon tous les 0,5°), et
# le bord haut de la lame de part et d'autre du manche (X de 0,17 à 0,27, face avant et face arrière, tous les 0,004).
# Un point compte s'il regarde la caméra et n'est caché que par les veines (chair ou veines du manche) ou par rien ;
# il est « caché » si le premier objet touché avant lui est une veine. Rend aussi la vue en gris (Workbench) et écrit
# la position de chaque point dans l'image, pour la planche.
#   blender -b --factory-startup --python jonction9_couverture.py -- <dossier> <J8A|J9>
#   → controle/jonction9_<V>_couv_<vue>.png, jonction/<V>/couverture.json
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, NOMV = Path(ARGS[0]), ARGS[1]
bpy.ops.wm.open_mainfile(filepath=str(ICI / "jonction" / NOMV / "miasma_jonction.blend"))
sc = bpy.context.scene
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
sc.render.engine = "BLENDER_WORKBENCH"
sh = sc.display.shading
sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
sc.render.film_transparent = True
dg = bpy.context.evaluated_depsgraph_get()
HL = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))["haut_lame"]
ztop = lambda x: float(np.interp(x, HL["X"], HL["Z"]))
VEINES = ("Bourrelet", "VeinesManche")


# Cette méthode permet de construire l'arbre BVH d'un objet de la scène en coordonnées du monde.
def bvh(nom):
    ob = sc.objects[nom].evaluated_get(dg)
    me = ob.to_mesh()
    vs = [ob.matrix_world @ v.co for v in me.vertices]
    tris = [tuple(p.vertices) for p in me.polygons]
    t = BVHTree.FromPolygons(vs, tris)
    ob.to_mesh_clear()
    return t


B_BANDE, B_LAME = bvh("Bande"), bvh("Lame")
# ── échantillons de la ligne : (point, normale, segment, pas) ──
ech = []
for k in range(720):
    th = math.radians(k * 0.5)
    d = Vector((math.sin(th), -math.cos(th), 0))
    z = ztop(0.168 * math.sin(th)) + 0.004
    hit = B_BANDE.ray_cast(Vector((0, 0, z)) + d * 0.5, -d, 1.0)  # depuis l'extérieur : la surface visible du bandage
    if hit[0] is None:
        continue
    ech.append((hit[0] + d * 0.001, (d + Vector((0, 0, -0.3))).normalized(), "bandage", 0.168 * math.radians(0.5)))
for cote, sy in (("avant", -1), ("arriere", 1)):
    for sx in (-1, 1):
        for x in np.arange(0.17, 0.27, 0.004):
            xx = sx * float(x)
            o = Vector((xx, sy * 1.0, ztop(xx) - 0.004))
            hit = B_LAME.ray_cast(o, Vector((0, -sy, 0)), 2.0)
            if hit[0] is None:
                continue
            ech.append((hit[0] + Vector((0, sy * 0.001, 0)), Vector((0, sy, 0.3)).normalized(),
                        f"lame_{cote}_{'g' if sx < 0 else 'd'}", 0.004))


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
    if place is None:  # 3/4 de l'arme entière (caméra de la scène), rendu en double résolution pour la planche
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        sc.render.resolution_x, sc.render.resolution_y = res34[0] * 2, res34[1] * 2
    else:
        place()
    bpy.context.view_layer.update()
    mw = cam.matrix_world
    vise = (mw.to_3x3() @ Vector((0, 0, -1))).normalized()
    etats, pts_img = [], []
    for p, n, seg, pas in ech:
        if cam.data.type == "ORTHO":
            d = vise
            o = p - d * 30
        else:
            o = mw.translation.copy()
            d = (p - o).normalized()
        if n.dot(-d) < 0.1:  # le point tourne le dos à la caméra
            etats.append(None)
            continue
        dist = (p - o).length
        hit, loc, _, _, ob, _ = sc.ray_cast(dg, o, d, distance=dist + 0.01)
        if hit and (loc - o).length < dist - 0.004:
            etat = "cache" if ob.name in VEINES else None  # caché par le manche ou la lame lui-même : ne compte pas
        else:
            etat = "nu"
        etats.append(etat)
        if etat:
            c = world_to_camera_view(sc, cam, p)
            pts_img.append([round(c.x * sc.render.resolution_x, 1), round((1 - c.y) * sc.render.resolution_y, 1), etat])
    comptes = [e for e in etats if e]
    n_c = sum(e == "cache" for e in comptes)
    # plus long segment nu d'affilée (par segment de ligne, dans l'ordre des échantillons ; le bandage boucle)
    plus_long = 0.0
    for seg_nom in sorted(set(e[2] for e in ech)):
        idx = [i for i, e in enumerate(ech) if e[2] == seg_nom]
        suite = [etats[i] == "nu" for i in idx]
        if seg_nom == "bandage":
            suite = suite + suite  # tour complet
        run = 0
        for i_, nu in zip(idx + idx if seg_nom == "bandage" else idx, suite):
            run = run + 1 if nu else 0
            plus_long = max(plus_long, min(run, len(idx)) * ech[i_][3])
    res[vue] = {"points_comptes": len(comptes), "caches": n_c, "part_cachee": round(n_c / max(len(comptes), 1), 3),
                "plus_long_segment_nu": round(plus_long, 3), "res": [sc.render.resolution_x, sc.render.resolution_y],
                "points": pts_img}
    sc.render.filepath = str(ICI / "controle" / f"jonction9_{NOMV}_couv_{vue}.png")
    bpy.ops.render.render(write_still=True)
    print("COUVERTURE", NOMV, vue, res[vue]["part_cachee"], res[vue]["plus_long_segment_nu"], len(comptes))
(ICI / "jonction" / NOMV / "couverture.json").write_text(json.dumps(res), encoding="utf-8")
print("FIN")
