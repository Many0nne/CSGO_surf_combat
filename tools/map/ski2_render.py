"""Rend le relevé des brushes de surf_ski_2 (tools/map/ski2_brushes.json) en images, pour le comparer aux captures de
la map d'origine sous le même angle (Workbench, quelques secondes par vue).

    blender -b --factory-startup --python tools/map/ski2_render.py -- tools/map/ski2_brushes.json <vues.json> <dossier>

vues.json : liste de vues, chacune
  {"name": "css_tour", "src_pos": [x, y, z], "src_ang": [tangage, lacet], "vfov": 73.74, "res": [1920, 1200]}
    pose relevée en jeu (cl_showpos, unités Source) ; vfov vertical en degrés (Source : 90° horizontal en 4:3 = 73,74°) ;
  {"name": "dessus", "ortho": "top", "res": [1200, 1200]}   vue de dessus orthographique de toute la boîte ;
  {"name": "vol", "look": [[x, y, z], [x, y, z]], "vfov": 50}  vue libre (position, point visé, repère du relevé).
Calques rendus : solides de l'arène (surf en bleu, sols clairs, murs gris), échelles, rampes tournantes, entités
solides ; pas les déclencheurs ni la boîte de ciel.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Euler, Vector

SURF = (0.36, 0.52, 0.77)
FLOOR = (0.73, 0.70, 0.65)
WALL = (0.55, 0.54, 0.52)
CEIL = (0.37, 0.36, 0.35)
TINY = (0.82, 0.28, 0.28)
LAYER_COLOR = {"ladder": (0.32, 0.77, 0.42), "rotating": (0.94, 0.77, 0.10), "entity": (0.48, 0.37, 0.82)}


# Cette méthode permet de passer un point du repère du relevé (studs Roblox, Y en haut) en Blender (Z en haut).
def bl(p):
    return Vector((p[0], -p[2], p[1]))


# Cette méthode permet de construire un objet maillé par catégorie de couleur, toutes les faces des brushes gardés.
def build(data):
    by_color = {}
    for b in data["brushes"]:
        if b["where"] != "arena" or b["role"] not in ("solid", "ladder", "rotating", "entity"):
            continue
        verts = b["verts"]
        lo = [min(p[t] for p in verts) for t in range(3)]
        hi = [max(p[t] for p in verts) for t in range(3)]
        tiny = b["role"] == "solid" and max(hi[t] - lo[t] for t in range(3)) < 3
        for fi, f in enumerate(b["faces"]):
            n = f["n"]
            if b["role"] != "solid":
                col = LAYER_COLOR[b["role"]]
            elif tiny:
                col = TINY
            elif fi in b["surf"]:
                col = SURF
            elif n[1] > 0.7:
                col = FLOOR
            elif n[1] < -0.7:
                col = CEIL
            else:
                col = WALL
            vs, fs = by_color.setdefault(col, ([], []))
            base = len(vs)
            vs += [bl(verts[i]) for i in f["v"]]
            fs.append(list(range(base, base + len(f["v"]))))
    for col, (vs, fs) in by_color.items():
        me = bpy.data.meshes.new("ski2")
        me.from_pydata(vs, [], fs)
        me.update()
        mat = bpy.data.materials.new("m")
        mat.diffuse_color = (*col, 1.0)
        me.materials.append(mat)
        ob = bpy.data.objects.new("ski2", me)
        bpy.context.scene.collection.objects.link(ob)


# Cette méthode permet de poser la caméra d'une vue (pose Source relevée en jeu, ou vue de dessus) et de rendre.
def shoot(data, v, outdir):
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new(v["name"])
    cam = bpy.data.objects.new(v["name"], cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    res = v.get("res", [1600, 1000])
    scene.render.resolution_x, scene.render.resolution_y = res
    if v.get("ortho") == "top":
        lo, hi = data["box"]["min"], data["box"]["max"]
        cam_data.type = "ORTHO"
        cam_data.ortho_scale = max(hi[0] - lo[0], hi[2] - lo[2]) * 1.02
        cam.location = bl([(lo[0] + hi[0]) / 2, hi[1] + 500, (lo[2] + hi[2]) / 2])
        cam.rotation_euler = Euler((0, 0, 0))
        cam_data.clip_end = 5000
    elif "look" in v:
        # vue libre dans le repère du relevé : position et point visé (studs)
        pos, target = Vector(bl(v["look"][0])), Vector(bl(v["look"][1]))
        cam.location = pos
        cam.rotation_euler = (target - pos).to_track_quat("-Z", "Y").to_euler()
        cam_data.sensor_fit = "VERTICAL"
        cam_data.angle = math.radians(v.get("vfov", 50))
        cam_data.clip_end = 8000
    else:
        s, shift = data["scale"], data["shift"]
        x, y, z = v["src_pos"]
        pos = [x * s - shift[0], z * s - shift[1], -y * s - shift[2]]
        pitch, yaw = (math.radians(a) for a in v["src_ang"])
        fwd_src = (math.cos(yaw) * math.cos(pitch), math.sin(yaw) * math.cos(pitch), -math.sin(pitch))
        fwd = Vector((fwd_src[0], -(-fwd_src[1]), fwd_src[2]))  # Source (x, y, z) → relevé (x, z, -y) → Blender (x, y, z)
        cam.location = bl(pos)
        cam.rotation_euler = fwd.to_track_quat("-Z", "Y").to_euler()
        cam_data.sensor_fit = "VERTICAL"
        cam_data.angle = math.radians(v.get("vfov", 73.74))
        cam_data.clip_start = 0.5
        cam_data.clip_end = 5000
    scene.render.filepath = os.path.join(outdir, v["name"] + ".png")
    bpy.ops.render.render(write_still=True)
    print("[rendu]", scene.render.filepath)


def main(src, views_path, outdir):
    outdir = os.path.abspath(outdir)
    os.makedirs(outdir, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_cavity = True
    scene.display.shading.show_object_outline = False
    scene.world = bpy.data.worlds.new("w")
    scene.display.shading.background_type = "VIEWPORT"
    scene.display.shading.background_color = (0.42, 0.62, 0.86)
    data = json.load(open(src, encoding="utf-8"))
    build(data)
    for v in json.load(open(views_path, encoding="utf-8")):
        shoot(data, v, outdir)


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1 :]
    main(a[0], a[1], a[2])
