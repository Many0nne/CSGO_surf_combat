"""Main gantée du karambit (#695, M1) : poing fermé sur le manche, index articulé en deux segments.

  blender -b --factory-startup --python assets/karambit_viewmodel/hand_mesh.py -- <sortie.json> [planche.png]

Tout est construit dans le repère du couteau au repos (Handle : X épaisseur, vers le bas de l'écran au repos ; Y dos de
la lame, vers l'arrière ; Z le long du manche, vers l'anneau), c'est-à-dire là où la main tient le couteau dans la prise
R8. Dos de la main = -X, doigts tendus = -Y, côté de l'index = +Z. Chaque volume est l'enveloppe convexe de quelques
points, chanfreinée (variante A, anguleuse) ou arrondie (variante B, comme les bras fins) ; les volumes d'une pièce se
recouvrent sans être fusionnés.

Pièces : `Main` (dos, paume, trois doigts repliés, coussinets des phalanges, pouce), `IndexBase` (première phalange,
repère d'origine à l'articulation de la base, doigt tendu le long de -Y) et `IndexBout` (deux dernières phalanges,
origine à l'articulation du milieu), plus `Manchette` (manchette du gant, fixée à l'avant-bras, repère de
RightLowerArm). Sortie : triangles (positions) par variante et par pièce, plus les articulations.
"""

import json
import math
import sys

import bmesh
import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else "hand.json"
BOARD = ARGS[1] if len(ARGS) > 1 else None

# Avant-bras au repos dans le repère du couteau (chain_fit.Chain : bout de l'avant-bras, direction vers le coude, axes de
# la section) : la manchette de la main l'entoure.
FOREARM_END = Vector((0.309, -0.192, 0.157))
FOREARM_DIR = Vector((-0.090, 0.951, -0.296)).normalized()
FOREARM_AX = Vector((-0.043, 0.293, 0.955)).normalized()
FOREARM_AZ = Vector((-0.995, -0.099, -0.015)).normalized()
# Le bout de l'avant-bras est au manche et son axe passe 0,31 stud sous lui : paume vers le joueur, il traversait la
# paume. L'avant-bras visible est donc raccourci de FOREARM_CUT, et une manchette fixée à l'avant-bras (section 1,0)
# couvre la coupe ; le poignet de la main (section 0,78) s'y emboîte, avec du jeu pour les flexions du poignet (pivot au
# manche : le poignet de la main se déplace de 0,36·sin(angle) dans la manchette).
WRIST_T, WRIST_HALF = 0.36, 0.39
CUFF_RANGE, CUFF_HALF = (0.20, 0.52), 0.50
FOREARM_CUT, LOWER_PIECE = 0.25, 4.625

INDEX_MCP = Vector((-0.22, -0.221, 0.735))  # base de l'index, à l'aplomb de l'anneau : le doigt replié traverse l'anneau
INDEX_BASE_LEN, INDEX_TIP_LEN = 0.32, 0.23
FIST_MCP, FIST_PIP = 90.0, 95.0  # flexions de l'index dans le poing fermé (degrés)

VARIANTS = {
	"A": {"width": 0.025, "segments": 1, "profile": 0.5},  # chanfrein simple, faces planes, blocs nets
	"B": {"width": 0.10, "segments": 5, "profile": 0.5},  # arêtes arrondies (bras fins : 0,08 pour 0,85), plus douce
}


def box_pts(x0, x1, y0, y1, z0, z1):
	"""Cette méthode permet de donner les huit coins d'une boîte alignée sur les axes."""
	return [Vector((x, y, z)) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]


def volumes():
	"""Cette méthode permet de lister les volumes de chaque pièce (listes de points dont on prend l'enveloppe convexe)."""
	c = FOREARM_END + FOREARM_DIR * WRIST_T
	wrist = [c + FOREARM_AX * sa * WRIST_HALF + FOREARM_AZ * sz * WRIST_HALF for sa in (-1, 1) for sz in (-1, 1)]
	# dos et paume : du poignet (dans la manchette) jusque derrière les doigts, le dos monte vers les phalanges
	# le bord de la paume côté auriculaire descend en biseau jusqu'à la racine de la lame : le manche CGTrader va jusqu'à
	# Z = -0,85 sous elle (-0,6), et le gant de la réf. le couvre jusque-là
	heel = [Vector((x, y, -0.66)) for x in (-0.17, 0.21) for y in (-0.02, 0.30)]
	palm = wrist + box_pts(-0.30, 0.34, -0.10, -0.10, -0.52, 0.60) + [Vector((-0.31, -0.28, z)) for z in (-0.50, 0.58)] + heel
	main = [palm]
	# trois doigts repliés autour du manche (profil en C dans le plan XY, extrudé le long du manche), séparés d'un jour ;
	# ils couvrent le manche jusqu'au pied de la lame, comme le gant de la réf.
	profile = [(-0.31, -0.10), (-0.31, -0.36), (-0.17, -0.47), (0.18, -0.47), (0.33, -0.34), (0.33, -0.02)]
	for z0, z1, shrink in ((0.20, 0.50, 0.0), (-0.15, 0.17, 0.0), (-0.50, -0.18, 0.03)):
		pts = [Vector((x * (1 - shrink), y * (1 - shrink), z)) for x, y in profile for z in (z0, z1)]
		main.append(pts)
		zc = (z0 + z1) / 2  # coussinet de la phalange, sur le dos du doigt (gant renforcé de la réf.)
		main.append(box_pts(-0.41, -0.29, -0.40, -0.10, zc - 0.125, zc + 0.125))
	main.append(box_pts(-0.39, -0.27, -0.34, -0.06, 0.62, 0.85))  # coussinet de la base de l'index
	# pouce refermé sous les doigts, de la paume (côté index) vers l'avant
	main.append([Vector(p) + Vector(o) for p in ((0.34, 0.06, 0.60), (0.30, -0.44, 0.27)) for o in box_pts(-0.11, 0.11, -0.10, 0.10, -0.11, 0.11)])
	base = [box_pts(-0.115, 0.115, -INDEX_BASE_LEN, 0.07, -0.115, 0.115)]
	tip = [box_pts(-0.105, 0.105, -INDEX_TIP_LEN, 0.06, -0.105, 0.105)]
	# manchette, dans le repère de l'avant-bras (RightLowerArm : Y vers le coude, bout à -LOWER_PIECE/2)
	y0 = -LOWER_PIECE / 2
	cuff = [box_pts(-CUFF_HALF, CUFF_HALF, y0 + CUFF_RANGE[0], y0 + CUFF_RANGE[1], -CUFF_HALF, CUFF_HALF)]
	return {"Main": main, "IndexBase": base, "IndexBout": tip, "Manchette": cuff}


