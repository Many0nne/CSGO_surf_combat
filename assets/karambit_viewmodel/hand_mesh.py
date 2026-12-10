"""Main gantée du karambit (#695, M1b) : poing en volumes arrondis, index, pouce et doigts articulés.

  blender -b --factory-startup --python assets/karambit_viewmodel/hand_mesh.py -- <sortie.json>

Tout est construit dans le repère du couteau au repos (Handle : X épaisseur, vers le bas de l'écran au repos ; Y dos de
la lame, vers l'arrière ; Z le long du manche, vers l'anneau), c'est-à-dire là où la main tient le couteau dans la prise
R8. Dos de la main = -X, doigts tendus = -Y, côté de l'index = +Z. Chaque volume est l'enveloppe convexe de quelques
points, arrondie comme les bras fins (biseau 0,10, cinq segments) ; les volumes d'une pièce se recouvrent sans être
fusionnés. Ombrage lisse (normales par coin, arêtes vives au-delà de 35°) : le dos de la main se lit d'un seul volume.

Pièces (repère d'origine entre parenthèses ; les doigts sont modélisés tendus le long de -Y) :
- `Main` (repère de la main) : dos bombé, paume, talon, coussinets des phalanges ;
- `Doigts` (base commune des trois doigts) et `DoigtsBout` (milieu) : premières phalanges, puis les deux suivantes,
  d'une seule charnière commune aux trois doigts ;
- `IndexBase` (base de l'index) et `IndexBout` (milieu) ;
- `Pouce` (base du pouce), modélisé le long de -Y, orienté par hand_rig.py entre replié et levé ;
- `Manchette` (repère de RightLowerArm : fixée à l'avant-bras).
Sortie : par pièce, triangles (positions) et normales par coin, plus les articulations.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else "hand.json"

# Avant-bras au repos dans le repère du couteau (chain_fit.Chain : bout de l'avant-bras, direction vers le coude, axes de
# la section).
FOREARM_END = Vector((0.309, -0.192, 0.157))
FOREARM_DIR = Vector((-0.090, 0.951, -0.296)).normalized()
FOREARM_AX = Vector((-0.043, 0.293, 0.955)).normalized()
FOREARM_AZ = Vector((-0.995, -0.099, -0.015)).normalized()
# Le bout de l'avant-bras est au manche et son axe passe 0,31 stud sous lui : paume vers le joueur, il traversait la
# paume. L'avant-bras visible est donc raccourci de FOREARM_CUT, et une manchette fixée à l'avant-bras couvre la coupe
# en entonnoir, 0,25 de long : étroite côté main (0,74, la section du poignet), elle s'évase jusqu'à 0,95 sur
# l'avant-bras de 0,85 (0,05 de débord par côté). Un poignet de main évasé jusqu'à la manchette faisait de son dos une
# dalle plus large que le poing (relecture S3a). Le pivot du poignet est au manche : le poignet se déplace de
# t·sin(angle) dans la manchette, d'où un poignet proche du pivot (t = 0,16).
WRIST_T, WRIST_HALF = 0.16, 0.36
CUFF_RANGE, CUFF_FRONT_HALF, CUFF_HALF = (0.08, 0.33), 0.37, 0.475
FOREARM_CUT, LOWER_PIECE = 0.24, 4.625
if os.environ.get("HAND_CUFF"):  # essais : "t0,demi0,t1,demi1,coupe" (manchette et coupe de l'avant-bras)
	_c = [float(v) for v in os.environ["HAND_CUFF"].split(",")]
	CUFF_RANGE, CUFF_FRONT_HALF, CUFF_HALF, FOREARM_CUT = (_c[0], _c[2]), _c[1], _c[3], _c[4]

INDEX_MCP = Vector((-0.22, -0.221, 0.735))  # base de l'index, à l'aplomb de l'anneau : le doigt replié traverse l'anneau
INDEX_BASE_LEN, INDEX_TIP_LEN = 0.32, 0.23
FIST_MCP, FIST_PIP = 90.0, 95.0  # flexions de l'index dans le poing fermé (degrés)
# l'anneau glisse le long de l'index quand il se tend : tendu, il tourne devant les doigts repliés, pas à travers eux
RING_SLIDE = 0.24
FINGERS_MCP = Vector((-0.25, -0.35, 0.0))  # base commune des trois autres doigts (axe le long du manche)
FINGERS_BASE_LEN, FINGERS_TIP_LEN = 0.32, 0.30
FINGERS_CLOSED = (90.0, 92.0)  # flexions base / milieu, poing fermé ; 0 / 0 = doigts tendus
FINGER_Z = ((0.20, 0.50), (-0.15, 0.17), (-0.50, -0.18))  # majeur, annulaire, auriculaire
THUMB_BASE = Vector((0.30, 0.04, 0.60))
THUMB_FOLDED = Vector((-0.02, -0.48, -0.30)).normalized()  # refermé sous les doigts, vers l'avant
THUMB_RAISED = Vector((-0.15, -0.35, 0.92)).normalized()  # levé (pose « pistolet » des tours autour de l'index)
THUMB_LEN = 0.50
BEVEL = {"width": 0.10, "segments": 5, "profile": 0.5}
SHARP_DEG = 35.0


def box_pts(x0, x1, y0, y1, z0, z1):
	"""Cette méthode permet de donner les huit coins d'une boîte alignée sur les axes."""
	return [Vector((x, y, z)) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]


