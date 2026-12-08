"""Rendus matériaux (Cycles, peu d'échantillons) des variantes de lame A et B du karambit, et comparaison avec la M9.

Usage : blender -b --factory-startup --python assets/karambit_knife/render_materials.py -- <dossier_sortie> [m9.glb] [samples]
Les cartes de chaque variante sont peintes dans <dossier_sortie>/tex_<A|B> (rien n'est écrit dans le dépôt).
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
OFFSETS = {"A": Vector((0, 0, 0)), "B": Vector((0, 0, -3.3)), "M9": Vector((0, 0, -6.4))}


def run_script(path, extra):
	"""Cette méthode permet d'exécuter un script du karambit dans un espace de noms partagé (extra) et de le renvoyer."""
	with open(path, encoding="utf-8") as f:
		exec(compile(f.read(), path, "exec"), extra)
	return extra


def build_variant(variant):
	"""Cette méthode permet de construire et texturer une variante, puis de suffixer objets et matériaux par son nom."""
	ns = {"__name__": "__main__", "KARAMBIT_BLADE": variant, "TEX_DIR": os.path.join(OUT, f"tex_{variant}")}
	run_script(os.path.join(HERE, "build_karambit.py"), ns)
	run_script(os.path.join(HERE, "make_textures.py"), ns)
	for name in ("Karambit_Blade", "Karambit_Frame", "Karambit_Scales"):
		ob = bpy.data.objects[name]
		ob.name = f"{name}_{variant}"
		ob.location = OFFSETS[variant]
		for m in ob.data.materials:
			m.name = f"{m.name}_{variant}"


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
	ob.location += OFFSETS["M9"] - Vector(((box[:, 0].min() + box[:, 0].max()) / 2, box[:, 1].max() - 2.0, (box[:, 2].min() + box[:, 2].max()) / 2))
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
	sc.render.resolution_x, sc.render.resolution_y = 1600, 900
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
	nt.links.new(env.outputs["Color"], bg.inputs["Color"])
	mapping.inputs["Rotation"].default_value = (0, 0, math.radians(40))
	bg.inputs["Strength"].default_value = 1.0
	key = bpy.data.objects.new("Key", bpy.data.lights.new("Key", "AREA"))
	key.data.energy, key.data.size = 400, 6
	key.location = (-8, 2, 8)
	key.rotation_euler = (Vector((0, 0, -2)) - key.location).to_track_quat("-Z", "Y").to_euler()
	sc.collection.objects.link(key)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	sc.collection.objects.link(cam)
	sc.camera = cam
	return cam


def shoot(cam, name, direction, center, scale, show, ortho=True):
	"""Cette méthode permet de rendre une vue (direction depuis le centre visé) en ne montrant que les objets dont le nom finit par un des show."""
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
	cam.data.lens = 120
	cam.data.clip_end = 200
	path = os.path.join(OUT, f"mat_{name}.png")
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	print(path)


def main():
	"""Cette méthode permet de construire A, B et la M9 puis de rendre toutes les vues de la planche matériaux."""
	for ob in list(bpy.data.objects):
		bpy.data.objects.remove(ob, do_unlink=True)
	build_variant("A")
	build_variant("B")
	load_m9()
	cam = setup_render()
	shoot(cam, "comparaison_profil", (-1, 0, 0), (0, -0.4, -3.4), 10.5, ("_A", "_B", "M9"))
	for v in ("A", "B"):
		o = OFFSETS[v]
		shoot(cam, f"{v}_profil_gauche", (-1, 0, 0), o + Vector((0, -1.2, -0.6)), 8.0, (f"_{v}",))
		shoot(cam, f"{v}_trois_quarts", (-1.0, 0.7, 0.55), o + Vector((0, -1.0, -0.5)), 7.0, (f"_{v}",), ortho=False)
		shoot(cam, f"{v}_dessus", (0, 0, 1), o + Vector((0, -1.2, 0)), 8.0, (f"_{v}",))
		shoot(cam, f"{v}_plaquettes", (-1.0, 0.25, 0.35), o + Vector((0, -1.7, -0.2)), 3.2, (f"_{v}",), ortho=False)
	m9 = OFFSETS["M9"]
	shoot(cam, "M9_profil_gauche", (-1, 0, 0), m9 + Vector((0, -1.2, 0)), 13.0, ("M9",))
	shoot(cam, "M9_trois_quarts", (-1.0, 0.7, 0.55), m9 + Vector((0, -0.5, 0)), 11.0, ("M9",), ortho=False)


main()