def hull_object(name, pts, bevel):
	"""Cette méthode permet de construire un objet Blender : enveloppe convexe des points, puis biseau appliqué."""
	bm = bmesh.new()
	for p in pts:
		bm.verts.new(p)
	bmesh.ops.convex_hull(bm, input=bm.verts)
	bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1), verts=bm.verts, edges=bm.edges)
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	bm.free()
	obj = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(obj)
	mod = obj.modifiers.new("biseau", "BEVEL")
	mod.width = bevel["width"]
	mod.segments = bevel["segments"]
	mod.profile = bevel["profile"]
	mod.limit_method = "ANGLE"
	mod.angle_limit = math.radians(25)
	mod.harden_normals = False
	return obj


def triangles(obj):
	"""Cette méthode permet de lire les triangles de l'objet évalué (biseau compris)."""
	dg = bpy.context.evaluated_depsgraph_get()
	ev = obj.evaluated_get(dg)
	mesh = ev.to_mesh()
	mesh.calc_loop_triangles()
	out = [[list(mesh.vertices[i].co) for i in tri.vertices] for tri in mesh.loop_triangles]
	ev.to_mesh_clear()
	return out


def board(path, variant_objs):
	"""Cette méthode permet de rendre une planche rapide (Workbench) des deux variantes, poing fermé, vue de trois quarts."""
	scene = bpy.context.scene
	try:
		scene.render.engine = "BLENDER_WORKBENCH"
	except TypeError:
		pass
	scene.render.resolution_x, scene.render.resolution_y = 1400, 700
	scene.display.shading.light = "STUDIO"
	scene.display.shading.color_type = "SINGLE"
	scene.display.shading.single_color = (0.8, 0.55, 0.42)
	scene.display.shading.show_cavity = True
	cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
	scene.collection.objects.link(cam)
	scene.camera = cam
	cam.data.type = "ORTHO"
	cam.data.ortho_scale = 3.6
	target = Vector((0.1, -0.1, 0.2))
	cam.location = target + Vector((-2.5, 2.0, 1.2))
	cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
	for k, objs in variant_objs.items():
		dx = Vector((0.0, 0.0, -0.9 if k == "A" else 0.9))
		for o in objs:
			o.location = o.location + dx
	scene.render.filepath = path
	bpy.ops.render.render(write_still=True)


def main():
	"""Cette méthode permet de construire les deux variantes, d'écrire leurs triangles et, au besoin, la planche."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	out = {
		"joints": {"index_mcp": list(INDEX_MCP), "index_base_len": INDEX_BASE_LEN, "index_tip_len": INDEX_TIP_LEN, "fist_mcp": FIST_MCP, "fist_pip": FIST_PIP},
		"forearm_cut": FOREARM_CUT,
		"cuff": {"range": CUFF_RANGE, "half": CUFF_HALF},
		"wrist": {"t": WRIST_T, "half": WRIST_HALF},
		"variants": {},
	}
	vols = volumes()
	shown = {}
	for key, bevel in VARIANTS.items():
		pieces = {}
		shown[key] = []
		for piece, groups in vols.items():
			tris = []
			for j, pts in enumerate(groups):
				obj = hull_object(f"{key}_{piece}_{j}", pts, bevel)
				tris += triangles(obj)
				if piece == "Main":
					shown[key].append(obj)
				else:
					bpy.data.objects.remove(obj)
			pieces[piece] = tris
		out["variants"][key] = pieces
		print(key, {k: len(v) for k, v in pieces.items()})
	with open(OUT, "w", encoding="utf-8") as fh:
		json.dump(out, fh)
	if BOARD:
		board(BOARD, shown)
	print("ok", OUT)


main()
