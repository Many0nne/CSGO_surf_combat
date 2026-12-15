# Chair, étape 4 (#694) : carte de relief du scan rock_face_03 telle qu'elle est posée sur la lame (même projection en
# boîte sur les coordonnées objet, même échelle que matiere_blender.py), vue de face en orthographique sur le cadre de la
# texture de fibres (plan.json). Sert à faire suivre aux micro-veines les creux de la pierre.
#   blender -b --factory-startup --python chair4_relief.py -- <dossier couteau-miasma> <dossier chair/<nom>>
# Sortie : chair/relief_face.png (R = relief du scan, G = côté de l'œil (normale −Y, biseaux compris), B = lame présente), pixel = plan.
import json
import math
import os
import sys

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, DOS = ARGS[0], ARGS[1]
TUILE = float(os.environ.get("MIASMA_TUILE", "1.5"))
pl = json.load(open(os.path.join(DOS, "plan.json"), encoding="utf-8"))
forme = json.load(open(os.path.join(ICI, "forme_mesh.json"), encoding="utf-8"))
xc, yc, zc = forme["globe"]["centre"]

bpy.ops.wm.open_mainfile(filepath=os.path.join(ICI, "miasma_forme.blend"))
sc = bpy.context.scene
lame = sc.objects["Lame"]
for o in list(sc.objects):
    if o != lame and o.type != "CAMERA":
        bpy.data.objects.remove(o)
bpy.context.view_layer.objects.active = lame
lame.select_set(True)
for md in list(lame.modifiers):
    bpy.ops.object.modifier_apply(modifier=md.name)

m = bpy.data.materials.new("Relief")
m.use_nodes = True
nt = m.node_tree
nt.nodes.clear()
tc = nt.nodes.new("ShaderNodeTexCoord")
mp = nt.nodes.new("ShaderNodeMapping")
nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
mp.inputs["Scale"].default_value = (1 / TUILE,) * 3
im = nt.nodes.new("ShaderNodeTexImage")
im.image = bpy.data.images.load(os.path.join(ICI, "scans", "rock_face_03", "rock_face_03_disp_2k.png"))
im.image.colorspace_settings.name = "Non-Color"
im.projection, im.projection_blend = "BOX", 0.25
nt.links.new(mp.outputs["Vector"], im.inputs["Vector"])
geo = nt.nodes.new("ShaderNodeNewGeometry")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
nt.links.new(geo.outputs["Normal"], sep.inputs["Vector"])
lt = nt.nodes.new("ShaderNodeMath")
lt.operation = "LESS_THAN"
nt.links.new(sep.outputs["Y"], lt.inputs[0])
lt.inputs[1].default_value = -0.2  # face de l'œil et ses biseaux
sr = nt.nodes.new("ShaderNodeSeparateColor")
nt.links.new(im.outputs["Color"], sr.inputs["Color"])
cb = nt.nodes.new("ShaderNodeCombineColor")
nt.links.new(sr.outputs[0], cb.inputs[0])
nt.links.new(lt.outputs[0], cb.inputs[1])
cb.inputs[2].default_value = 1.0
em = nt.nodes.new("ShaderNodeEmission")
nt.links.new(cb.outputs["Color"], em.inputs["Color"])
out = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
lame.data.materials.clear()
lame.data.materials.append(m)

cam_d = bpy.data.cameras.new("CamRelief")
cam_d.type = "ORTHO"
cam = bpy.data.objects.new("CamRelief", cam_d)
sc.collection.objects.link(cam)
sc.camera = cam
cu = xc + pl["u_min"] + pl["lu"] / 2
cv = zc + pl["v_min"] + pl["lv"] / 2
cam.location = Vector((cu, yc - 5.0, cv))
cam.rotation_euler = Vector((0, 1, 0)).to_track_quat("-Z", "Y").to_euler()  # regarde +Y, haut = +Z, droite = +X
cam_d.ortho_scale = max(pl["lu"], pl["lv"])
cam_d.clip_end = 20
sc.render.resolution_x, sc.render.resolution_y = pl["nx"], pl["ny"]
sc.render.resolution_percentage = 100
if pl["lu"] < pl["lv"]:
    cam_d.sensor_fit = "VERTICAL"
sc.render.engine = "CYCLES"
sc.cycles.samples = 4
sc.cycles.device = "CPU"
sc.cycles.use_denoising = False
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_depth = "16"
sc.world = bpy.data.worlds.new("Noir")
sc.render.filepath = os.environ.get("CHAIR_RELIEF", os.path.join(os.path.dirname(DOS), "relief_face.png"))  # jonction : propre à la variante
bpy.ops.render.render(write_still=True)
print("RELIEF", sc.render.filepath, pl["nx"], pl["ny"], round(math.degrees(0), 1))
