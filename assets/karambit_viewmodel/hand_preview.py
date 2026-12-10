"""Aperçu rapide (Workbench) de la main du karambit au FOV du jeu, sans Studio (#695, M1).

  blender -b --factory-startup --python assets/karambit_viewmodel/hand_preview.py -- <shots.json> <dossier_sortie> <cache_couteau.npz> [<dossier_cgtrader>]

La caméra Blender est posée à l'origine sans rotation : le repère caméra du jeu (X droite, Y haut, regard vers -Z) est
celui d'une caméra Blender, les CFrames du jeu s'appliquent donc telles quelles (FOV vertical 90°, 16:9). Le couteau est
le mesh CGTrader du viewmodel (pièces reconstruites par assets/karambit_knife/cgtrader_lod.py, ramenées au repère de la
Handle, ×1,3), mis en cache au premier lancement. shots.json : {"hand": <hand.json>, "variant": "A",
"shots": [{"name": ..., "parts": {"Knife"|"RightLowerArm"|"Main"|"IndexBase"|"IndexBout": [12 composantes]},
"view": [12 composantes, facultatif : caméra déplacée]}]}.
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix

ARGS = sys.argv[sys.argv.index("--") + 1 :]
SHOTS, OUT_DIR, CACHE = ARGS[0], ARGS[1], ARGS[2]
SRC = ARGS[3] if len(ARGS) > 3 else None
HERE = os.path.dirname(os.path.abspath(__file__))
STUD_PER_INCH, SCALE = 0.3125, 1.3
ARM_WIDTH, LOWER_PIECE = 0.85, 4.625
COLORS = {"Knife": (0.06, 0.06, 0.07, 1), "RightLowerArm": (0.62, 0.40, 0.30, 1), "hand": (0.80, 0.556, 0.41, 1)}


def knife_tris():
	"""Cette méthode permet de lire les triangles du couteau (repère de la Handle, studs ×1,3), et de les calculer puis
	les mettre en cache s'ils n'y sont pas."""
	if os.path.exists(CACHE):
		data = np.load(CACHE)
		return {k: data[k] for k in ("Blade", "Frame", "Handle")}
	sys.argv = [sys.argv[0], "--", SRC, os.path.dirname(CACHE)]
	ns = {"__name__": "cgtrader_lod", "__file__": os.path.join(os.path.dirname(HERE), "karambit_knife", "cgtrader_lod.py")}
	with open(ns["__file__"], encoding="utf-8") as fh:
		exec(compile(fh.read(), ns["__file__"], "exec"), ns)
	cam = bpy.data.objects.new("Cam0", bpy.data.cameras.new("Cam0"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	cg, _ = ns["NS"]["place_b"](cam)
	_, after = ns["build_pieces"](cg)
	lo, hi = ns["NS"]["world_bbox"]([after["Handle"]])
	origin = (lo + hi) / 2
	tris = {}
	for name in ("Blade", "Frame", "Handle"):
		ob = after[name]
		me = ob.data
		me.calc_loop_triangles()
		co = np.array([list((ob.matrix_world @ v.co - origin) * STUD_PER_INCH) for v in me.vertices])
		co = np.stack([co[:, 0], co[:, 2], -co[:, 1]], axis=1) * SCALE  # axes Roblox de la Handle
		idx = np.array([t.vertices[:] for t in me.loop_triangles])
		tris[name] = co[idx]
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	np.savez_compressed(CACHE, **tris)
	return tris


def handle_visible(objs, shown, handle_pts, cam_pos):
	"""Cette méthode permet de mesurer la part du manche que la main et l'avant-bras ne cachent pas : parmi les sommets du
	manche dans le cadre et tournés vers la caméra (non cachés par le couteau lui-même), part dont le rayon depuis la caméra
	ne touche ni la main ni l'avant-bras."""
	from mathutils import Vector
	from mathutils.bvhtree import BVHTree

	dg = bpy.context.evaluated_depsgraph_get()
	trees = []
	knife_tree = None
	for n in shown:
		ev = objs[n].evaluated_get(dg)
		me = ev.to_mesh()
		mw = objs[n].matrix_world
		tree = BVHTree.FromPolygons([mw @ v.co for v in me.vertices], [tuple(p.vertices) for p in me.polygons])  # repère monde
		ev.to_mesh_clear()
		if n == "Knife":
			knife_tree = tree
		else:
			trees.append(tree)
	cam = bpy.context.scene.camera
	inv = cam.matrix_world.inverted()
	seen = vis = 0
	for p in handle_pts:
		q = inv @ p
		if q.z > -0.1 or abs(q.x / -q.z) > 16 / 9 or abs(q.y / -q.z) > 1:
			continue
		d = p - cam_pos
		dist = d.length
		d.normalize()
		if knife_tree is not None and knife_tree.ray_cast(cam_pos, d, dist - 0.01)[0] is not None:
			continue  # face cachée du manche (le couteau se cache lui-même) : hors de la mesure
		seen += 1
		blocked = False
		for t in trees:
			hit = t.ray_cast(cam_pos, d, dist - 1e-3)
			if hit[0] is not None:
				blocked = True
				break
		vis += 0 if blocked else 1
	return (vis / seen) if seen else None, seen


