"""Rend le karambit CS:GO texturé, au cadrage exact de la référence de profil (#695).

  blender -b --factory-startup --python assets/karambit_knife/csgo_render.py -- <couteau.glb> <cartes> <sortie> <vues> [échantillons]

Vues (séparées par des virgules) : profil (1200 x 628, orthographique, pointe et ergot calés sur la référence), lame,
manche, anneau (gros plans de la même vue, x 3), dessus, revers.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

GLB, TEX, OUT, VIEWS = sys.argv[sys.argv.index("--") + 1 :][:4]
extra = sys.argv[sys.argv.index("--") + 5 :]
REF_TIP, REF_SPUR = (105.0, 510.0), (1095.0, 418.0)
W, H = 1200, 628
# gros plans : centre dans l'image de référence, agrandissement
ZOOM = {"profil": (600, 314, 1), "lame": (310, 340, 2.8), "manche": (650, 265, 2.6), "anneau": (975, 380, 3.2)}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = int(extra[0]) if extra else 24
scene.cycles.use_denoising = False
scene.view_settings.view_transform = "Standard"
scene.render.film_transparent = False


def material(mat):
	"""Cette méthode permet de brancher les quatre cartes peintes sur une matière."""
	mat.use_nodes = True
	nt = mat.node_tree
	nt.nodes.clear()
	out, bsdf = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeBsdfPrincipled")
	nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
	for kind, sock in (("Color", "Base Color"), ("Rough", "Roughness"), ("Metal", "Metallic"), ("Normal", None)):
		t = nt.nodes.new("ShaderNodeTexImage")
		t.image = bpy.data.images.load(os.path.abspath(os.path.join(TEX, f"{mat.name}_{kind}.png")))
		t.image.colorspace_settings.name = "sRGB" if kind == "Color" else "Non-Color"
		if sock:
			nt.links.new(t.outputs["Color"], bsdf.inputs[sock])
		else:
			nm = nt.nodes.new("ShaderNodeNormalMap")
			nt.links.new(t.outputs["Color"], nm.inputs["Color"])
			nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])


objs = {o.name: o for o in scene.objects if o.type == "MESH"}
for m in {o.data.materials[0].name: o.data.materials[0] for o in objs.values()}.values():
	material(m)
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
nt = world.node_tree
nt.nodes.clear()
out, mixer, path = nt.nodes.new("ShaderNodeOutputWorld"), nt.nodes.new("ShaderNodeMixShader"), nt.nodes.new("ShaderNodeLightPath")
sky, back = nt.nodes.new("ShaderNodeBackground"), nt.nodes.new("ShaderNodeBackground")
env = nt.nodes.new("ShaderNodeTexEnvironment")
env.image = bpy.data.images.load(os.path.join(bpy.utils.system_resource("DATAFILES"), "studiolights", "world", "studio.exr"))
nt.links.new(env.outputs[0], sky.inputs[0])
sky.inputs[1].default_value = 0.8
back.inputs[0].default_value = (*[((c / 255 + 0.055) / 1.055) ** 2.4 for c in (32, 42, 57)], 1)
nt.links.new(path.outputs["Is Camera Ray"], mixer.inputs[0])
nt.links.new(sky.outputs[0], mixer.inputs[1])
nt.links.new(back.outputs[0], mixer.inputs[2])
nt.links.new(mixer.outputs[0], out.inputs["Surface"])

blade = np.array([v.co for v in objs["Blade"].data.vertices])
ring = np.array([v.co for v in objs["Frame"].data.vertices])
tip, spur = blade[blade[:, 2].argmin()], ring[ring[:, 1].argmin()]
# image (droite, bas) = k * (−y, −z)
k = complex(REF_SPUR[0] - REF_TIP[0], REF_SPUR[1] - REF_TIP[1]) / complex(-(spur[1] - tip[1]), -(spur[2] - tip[2]))
scale, turn = abs(k), math.atan2(k.imag, k.real)
print("[profil] px/stud", round(scale, 1), "rotation", round(math.degrees(turn), 2))
right = Vector((0, -math.cos(turn), math.sin(turn)))  # direction 3D de la droite de l'image
down = Vector((0, -math.sin(turn), -math.cos(turn)))
cam_data = bpy.data.cameras.new("c")
cam = bpy.data.objects.new("c", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
cam_data.clip_end = 50


def light(name, direction, energy, size, target):
	"""Cette méthode permet de poser une lumière de studio dans la direction donnée, tournée vers le couteau."""
	d = bpy.data.lights.new(name, "AREA")
	d.energy, d.size = energy, size
	o = bpy.data.objects.new(name, d)
	o.matrix_world = Matrix.Translation(target + direction.normalized() * 4) @ direction.to_track_quat("Z", "Y").to_matrix().to_4x4()
	scene.collection.objects.link(o)


def aim(r, d, target, width, w, h):
	"""Cette méthode permet de placer la caméra orthographique : droite r, bas d, point visé, largeur vue en studs."""
	u = -d
	back_dir = r.cross(u)
	cam_data.type = "ORTHO"
	cam_data.ortho_scale = width
	cam.matrix_world = Matrix.Translation(target + back_dir * 10) @ Matrix((r, u, back_dir)).transposed().to_4x4()
	scene.render.resolution_x, scene.render.resolution_y = w, h


mid = Vector((0, 0.33, -0.25))
light("dessus", Vector((-1.0, 0.2, 1.6)), 95, 2.5, mid)
light("face", Vector((-1.6, 0.5, 0.2)), 45, 3, mid)
light("revers", Vector((1.6, 0.3, 0.8)), 70, 3, mid)
for name in VIEWS.split(","):
	if name in ZOOM:
		px, py, zoom = ZOOM[name]
		off = complex(px - REF_TIP[0], py - REF_TIP[1]) / k  # (−y, −z)
		aim(right, down, Vector((0, tip[1] - off.real, tip[2] - off.imag)), W / zoom / scale, W, H)
	elif name == "dessus":
		aim(Vector((0, -1, 0)), Vector((-1, 0, 0)), mid, W / scale, W, H // 2)
	else:
		aim(Vector((0, 1, 0)), Vector((0, 0, -1)), mid, W / scale, W, H)
	scene.render.filepath = os.path.abspath(f"{OUT}_{name}.png")
	bpy.ops.render.render(write_still=True)
	print("[rendu]", name)
