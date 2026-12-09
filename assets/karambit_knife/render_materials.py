"""Rendus matériaux (Cycles, peu d'échantillons) du karambit, et comparaison avec la M9 (même éclairage, même cadrage).

Usage : blender -b --factory-startup --python assets/karambit_knife/render_materials.py -- <dossier_sortie> [m9.glb] [samples]
Les cartes sont peintes dans <dossier_sortie>/tex (rien n'est écrit dans le dépôt).
La M9 vient de `uv run tools/preview/fetch_viewmodel.py M9Bayonet <m9.glb>` (studs, cartes PNG à côté) ; elle est mise
à l'échelle du karambit (0,3125 stud par pouce) et alignée sur son grand axe. Même HDRI et même cadrage pour tous.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
STUD_PER_INCH = 0.3125
argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.join(HERE, "board")
M9_GLB = argv[1] if len(argv) > 1 else os.path.join(os.environ.get("TEMP", ""), "preview", "m9", "m9.glb")
SAMPLES = int(argv[2]) if len(argv) > 2 else 32
FLAGS = dict(a.split("=", 1) for a in argv[3:] if "=" in a)  # sat=<saturation HDRI>, only=<vue,vue>, measure=1
HDRI_SAT = float(FLAGS.get("sat", "0.0"))  # HDRI désaturé : ses fenêtres chaudes teintaient le métal en jaune
ONLY = set(FLAGS["only"].split(",")) if "only" in FLAGS else None
OFFSETS = {"K": Vector((0, 0, 0)), "M9": Vector((0, 0, -3.6))}


def run_script(path, extra):
	"""Cette méthode permet d'exécuter un script du karambit dans un espace de noms partagé (extra) et de le renvoyer."""
	with open(path, encoding="utf-8") as f:
		exec(compile(f.read(), path, "exec"), extra)
	return extra


def build_karambit():
	"""Cette méthode permet de construire et texturer le karambit, objets suffixés « _K »."""
	ns = {"__name__": "__main__", "TEX_DIR": os.path.join(OUT, "tex"), "MARKING_PATH": os.path.join(HERE, "marking.png")}
	run_script(os.path.join(HERE, "build_karambit.py"), ns)
	run_script(os.path.join(HERE, "make_textures.py"), ns)
	for name in ("Karambit_Blade", "Karambit_Frame", "Karambit_Scales"):
		bpy.data.objects[name].name = f"{name}_K"


def load_m9():
	"""Cette méthode permet d'importer la M9, brancher ses cartes, l'aligner (pointe +Y, plat sur X) et la passer en pouces."""
	bpy.ops.import_scene.gltf(filepath=M9_GLB)
	ob = next(o for o in bpy.context.selected_objects if o.type == "MESH")
	bpy.ops.object.select_all(action="DESELECT")
	ob.parent = None
	pts = np.array([ob.matrix_world @ v.co for v in ob.data.vertices])
	c = pts.mean(axis=0)
	_, _, vt = np.linalg.svd(pts - c, full_matrices=False)
	e_len, e_h, e_th = vt[0], vt[1], vt[2]
	proj = (pts - c) @ e_len
	lo, hi = proj.min(), proj.max()
	width = lambda sel: np.ptp((pts[sel] - c) @ e_h)  # noqa: E731
	if width(proj > hi - 0.05 * (hi - lo)) > width(proj < lo + 0.05 * (hi - lo)):
		e_len = -e_len  # la pointe (bout le plus fin) vers +Y
	e_th = np.cross(e_len, e_h)
	rot = Matrix((Vector(e_th), Vector(e_len), Vector(e_h)))  # lignes : monde -> (X, Y, Z) du karambit
	world = Matrix.Translation(-Vector(c))
	ob.matrix_world = Matrix.Scale(1 / STUD_PER_INCH, 4) @ rot.to_4x4() @ world @ ob.matrix_world
	ob.name = "M9"
	d = os.path.dirname(M9_GLB)
	mat = ob.data.materials[0]
	mat.use_nodes = True
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
	for n in [n for n in nt.nodes if n.type in ("TEX_IMAGE", "NORMAL_MAP")]:
		nt.nodes.remove(n)

	def tex(kind, srgb):
		node = nt.nodes.new("ShaderNodeTexImage")
		node.image = bpy.data.images.load(os.path.join(d, f"m9_Handle_{kind}.png"))
		node.image.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
		return node

	nt.links.new(tex("Color", True).outputs["Color"], bsdf.inputs["Base Color"])
	nt.links.new(tex("Rough", False).outputs["Color"], bsdf.inputs["Roughness"])
	nt.links.new(tex("Metal", False).outputs["Color"], bsdf.inputs["Metallic"])
	nm = nt.nodes.new("ShaderNodeNormalMap")
	nt.links.new(tex("Normal", False).outputs["Color"], nm.inputs["Color"])
	nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
	bpy.context.view_layer.update()
	box = np.array([ob.matrix_world @ Vector(v) for v in ob.bound_box])
	ob.location += OFFSETS["M9"] - Vector(((box[:, 0].min() + box[:, 0].max()) / 2, box[:, 1].max() - 3.5, (box[:, 2].min() + box[:, 2].max()) / 2))
	return ob


