"""Fil de la lame de MIASMA (#694, A4) : quel bord est le plus arrondi (convexe), et image de contrôle.

Usage (racine du worktree) :
  blender -b --factory-startup assets/concepts/couteau-miasma/roblox/export/miasma_export.blend \
    --python assets/concepts/couteau-miasma/anim/fil_lame.py -- <dossier_sortie>

La lame est dans le plan X-Z de Blender (pointe vers -Z, face de l'œil vers -Y). Pour chaque tranche de hauteur, on
relève l'abscisse extrême de chaque bord (X min et X max). Pour chaque bord, on mesure l'écart à la corde qui joint
sa base à la pointe (flèche), hors de l'épaule près de la garde : le bord le plus bombé est le fil, l'autre le dos. Écrit
fil.json (bord, flèches, profils) et fil_de_la_lame.png (vue de face, fil en rouge, dos en bleu).
"""

import json
import math
import os
import sys

import bpy
import numpy as np

OUT = sys.argv[sys.argv.index("--") + 1]
os.makedirs(OUT, exist_ok=True)
scene = bpy.context.scene
lame = [bpy.data.objects[n] for n in ("LameFace", "LameDos", "LameBords")]
pts = np.array([o.matrix_world @ v.co for o in lame for v in o.data.vertices])
x, z = pts[:, 0], pts[:, 2]
zmin, zmax = z.min(), z.max()
bins = np.linspace(zmax - 0.05, zmin + 0.05, 60)


# Cette méthode permet de relever, pour chaque tranche de hauteur, l'abscisse extrême d'un bord lorsqu'on compare les deux bords.
def profile(side):
    out = []
    for i in range(len(bins) - 1):
        m = (z <= bins[i]) & (z > bins[i + 1])
        if m.sum():
            out.append(((bins[i] + bins[i + 1]) / 2, x[m].max() if side > 0 else x[m].min()))
    return np.array(out)


# Cette méthode permet de mesurer la flèche d'un bord (écart maximal à la corde base → pointe) et sa position, hors de
# l'épaule de la lame près de la garde (les 0,8 premiers studs : le coin d'épaule fausse la flèche, cf. A4).
def fleche(p):
    p = p[p[:, 0] <= p[0, 0] - 0.8]
    a, b = p[0], p[-1]
    d = b - a
    n = np.array([-d[1], d[0]]) / np.linalg.norm(d)
    dev = (p - a) @ n
    i = int(np.argmax(np.abs(dev)))
    return float(abs(dev[i])), float(p[i][0])


res = {}
for name, side in (("+X", 1), ("-X", -1)):
    p = profile(side)
    f, zf = fleche(p)
    res[name] = {"fleche": round(f, 3), "z_fleche": round(zf, 3), "profil": [[round(float(a), 3), round(float(b), 3)] for a, b in p]}
fil = max(res, key=lambda k: res[k]["fleche"])
res["fil"] = fil
res["dos"] = "-X" if fil == "+X" else "+X"
json.dump(res, open(os.path.join(OUT, "fil.json"), "w"), indent=1)
print("FIL", fil, {k: res[k]["fleche"] for k in ("+X", "-X")})

# image : vue de face orthographique, lame grise, bord du fil en rouge, bord du dos en bleu (bandes le long des profils)
cam_data = bpy.data.cameras.new("C")
cam_data.type = "ORTHO"
cam_data.ortho_scale = 8.5
cam = bpy.data.objects.new("C", cam_data)
scene.collection.objects.link(cam)
cam.location = (-0.1, -10, -2.0)
cam.rotation_euler = (math.radians(90), 0, 0)
scene.camera = cam
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x, scene.render.resolution_y = 1400, 900
scene.view_settings.view_transform = "Standard"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "TEXTURE"
world = bpy.data.worlds.new("W")
scene.world = world
world.color = (0.75, 0.78, 0.8)


# Cette méthode permet de tracer un bord comme une bande colorée devant la lame lorsqu'on fait l'image de contrôle
# (profil lissé sur 5 tranches : les crans de la pierre rendaient la bande illisible).
def ribbon(name, p, color):
    k = np.ones(5) / 5
    p = np.column_stack([p[2:-2, 0], np.convolve(p[:, 1], k, mode="valid")])
    verts, faces = [], []
    for i, (zz, xx) in enumerate(p):
        verts += [(xx - 0.06, -0.4, zz), (xx + 0.06, -0.4, zz)]
        if i:
            faces.append((2 * i - 2, 2 * i - 1, 2 * i + 1, 2 * i))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = color
    mesh.materials.append(mat)
    o = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(o)


ribbon("fil", np.array(res[fil]["profil"]), (1, 0.05, 0.05, 1))
ribbon("dos", np.array(res[res["dos"]]["profil"]), (0.1, 0.3, 1, 1))
scene.render.filepath = os.path.join(OUT, "fil_de_la_lame.png")
bpy.ops.render.render(write_still=True)
