"""Aperçu et mesures des poses MIASMA sans Studio (#694, A2) : Blender sans interface, Workbench, caméra du jeu.

Usage (racine du worktree) :
  blender -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend \
    --python assets/concepts/couteau-miasma/anim/blender_poses.py -- <poses.json> <dossier_sortie>

Les coordonnées des poses sont l'espace caméra Roblox (X droite, Y haut, -Z devant) : on les prend telles quelles comme
coordonnées Blender, avec une caméra à l'origine sans rotation (elle regarde -Z, haut +Y), FOV vertical 90°, 1280x720.
Pour chaque pose : <nom>.png (rendu texturé, fond transparent) et <nom>_id.png (aplats : arme, œil, bras droit, bras
gauche), puis mesures.json (part d'écran couverte, œil visible, réticule, moitié haute).
"""

import json
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix

argv = sys.argv[sys.argv.index("--") + 1 :]
POSES, OUT = argv[0], argv[1]
os.makedirs(OUT, exist_ok=True)
W, H = 1280, 720
K = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))  # Blender (arme) → Roblox (arme)
EYE = {"OeilGlobe", "OeilIris", "OeilCornee"}
PUPIL = {"OeilIris", "OeilCornee"}
PIVOT_B = np.array([-0.066, -0.02, -1.365])
SKIN = (204 / 255, 142 / 255, 105 / 255, 1)
LEFT_SKIN = (184 / 255, 124 / 255, 92 / 255, 1)

scene = bpy.context.scene
weapon = [o for o in bpy.data.objects if o.type == "MESH"]
base = {o.name: o.matrix_world.copy() for o in weapon}


# Cette méthode permet de créer la caméra du jeu (origine, regard -Z, FOV vertical 90°) lorsqu'on prépare la scène.
def setup_camera():
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = np.radians(90)
    cam_data.clip_start = 0.05
    cam_data.clip_end = 500
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.resolution_x, scene.render.resolution_y = W, H
    scene.render.resolution_percentage = 100
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"


# Cette méthode permet de créer une pièce de bras (boîte unitaire mise à l'échelle) lorsqu'on rend une pose.
def arm_box(name, color):
    mesh = bpy.data.meshes.new(name)
    v = [(x, y, z) for x in (-0.5, 0.5) for y in (-0.5, 0.5) for z in (-0.5, 0.5)]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    mesh.from_pydata(v, [], f)
    mat = bpy.data.materials.new(name + "_mat")
    mat.diffuse_color = color
    mesh.materials.append(mat)
    o = bpy.data.objects.new(name, mesh)
    o.color = color
    scene.collection.objects.link(o)
    return o


# Cette méthode permet de poser l'arme, la pupille et les bras d'une pose lorsqu'on la rend.
def apply_pose(p, boxes):
    M = Matrix(p["M"])
    P = np.array(p["pupil"])
    Kn = np.array(K)[:3, :3]
    PB = Kn.T @ P @ Kn
    T = np.eye(4)
    T[:3, :3] = PB
    T[:3, 3] = PIVOT_B - PB @ PIVOT_B
    for o in weapon:
        local = base[o.name]
        if o.name in PUPIL:
            local = Matrix(T.tolist()) @ local
        o.matrix_world = M @ K @ local
    for side in ("Right", "Left"):
        for seg in ("upper", "lower"):
            o = boxes[side + seg]
            a = p["arms"].get(side)
            if a is None:
                o.hide_render = True
                continue
            o.hide_render = False
            F = Matrix(a[seg])
            S = Matrix.Diagonal((0.85, a[seg + "_len"], 0.85, 1))
            o.matrix_world = F @ S


# Cette méthode permet de régler le Workbench pour le rendu texturé (look) ou les aplats d'identification (id).
def shading(mode):
    d = scene.display
    sh = d.shading
    if mode == "look":
        d.render_aa = "8"
        sh.light = "STUDIO"
        sh.color_type = "TEXTURE"
        sh.show_cavity = False
        for o in weapon:
            o.hide_render = o.name == "OeilCornee"
    else:
        d.render_aa = "OFF"
        sh.light = "FLAT"
        sh.color_type = "OBJECT"
        for o in weapon:
            o.hide_render = False
            o.color = (1, 0, 0, 1) if o.name in EYE else (1, 1, 0, 1)


# Cette méthode permet de mesurer une image d'aplats (part d'écran, œil, réticule, moitié haute) lorsqu'une pose est rendue.
def measure(path):
    img = bpy.data.images.load(path)
    a = np.array(img.pixels[:]).reshape(H, W, 4)[::-1]
    bpy.data.images.remove(img)
    alpha = a[..., 3] > 0.5
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    eye = alpha & (r > 0.8) & (g < 0.2) & (b < 0.2)
    weap = alpha & (r > 0.8) & (g > 0.8) & (b < 0.2)
    yy, xx = np.mgrid[0:H, 0:W]
    centre = ((xx - W / 2) ** 2 + (yy - H / 2) ** 2) < (0.06 * H) ** 2
    mid = (np.abs(xx - W / 2) < 0.2 * W) & (np.abs(yy - H / 2) < 0.2 * H)
    res = {
        "couverture": float(alpha.mean()),
        "arme": float(weap.mean() + eye.mean()),
        "bras": float(alpha.mean() - weap.mean() - eye.mean()),
        "moitie_haute": float(alpha[: H // 2].mean()),
        "reticule": float(alpha[centre].mean()),
        "centre_40": float(alpha[mid].mean()),
        "oeil_px": int(eye.sum()),
    }
    if eye.sum():
        res["oeil_uv"] = [float(xx[eye].mean() / W), float(yy[eye].mean() / H)]
        # taille apparente de l'œil : hauteur de sa boîte à l'écran, en fraction de la hauteur d'écran
        res["oeil_h"] = float((yy[eye].max() - yy[eye].min() + 1) / H)
    return res


setup_camera()
boxes = {}
for side in ("Right", "Left"):
    for seg in ("upper", "lower"):
        boxes[side + seg] = arm_box(side + seg, SKIN if side == "Right" else LEFT_SKIN)
ids_color = {"Right": (0, 1, 0, 1), "Left": (0, 0, 1, 1)}
poses = json.load(open(POSES, encoding="utf-8"))
results = {}
cam_obj = scene.camera
for p in poses:
    apply_pose(p, boxes)
    cam_obj.matrix_world = Matrix(p["cam"]) if p.get("cam") else Matrix.Identity(4)
    cam_obj.data.angle = np.radians(40 if p.get("cam") else 90)
    shading("look")
    for k, o in boxes.items():
        o.color = SKIN if k.startswith("Right") else LEFT_SKIN
    scene.render.filepath = os.path.join(OUT, p["name"] + ".png")
    bpy.ops.render.render(write_still=True)
    shading("id")
    for k, o in boxes.items():
        o.color = ids_color["Right" if k.startswith("Right") else "Left"]
    idp = os.path.join(OUT, p["name"] + "_id.png")
    scene.render.filepath = idp
    bpy.ops.render.render(write_still=True)
    results[p["name"]] = measure(idp)
    print("MESURE", p["name"], json.dumps(results[p["name"]]))
json.dump(results, open(os.path.join(OUT, "mesures.json"), "w"), indent=1)
