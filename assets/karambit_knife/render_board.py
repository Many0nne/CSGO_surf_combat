"""Planche Workbench du karambit à côté du Ka-Bar à la même échelle (pouces), avec une règle graduée au pouce.

Usage : blender -b --factory-startup --python assets/karambit_knife/render_board.py -- <dossier_sortie> [prefixe]
Construit le Ka-Bar (`assets/kabar_knife/build_knife.py`) décalé sous le karambit, puis le karambit
(`build_karambit.py`), et rend : profil gauche, dessus, trois-quarts, profil serré du karambit seul.
"""

import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
KABAR = os.path.join(HERE, "..", "kabar_knife", "build_knife.py")
KABAR_OFFSET = Vector((1.6, 0.0, -3.8))  # sous le karambit en profil, à côté en vue de dessus
RULER_X, RULER_Z = -1.2, -2.2


def run_script(path):
	"""Cette méthode permet d'exécuter un script de construction Blender dans un espace de noms propre."""
	with open(path, encoding="utf-8") as f:
		exec(compile(f.read(), path, "exec"), {"__name__": "__main__", "__file__": path})


def add_box(name, center, size, rgb):
	"""Cette méthode permet d'ajouter un pavé coloré (repère de la règle) au centre et à la taille donnés."""
	bpy.ops.mesh.primitive_cube_add(size=1.0, location=center)
	ob = bpy.context.active_object
	ob.name = name
	ob.scale = size
	mat = bpy.data.materials.new(name)
	mat.diffuse_color = (*rgb, 1.0)
	ob.data.materials.append(mat)
	return ob


def build_scene():
	"""Cette méthode permet de construire Ka-Bar, karambit et règle (un trait par pouce, trait long tous les 5)."""
	for ob in list(bpy.data.objects):
		bpy.data.objects.remove(ob, do_unlink=True)
	run_script(KABAR)
	for ob in bpy.data.collections["KaBar"].objects:
		ob.location += KABAR_OFFSET
	run_script(os.path.join(HERE, "build_karambit.py"))
	add_box("Ruler", (RULER_X, 1.0, RULER_Z), (0.05, 12.0, 0.04), (0.1, 0.1, 0.1))
	for i in range(-5, 8):
		long = i % 5 == 0
		h = 0.35 if long else 0.2
		add_box(f"Tick{i}", (RULER_X, float(i), RULER_Z + h / 2), (h, 0.035, h), (0.8, 0.1, 0.1) if i == 0 else (0.1, 0.1, 0.1))


def render_board(out_dir, prefix):
	"""Cette méthode permet de rendre les vues de la planche en PNG dans out_dir et d'en renvoyer les chemins."""
	os.makedirs(out_dir, exist_ok=True)
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sh = sc.display.shading
	sh.light, sh.color_type, sh.show_object_outline = "STUDIO", "MATERIAL", True
	sh.show_cavity = True
	world = sc.world or bpy.data.worlds.new("W")
	sc.world = world
	world.color = (0.82, 0.84, 0.86)
	sc.render.resolution_x, sc.render.resolution_y = 1600, 900
	cam_data = bpy.data.cameras.new("BoardCam")
	cam = bpy.data.objects.new("BoardCam", cam_data)
	sc.collection.objects.link(cam)
	sc.camera = cam
	paths = []

	def shoot(name, direction, center, scale, ortho=True, hide=()):
		for ob in bpy.data.objects:
			ob.hide_render = ob.name in hide or any(ob.name.startswith(h) for h in hide)
		d = Vector(direction).normalized()
		cam.location = Vector(center) + d * 40
		if abs(d.z) > 0.9:  # vue de dessus : pointe à gauche, comme le profil gauche
			cam.rotation_euler = (0.0, 0.0, -1.5707963)
		else:
			cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
		cam_data.type = "ORTHO" if ortho else "PERSP"
		cam_data.ortho_scale = scale
		cam_data.lens = 120
		cam_data.clip_end = 200
		sc.render.filepath = os.path.join(out_dir, f"{prefix}_{name}.png")
		bpy.ops.render.render(write_still=True)
		paths.append(sc.render.filepath)

	shoot("profil_gauche", (-1, 0, 0), (0, 1.0, -1.6), 13.5)
	shoot("dessus", (0, 0, 1), (0.6, 1.0, 0), 13.5)
	shoot("trois_quarts", (-1.0, 0.7, 0.55), (0, -0.6, -0.3), 7.0, ortho=False, hide=("KaBar", "Ruler", "Tick"))
	shoot("profil_karambit", (-1, 0, 0), (0, -1.3, -0.5), 8.2, hide=("KaBar",))
	shoot("profil_droit", (1, 0, 0), (0, -1.3, -0.5), 8.2, hide=("KaBar",))
	return paths


argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
build_scene()
print("\n".join(render_board(argv[0] if argv else os.path.join(HERE, "board"), argv[1] if len(argv) > 1 else "k")))