def setup_render():
	"""Cette méthode permet de régler Cycles (CPU, peu d'échantillons, débruitage), l'HDRI de Blender et une lumière de découpe."""
	sc = bpy.context.scene
	sc.render.engine = "CYCLES"
	sc.cycles.device = "CPU"
	sc.cycles.samples = SAMPLES
	sc.cycles.use_denoising = True
	sc.render.film_transparent = True
	sc.view_settings.view_transform = "Standard"
	k = int(FLAGS.get("res", "1"))
	sc.render.resolution_x, sc.render.resolution_y = 1600 * k, 900 * k
	world = bpy.data.worlds.new("W")
	sc.world = world
	world.use_nodes = True
	nt = world.node_tree
	bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
	env = nt.nodes.new("ShaderNodeTexEnvironment")
	env.image = bpy.data.images.load(os.path.join(bpy.utils.system_resource("DATAFILES"), "studiolights", "world", "interior.exr"))
	mapping = nt.nodes.new("ShaderNodeMapping")
	coord = nt.nodes.new("ShaderNodeTexCoord")
	nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
	nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
	hsv = nt.nodes.new("ShaderNodeHueSaturation")  # saturation de l'HDRI : 0 = lumière neutre (pas de reflets colorés)
	hsv.inputs["Saturation"].default_value = HDRI_SAT
	nt.links.new(env.outputs["Color"], hsv.inputs["Color"])
	nt.links.new(hsv.outputs["Color"], bg.inputs["Color"])
	mapping.inputs["Rotation"].default_value = (0, 0, math.radians(40))
	bg.inputs["Strength"].default_value = 1.0
	key = bpy.data.objects.new("Key", bpy.data.lights.new("Key", "AREA"))
	key.data.energy, key.data.size = 400, 6
	key.location = (-8, 2, 8)
	key.rotation_euler = (Vector((0, 0, -2)) - key.location).to_track_quat("-Z", "Y").to_euler()
	sc.collection.objects.link(key)
	if FLAGS.get("rasant") == "1":  # lumière rasante venue du dessus, comme la réf. de profil : les arêtes du manche se lisent
		graze = bpy.data.objects.new("Rasant", bpy.data.lights.new("Rasant", "AREA"))
		graze.data.energy, graze.data.size = 900, 2.5
		graze.location = (-2.2, 2.0, 9.0)
		graze.rotation_euler = (Vector((0, -1.0, 0.8)) - graze.location).to_track_quat("-Z", "Y").to_euler()
		sc.collection.objects.link(graze)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	sc.collection.objects.link(cam)
	sc.camera = cam
	return cam


def shoot(cam, name, direction, center, scale, show, ortho=True, lens=120):
	"""Cette méthode permet de rendre une vue (direction depuis le centre visé) en ne montrant que les objets dont le nom finit par un des show."""
	if ONLY is not None and name not in ONLY:
		return None
	for ob in bpy.data.objects:
		if ob.type == "MESH":
			ob.hide_render = not any(ob.name.endswith(s) for s in show)
	d = Vector(direction).normalized()
	cam.location = Vector(center) + d * 40
	if abs(d.z) > 0.9:
		cam.rotation_euler = (0.0, 0.0, -math.pi / 2)
	else:
		cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
	cam.data.type = "ORTHO" if ortho else "PERSP"
	cam.data.ortho_scale = scale
	cam.data.lens = lens
	cam.data.clip_end = 200
	path = os.path.join(OUT, f"mat_{name}.png")
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	print(path)
	return path