def volumes():
	"""Cette méthode permet de lister les volumes de chaque pièce (listes de points dont on prend l'enveloppe convexe)."""
	c = FOREARM_END + FOREARM_DIR * WRIST_T
	wrist = [c + FOREARM_AX * sa * WRIST_HALF + FOREARM_AZ * sz * WRIST_HALF for sa in (-1, 1) for sz in (-1, 1)]
	# dos bombé d'un seul volume : trois sections en arc (rangée des phalanges, milieu du dos, poignet), plus haut au
	# milieu qu'aux bords, sans coin qui dépasse ; le bord de la paume côté auriculaire descend jusqu'à la racine de la
	# lame (le manche CGTrader va jusqu'à Z = -0,85 sous elle, et le gant de la réf. le couvre jusque-là)
	arch = []
	for y, top, side in ((-0.32, -0.36, -0.28), (-0.05, -0.37, -0.27)):
		arch += [Vector((side, y, -0.52)), Vector((top, y, -0.20)), Vector((top, y, 0.30)), Vector((side, y, 0.60))]
	bottom = box_pts(0.30, 0.30, -0.14, -0.14, -0.52, 0.60)
	heel = [Vector((x, y, -0.66)) for x in (-0.12, 0.21) for y in (-0.02, 0.30)]
	main = [wrist + arch + bottom + heel]
	for z0, z1 in FINGER_Z:  # coussinet de chaque phalange, sur le dos de la main (gant renforcé de la réf.)
		zc = (z0 + z1) / 2
		main.append(box_pts(-0.43, -0.30, -0.46, -0.20, zc - 0.125, zc + 0.125))
	main.append(box_pts(-0.40, -0.28, -0.34, -0.08, 0.62, 0.85))  # coussinet de la base de l'index
	fingers = [box_pts(-0.135, 0.135, -FINGERS_BASE_LEN, 0.08, z0 - FINGERS_MCP.z, z1 - FINGERS_MCP.z) for z0, z1 in FINGER_Z]
	fingers_tip = [box_pts(-0.13, 0.13, -FINGERS_TIP_LEN, 0.07, z0 - FINGERS_MCP.z + 0.01, z1 - FINGERS_MCP.z - 0.01) for z0, z1 in FINGER_Z]
	thumb = [box_pts(-0.12, 0.12, -THUMB_LEN, 0.06, -0.125, 0.125)]
	base = [box_pts(-0.115, 0.115, -INDEX_BASE_LEN, 0.07, -0.115, 0.115)]
	tip = [box_pts(-0.105, 0.105, -INDEX_TIP_LEN, 0.06, -0.105, 0.105)]
	# manchette, dans le repère de l'avant-bras (RightLowerArm : Y vers le coude, bout à -LOWER_PIECE/2)
	y0 = -LOWER_PIECE / 2
	cuff = [box_pts(-CUFF_FRONT_HALF, CUFF_FRONT_HALF, y0 + CUFF_RANGE[0], y0 + CUFF_RANGE[0], -CUFF_FRONT_HALF, CUFF_FRONT_HALF) + box_pts(-CUFF_HALF, CUFF_HALF, y0 + CUFF_RANGE[1], y0 + CUFF_RANGE[1], -CUFF_HALF, CUFF_HALF)]
	return {"Main": main, "Doigts": fingers, "DoigtsBout": fingers_tip, "IndexBase": base, "IndexBout": tip, "Pouce": thumb, "Manchette": cuff}


