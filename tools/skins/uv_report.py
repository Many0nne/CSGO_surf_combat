"""Mesure le dépliage UV du châssis de l'AWP et dessine ses îlots par zone (#624).

Pour chaque pièce (Stock, Handguard) : part de la carte et densité (px par unité, carte de 1024) de chaque zone, classée
par la normale de la face (flanc gauche -Y, flanc droit +Y, congés, dessus, dessous, tranches), et à part l'intérieur
des trous (pontet, trou de pouce). Écrit aussi <sortie>_<Pièce>.png : îlots colorés par zone, flanc gauche en orange.

Usage : blender -b assets/awp/AWP.blend --factory-startup --python tools/skins/uv_report.py -- <sortie> [Pièce,...]
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1 :]
OUT = argv[0]
PARTS = argv[1].split(",") if len(argv) > 1 else ["Stock", "Handguard"]
TEX = 1024
RES = 1024
COLORS = {
	"flanc_gauche": (1.0, 0.55, 0.1),
	"conge_gauche": (1.0, 0.8, 0.3),
	"flanc_droit": (0.2, 0.45, 1.0),
	"conge_droit": (0.45, 0.7, 1.0),
	"dessus": (0.3, 0.8, 0.3),
	"dessous": (0.5, 0.5, 0.5),
	"tranche": (0.65, 0.4, 0.65),
	"trous": (0.85, 0.2, 0.2),
}
# Trous du châssis en px photo (build_awp.py : GUARD_HOLE, THUMBHOLE) : boîtes, un peu élargies
HOLES = [((2715, 500), (2858, 592)), ((2962, 482), (3136, 622))]


# Cette méthode permet de convertir un point du modèle (x, z) en pixels de la photo de profil (inverse de build_awp.X, Z).
def to_px(x, z):
	return 2940 + (x - 1.42) / 0.002865, 355 - z / 0.002865


# Cette méthode permet de classer une face du châssis en zone visible (normale et position) lorsqu'on mesure le dépliage.
def classify(f):
	n = f.normal
	c = f.calc_center_median()
	px, py = to_px(c.x, c.z)
	in_hole = any(x0 < px < x1 and y0 < py < y1 for (x0, y0), (x1, y1) in HOLES)
	if n.y < -0.95:
		return "flanc_gauche"
	if n.y > 0.95:
		return "flanc_droit"
	if in_hole and abs(n.y) < 0.3:
		return "trous"
	if n.y < -0.3:
		return "conge_gauche"
	if n.y > 0.3:
		return "conge_droit"
	if n.z < -0.5:
		return "dessous"
	if n.z > 0.5:
		return "dessus"
	return "tranche"


# Cette méthode permet de colorier un triangle UV dans l'image (centres de texels dedans) lorsqu'on dessine le dépliage.
def fill(img, tri, col):
	p = np.array([(u * RES, (1 - v) * RES) for u, v in tri])
	x0, y0 = np.floor(p.min(0)).astype(int)
	x1, y1 = np.ceil(p.max(0)).astype(int)
	x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, RES - 1), min(y1, RES - 1)
	if x1 < x0 or y1 < y0:
		return
	ys, xs = np.mgrid[y0 : y1 + 1, x0 : x1 + 1] + 0.5
	(ax, ay), (bx, by), (cx, cy) = p
	den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
	if abs(den) < 1e-12:
		return
	l0 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / den
	l1 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / den
	inside = (l0 >= 0) & (l1 >= 0) & (1 - l0 - l1 >= 0)
	img[(ys[inside] - 0.5).astype(int), (xs[inside] - 0.5).astype(int)] = col


for name in PARTS:
	ob = bpy.data.objects[name]
	bm = bmesh.new()
	bm.from_mesh(ob.data)
	uv = bm.loops.layers.uv.active
	img = np.zeros((RES, RES, 3))
	tot = {}
	for f in bm.faces:
		k = classify(f)
		uvs = [lo[uv].uv.copy() for lo in f.loops]
		a = 0.0
		for i in range(1, len(uvs) - 1):
			e1, e2 = uvs[i] - uvs[0], uvs[i + 1] - uvs[0]
			a += abs(e1.x * e2.y - e1.y * e2.x) / 2
			fill(img, (uvs[0], uvs[i], uvs[i + 1]), COLORS[k])
		t = tot.setdefault(k, [0.0, 0.0])
		t[0] += f.calc_area()
		t[1] += a
	print(f"UV {name}")
	for k in COLORS:
		if k in tot:
			wa, a = tot[k]
			print(f"UV   {k:13s} aire monde {wa:.4f}  part de la carte {a * 100:5.2f} %  densite {math.sqrt(a * TEX * TEX / wa):4.0f} px/unite")
	print(f"UV   {'total':13s} part de la carte {sum(a for _, a in tot.values()) * 100:5.2f} %")
	bm.free()
	im = bpy.data.images.new(f"uv_{name}", RES, RES)
	rgba = np.concatenate([img[::-1], np.ones((RES, RES, 1))], 2)
	im.pixels[:] = rgba.ravel()
	im.filepath_raw = os.path.abspath(f"{OUT}_{name}.png")
	im.file_format = "PNG"
	im.save()
	print(f"UV image {im.filepath_raw}")
