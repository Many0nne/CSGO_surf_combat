"""Débattement réel de la pupille de MIASMA (#694, A3), neutre recentré sur l'axe de la face.

Usage (racine du worktree) :
  blender -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend \
    --python assets/concepts/couteau-miasma/anim/oeil_debattement.py -- <dossier_sortie>

L'iris et la cornée tournent autour de PivotOeil. Neutre = rotation qui amène le regard modélisé (centroïde de l'iris
depuis le pivot, 33° hors de la face) sur la normale de la face (-Y Blender = +Z Roblox). Pour 8 directions et des
angles de 0 à 60°, vue de face orthographique en aplats (chair, globe, iris, cornée) :
  - « traversée » : pixels où l'iris ou la cornée apparaissent là où la chair était visible au neutre (la bosse passe
    devant la paupière) ;
  - « pupille visible » : le centre de la pupille est-il le premier point touché depuis la caméra ;
  - « iris visible » : part de l'iris encore visible, rapportée au neutre.
Écrit debattement.json et une planche des images de chaque direction à 0/20/30/40/50°.
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
# SANS_CORNEE=1 : cornée masquée (en jeu c'est du verre presque transparent) ; on ne mesure alors que l'iris
SANS_CORNEE = os.environ.get("SANS_CORNEE") == "1"
os.makedirs(OUT, exist_ok=True)
PIVOT = Vector((-0.066, -0.02, -1.365))
GAZE0 = Vector((-0.55, -0.834, 0.044)).normalized()
FACE = Vector((0, -1, 0))
COLORS = {"Chair": (1, 0, 0, 1), "OeilGlobe": (1, 1, 1, 1), "OeilIris": (0, 0, 1, 1), "OeilCornee": (0, 1, 0, 1)}
scene = bpy.context.scene
objs = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
base = {n: o.matrix_world.copy() for n, o in objs.items()}
R0 = GAZE0.rotation_difference(FACE)  # neutre recentré


# Cette méthode permet de préparer une caméra orthographique face à l'œil et le rendu en aplats lorsqu'on mesure.
def setup():
    cam_data = bpy.data.cameras.new("C")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.3
    cam = bpy.data.objects.new("C", cam_data)
    scene.collection.objects.link(cam)
    cam.location = PIVOT + FACE * 4
    cam.rotation_euler = (math.radians(90), 0, 0)  # regarde +Y, haut +Z : face à -Y
    scene.camera = cam
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = scene.render.resolution_y = 300
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    scene.display.render_aa = "OFF"
    scene.display.shading.light = "FLAT"
    scene.display.shading.color_type = "OBJECT"
    for n, o in objs.items():
        o.color = COLORS.get(n, (0.2, 0.2, 0.2, 1))
        if SANS_CORNEE and n == "OeilCornee":
            o.hide_render = True
    return cam


# Cette méthode permet de tourner l'iris et la cornée d'une rotation (quaternion, repère Blender) autour du pivot.
def rotate_pupil(q):
    T = Matrix.Translation(PIVOT) @ q.to_matrix().to_4x4() @ Matrix.Translation(-PIVOT)
    for n in ("OeilIris", "OeilCornee"):
        objs[n].matrix_world = T @ base[n]
    bpy.context.view_layer.update()


# Cette méthode permet de rendre la vue de face en aplats et de renvoyer l'image (H, W, 4) lorsqu'on compare deux poses.
def render(path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path)
    a = np.array(img.pixels[:]).reshape(300, 300, 4)[::-1]
    bpy.data.images.remove(img)
    return a


# Cette méthode permet de classer chaque pixel (0 vide, 1 chair, 2 globe, 3 iris, 4 cornée, 5 autre) d'un rendu en aplats.
def classify(a):
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3] > 0.5
    c = np.zeros(r.shape, int)
    c[al] = 5
    c[al & (r > 0.8) & (g < 0.2) & (b < 0.2)] = 1
    c[al & (r > 0.8) & (g > 0.8) & (b > 0.8)] = 2
    c[al & (r < 0.2) & (g < 0.2) & (b > 0.8)] = 3
    c[al & (r < 0.2) & (g > 0.8) & (b < 0.2)] = 4
    return c


# Cette méthode permet de dire si le centre de la pupille est visible depuis la caméra (premier objet touché = iris ou cornée).
def pupil_visible(q, cam):
    center = PIVOT + (q @ R0 @ GAZE0) * 0.37
    origin = center + FACE * 4  # caméra orthographique : rayon parallèle à l'axe
    hit, loc, _n, _i, obj, _m = scene.ray_cast(bpy.context.view_layer.depsgraph, origin, -FACE)
    return bool(hit and obj.name in ("OeilIris", "OeilCornee"))


cam = setup()
rotate_pupil(R0)
neutral = classify(render(os.path.join(OUT, "neutre.png")))
iris0 = int(((neutral == 3) | (neutral == 4)).sum())
results = {"neutre": {"iris_px": iris0}}
directions = {"droite": 0, "haut_droite": 45, "haut": 90, "haut_gauche": 135, "gauche": 180, "bas_gauche": 225,
              "bas": 270, "bas_droite": 315}
for name, phi in directions.items():
    rows = []
    for theta in range(0, 65, 5):
        axis = Vector((math.cos(math.radians(phi + 90)), 0, math.sin(math.radians(phi + 90))))
        q = Quaternion(axis, math.radians(theta))
        rotate_pupil(q @ R0)
        c = classify(render(os.path.join(OUT, f"{name}_{theta:02d}.png")))
        cross = int((((c == 3) | (c == 4)) & (neutral == 1)).sum())
        rows.append({"angle": theta, "traversee_px": cross, "iris_visible": round(((c == 3) | (c == 4)).sum() / iris0, 3),
                     "pupille_visible": pupil_visible(q, cam)})
    results[name] = rows
    print("DEB", name, [(r["angle"], r["traversee_px"], r["iris_visible"], r["pupille_visible"]) for r in rows])
rotate_pupil(R0)
json.dump(results, open(os.path.join(OUT, "debattement_iris.json" if SANS_CORNEE else "debattement.json"), "w"), indent=1)