def hull_mesh(name, pts):
	"""Cette méthode permet de construire l'enveloppe convexe arrondie des points et d'en lire les triangles et les
	normales par coin (ombrage lisse, arêtes vives au-delà de SHARP_DEG)."""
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
	mod.width = BEVEL["width"]
	mod.segments = BEVEL["segments"]
	mod.profile = BEVEL["profile"]
	mod.limit_method = "ANGLE"
	mod.angle_limit = math.radians(25)
	dg = bpy.context.evaluated_depsgraph_get()
	baked = bpy.data.meshes.new_from_object(obj.evaluated_get(dg), depsgraph=dg)
	bpy.data.objects.remove(obj)
	baked.shade_smooth()
	baked.set_sharp_from_angle(angle=math.radians(SHARP_DEG))
	baked.calc_loop_triangles()
	tris, normals = [], []
	cn = baked.corner_normals
	for tri in baked.loop_triangles:
		tris.append([[round(c, 5) for c in baked.vertices[i].co] for i in tri.vertices])
		normals.append([[round(c, 4) for c in cn[li].vector] for li in tri.loops])
	return tris, normals


def main():
	"""Cette méthode permet de construire les pièces, et d'écrire leurs triangles, leurs normales et les articulations."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	out = {
		"joints": {
			"index_mcp": list(INDEX_MCP),
			"index_base_len": INDEX_BASE_LEN,
			"index_tip_len": INDEX_TIP_LEN,
			"fist_mcp": FIST_MCP,
			"fist_pip": FIST_PIP,
			"ring_slide": RING_SLIDE,
			"fingers_mcp": list(FINGERS_MCP),
			"fingers_base_len": FINGERS_BASE_LEN,
			"fingers_closed": list(FINGERS_CLOSED),
			"thumb_base": list(THUMB_BASE),
			"thumb_folded": list(THUMB_FOLDED),
			"thumb_raised": list(THUMB_RAISED),
		},
		"forearm_cut": FOREARM_CUT,
		"cuff": {"range": CUFF_RANGE, "front_half": CUFF_FRONT_HALF, "half": CUFF_HALF},
		"wrist": {"t": WRIST_T, "half": WRIST_HALF},
		"variants": {"B": {}},
		"normals": {"B": {}},
	}
	for piece, groups in volumes().items():
		tris, normals = [], []
		for j, pts in enumerate(groups):
			t, n = hull_mesh(f"{piece}_{j}", pts)
			tris += t
			normals += n
		out["variants"]["B"][piece] = tris
		out["normals"]["B"][piece] = normals
	print("B", {k: len(v) for k, v in out["variants"]["B"].items()})
	with open(OUT, "w", encoding="utf-8") as fh:
		json.dump(out, fh)
	print("ok", OUT)


main()