def mesh_object(name, tris, color):
	"""Cette méthode permet de créer un objet depuis des triangles (repère local)."""
	tris = np.asarray(tris, dtype=float)
	verts = tris.reshape(-1, 3)
	faces = [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(tris))]
	me = bpy.data.meshes.new(name)
	me.from_pydata(verts.tolist(), [], faces)
	me.validate()
	ob = bpy.data.objects.new(name, me)
	ob.color = color
	bpy.context.scene.collection.objects.link(ob)
	return ob


def forearm_tris(cut):
	"""Cette méthode permet de donner l'avant-bras fin (section 0,85, repère de RightLowerArm) en triangles, raccourci
	de `cut` côté main (la manchette couvre la coupe)."""
	h = [ARM_WIDTH / 2, LOWER_PIECE / 2, ARM_WIDTH / 2]
	c = [[sx * h[0], (sy * h[1]) if sy > 0 else (-h[1] + cut), sz * h[2]] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
	quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
	return [[c[q[0]], c[q[1]], c[q[2]]] for q in quads] + [[c[q[0]], c[q[2]], c[q[3]]] for q in quads]


def cf(m):
	"""Cette méthode permet de convertir 12 composantes de CFrame en matrice Blender."""
	x, y, z, a, b, c, d, e, f, g, h, i = m
	return Matrix(((a, b, c, x), (d, e, f, y), (g, h, i, z), (0, 0, 0, 1)))


def main():
	"""Cette méthode permet de construire la scène (couteau, avant-bras, pièces de la main) et de rendre chaque vue."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	spec = json.load(open(SHOTS, encoding="utf-8"))
	hand_data = json.load(open(spec["hand"], encoding="utf-8"))
	hand = hand_data["variants"][spec["variant"]]
	scene = bpy.context.scene
	scene.render.engine = "BLENDER_WORKBENCH"
	scene.render.resolution_x, scene.render.resolution_y = 1280, 720
	scene.display.shading.light = "STUDIO"
	scene.display.shading.color_type = "OBJECT"
	scene.display.shading.show_cavity = False
	scene.display.shading.show_shadows = False
	scene.display.shading.background_type = "VIEWPORT"
	scene.display.shading.background_color = (0.8, 0.8, 0.81)
	ktris = knife_tris()
	handle_local = np.unique(ktris["Handle"].reshape(-1, 3).round(4), axis=0)[::4]
	objs = {"Knife": mesh_object("Knife", np.concatenate([ktris[k] for k in ("Blade", "Frame", "Handle")]), COLORS["Knife"]),"RightLowerArm": mesh_object("RightLowerArm", forearm_tris(hand_data.get("forearm_cut", 0.0)), COLORS["RightLowerArm"])}
	objs["RightLowerArmFull"] = mesh_object("RightLowerArmFull", forearm_tris(0.0), COLORS["RightLowerArm"])  # sans main (S2)
	for name in ("RightLowerArm", "RightLowerArmFull"):
		bev = objs[name].modifiers.new("biseau", "BEVEL")
		bev.width, bev.segments = 0.08, 3
	for name, tris in hand.items():
		objs[name] = mesh_object(name, tris, COLORS["hand"])
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	scene.collection.objects.link(cam)
	scene.camera = cam
	cam.data.sensor_fit = "VERTICAL"
	cam.data.angle_y = math.radians(90)
	cam.data.clip_start = 0.05
	from mathutils import Vector

	stats = {}
	for shot in spec["shots"]:
		cam.matrix_world = cf(shot["view"]) if "view" in shot else Matrix.Identity(4)
		for name, ob in objs.items():
			ob.hide_render = name not in shot["parts"]
			if name in shot["parts"]:
				ob.matrix_world = cf(shot["parts"][name])
		bpy.context.view_layer.update()
		km = cf(shot["parts"]["Knife"])
		pts = [km @ Vector(p) for p in handle_local]
		frac, seen = handle_visible(objs, [n for n in shot["parts"] if n in objs], pts, cam.matrix_world.translation)
		stats[shot["name"]] = {"handle_visible": frac, "handle_points_in_frame": seen}
		scene.render.filepath = os.path.join(OUT_DIR, shot["name"] + ".png")
		bpy.ops.render.render(write_still=True)
	with open(os.path.join(OUT_DIR, os.path.splitext(os.path.basename(SHOTS))[0] + "_stats.json"), "w", encoding="utf-8") as fh:
		json.dump(stats, fh, indent=1)
	print("ok", len(spec["shots"]), json.dumps(stats))


main()
