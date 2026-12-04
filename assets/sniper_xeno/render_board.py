"""Vues de planche du sniper « créature » (#658), Workbench (quelques secondes), avec les bras fins posés.

  blender -b <Xeno.blend> --factory-startup --python assets/sniper_xeno/render_board.py -- <dossier> <préfixe> [vues]

vues (séparées par des virgules, défaut : toutes) : gauche, droite, avant34, arriere34, tete, queue, 1p, 1p_repos.
1p = vue du joueur : caméra du viewmodel (pose de construction de poses.json), FOV vertical 90°, 16:9 ; 1p_repos =
même chose en pose « Repos » (la queue et le dard, accrochés à l'avant-bras droit en jeu, le suivent). Les bras fins
(blocs arrondis comme tools/anim/thin_arms_mesh.py) sont posés d'après poses.json ; hors 1p, seuls les avant-bras.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import xeno_geo as g  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ARGS = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
OUT_DIR, PREFIX = ARGS[0], ARGS[1] if len(ARGS) > 1 else "xeno"
VIEWS = ARGS[2].split(",") if len(ARGS) > 2 else ["gauche", "droite", "avant34", "arriere34", "tete", "queue", "1p", "1p_repos"]

POSES = json.load(open(os.path.join(HERE, "poses.json"), encoding="utf-8"))
BUILD_POSE = next(name for name, p in POSES.items() if p.get("buildPose"))
ON_FOREARM = ("Tail", "Stinger")  # pièces accrochées à l'avant-bras droit en jeu (parts.json)
ARM_W = 0.85
ARM_SIZES = {"LowerArm": 3.325, "UpperArm": 1.925}
SKIN = (204 / 255, 142 / 255, 105 / 255)


def add_arms(pose):
	"""Cette méthode permet de poser les bras fins d'une pose dans le repère de l'arme et de renvoyer leurs objets,
	pour les masquer selon la vue."""
	mat = g.material("Skin", tuple(c ** 2.2 for c in SKIN), roughness=0.6)
	parts = POSES[pose]["parts"]
	gun = g.cframe(parts["Joint"])
	objs = []
	for side in ("Right", "Left"):
		for seg, length in ARM_SIZES.items():
			rot, pos = g.relative(gun, g.cframe(parts[side + seg]))
			obj = g.rounded_block(f"_{pose}{side}{seg}", (ARM_W, ARM_W, length), 0.08, material_=mat)
			obj.matrix_world = g.to_blender_matrix(rot, pos)
			objs.append(obj)
	return objs


def forearm_follow(pose):
	"""Cette méthode permet de donner la matrice Blender qui amène les pièces accrochées à l'avant-bras droit de la pose
	de construction à la pose demandée (repère de l'arme) : (arme⁻¹·avant-bras)_pose · (arme⁻¹·avant-bras)_construction⁻¹."""
	mats = []
	for name in (pose, BUILD_POSE):
		parts = POSES[name]["parts"]
		rot, pos = g.relative(g.cframe(parts["Joint"]), g.cframe(parts["RightLowerArm"]))
		mats.append(g.to_blender_matrix(rot, pos))
	return mats[0] @ mats[1].inverted()


def camera_1p(cam, pose):
	"""Cette méthode permet de placer la caméra Blender sur la caméra du joueur d'une pose (repère de l'arme) : axes de
	caméra Roblox (droite, haut, arrière) convertis en Blender, colonnes de la matrice monde."""
	gun = g.cframe(POSES[pose]["parts"]["Joint"])
	rot = gun[0].transposed()
	pos = rot @ (-gun[1])
	m = (g.P @ rot).to_4x4()
	m.translation = g.P @ pos
	cam.matrix_world = m


def render(out_dir, prefix):
	"""Cette méthode permet de rendre les vues demandées dans out_dir et d'en renvoyer les chemins."""
	os.makedirs(out_dir, exist_ok=True)
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sh = sc.display.shading
	sh.light, sh.color_type, sh.show_object_outline = "STUDIO", "MATERIAL", False
	sh.show_cavity = True
	sh.cavity_type = "BOTH"
	sh.show_specular_highlight = True
	sc.display.render_aa = "16"
	world = sc.world or bpy.data.worlds.new("W")
	sc.world = world
	sc.view_settings.view_transform = "Standard"
	cam_data = bpy.data.cameras.new("BoardCam")
	cam = bpy.data.objects.new("BoardCam", cam_data)
	sc.collection.objects.link(cam)
	sc.camera = cam
	cam_data.clip_start = 0.02
	arms_by_pose = {name: add_arms(name) for name in (BUILD_POSE, "Repos")}
	followers = [bpy.data.objects[n] for n in ON_FOREARM if n in bpy.data.objects]
	paths = []

	def shoot(name, loc=None, target=None, res=(1600, 900), ortho=None, fov_v=None, arms="forearms", bg=(0.78, 0.8, 0.83), pose=BUILD_POSE):
		if name not in VIEWS:
			return
		for key, objs in arms_by_pose.items():
			for obj in objs:
				upper = "Upper" in obj.name
				obj.hide_render = key != pose or arms == "none" or (arms == "forearms" and upper)
		follow = forearm_follow(pose)
		for obj in followers:
			obj.matrix_world = follow
		world.color = bg
		if loc is not None:
			cam.location = Vector(loc)
			cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
		else:
			camera_1p(cam, pose)
		if ortho:
			cam_data.type, cam_data.ortho_scale = "ORTHO", ortho
		else:
			cam_data.type = "PERSP"
			cam_data.sensor_fit = "VERTICAL"
			cam_data.angle = math.radians(fov_v)
		sc.render.resolution_x, sc.render.resolution_y = res
		sc.render.filepath = os.path.join(out_dir, f"{prefix}_{name}.png")
		bpy.ops.render.render(write_still=True)
		paths.append(sc.render.filepath)

	shoot("gauche", (-30, 1.2, -0.25), (0, 1.2, -0.25), (2000, 900), ortho=5.6)
	shoot("droite", (30, 1.2, -0.25), (0, 1.2, -0.25), (2000, 900), ortho=5.6)
	shoot("avant34", (-4.2, 6.2, 1.6), (0, 1.3, -0.2), fov_v=30)
	shoot("arriere34", (3.6, -4.6, 2.2), (0, 0.8, -0.3), fov_v=30)
	shoot("tete", (-1.3, 4.4, 0.35), (0, 3.0, 0.0), fov_v=30, arms="none")
	shoot("queue", (2.2, -1.4, 1.3), (0.25, 0.0, -0.8), fov_v=34)
	shoot("1p", fov_v=90, arms="all", bg=(0.55, 0.64, 0.78))
	shoot("1p_repos", fov_v=90, arms="all", bg=(0.55, 0.64, 0.78), pose="Repos")
	return paths


print("\n".join(render(OUT_DIR, PREFIX)))