def image_stats(path, max_x=None):
	"""Cette méthode permet de mesurer, sur les pixels couverts (alpha > 0,5) d'un rendu PNG, la luminance moyenne (Rec. 709
	sur les valeurs sRGB) et la teinte moyenne (R - B, saturation), éventuellement à gauche de la colonne max_x."""
	img = bpy.data.images.load(path)
	w, h = img.size
	px = np.array(img.pixels[:]).reshape(h, w, 4)
	bpy.data.images.remove(img)
	if max_x is not None:
		px = px[:, :max_x]
	m = px[..., 3] > 0.5
	rgb = px[..., :3][m]
	lum = rgb @ np.array([0.2126, 0.7152, 0.0722])
	sat = (rgb.max(axis=1) - rgb.min(axis=1)) / np.maximum(rgb.max(axis=1), 1e-4)
	return lum.mean(), (rgb[:, 0] - rgb[:, 2]).mean(), sat.mean()


def measure(cam):
	"""Cette méthode permet de mesurer l'acier de la soie contre la lame de la M9 (même caméra que la comparaison de profil),
	et la teinte de la lame vue de chaque côté."""
	global ONLY
	saved, ONLY = ONLY, None
	frame = shoot(cam, "mesure_soie", (-1, 0, 0), (0, -2.0, -1.6), 15.5, ("Frame_K",))
	m9 = shoot(cam, "mesure_m9", (-1, 0, 0), (0, -2.0, -1.6), 15.5, ("M9",))
	left = shoot(cam, "mesure_lame_gauche", (-1, 0, 0), (0, 0, 0), 8.4, ("Blade_K",))
	right = shoot(cam, "mesure_lame_droite", (1, 0, 0), (0, 0, 0), 8.4, ("Blade_K",))
	frame34 = shoot(cam, "mesure_soie_34", (-1.0, 0.7, 0.55), (0, -1.0, -1.6), 0, ("Frame_K",), ortho=False, lens=70)
	m934 = shoot(cam, "mesure_m9_34", (-1.0, 0.7, 0.55), (0, -1.0, -1.6), 0, ("M9",), ortho=False, lens=70)
	ONLY = saved
	f, mm = image_stats(frame), image_stats(m9, max_x=1000)  # M9 : lame seule (garde vers x = 1040 px)
	print(f"[MESURE] luminance moyenne, profil : soie {f[0]:.3f}  lame M9 {mm[0]:.3f}")
	f, mm = image_stats(frame34), image_stats(m934, max_x=960)  # 3/4 : garde de la M9 vers x = 990 px
	print(f"[MESURE] luminance moyenne, 3/4 : soie {f[0]:.3f}  lame M9 {mm[0]:.3f}")
	for name, path in (("gauche", left), ("droite", right)):
		lum, rb, sat = image_stats(path)
		print(f"[MESURE] lame cote {name} : luminance {lum:.3f}  R-B {rb:+.3f}  saturation {sat:.3f}")


def main():
	"""Cette méthode permet de construire le karambit et la M9 puis de rendre toutes les vues de la planche matériaux."""
	for ob in list(bpy.data.objects):
		bpy.data.objects.remove(ob, do_unlink=True)
	build_karambit()
	load_m9()
	cam = setup_render()
	k = ("_K",)
	shoot(cam, "profil_gauche", (-1, 0, 0), (0, 0, 0), 8.4, k)
	shoot(cam, "profil_droit", (1, 0, 0), (0, 0, 0), 8.4, k)
	shoot(cam, "trois_quarts", (-1.0, 0.7, 0.55), (0, 0.2, -0.1), 0, k, ortho=False)
	shoot(cam, "dessus", (0, 0, 1), (0, 0, 0), 8.4, k)
	shoot(cam, "plaquettes", (-1.0, 0.25, 0.35), (0, -0.9, 0.8), 0, k, ortho=False, lens=260)
	both = ("_K", "M9")
	shoot(cam, "M9_profil", (-1, 0, 0), (0, -2.0, -1.6), 15.5, both)
	shoot(cam, "M9_trois_quarts", (-1.0, 0.7, 0.55), (0, -1.0, -1.6), 0, both, ortho=False, lens=70)
	shoot(cam, "jonction_profil", (-1, 0, 0), (0, 0.9, 0.55), 2.6, k)
	shoot(cam, "jonction_34", (-1.0, 0.5, 0.45), (0, 0.9, 0.55), 0, k, ortho=False, lens=320)
	if FLAGS.get("measure") == "1":
		measure(cam)


main()
