# thin_arms_mesh.py
# Mesh des bras fins (#664) : segment de bras aux arêtes arrondies, dans un FBX à publier en Model
# (tools/publish_asset.sh), dont on relève le MeshId (docs/animations.md, « Bras fins »). Cotes en studs = ThinArms.SPEC
# (WIDTH, LOWER_LENGTH + WIDTH / 2, ROUND_RADIUS).
# Usage : blender -b --factory-startup --python tools/anim/thin_arms_mesh.py -- <sortie.fbx> <section> <longueur> <rayon>
# Axes : Roblox = (x, z, -y) Blender ; la longueur du segment suit donc Z dans Blender. Le bloc est symétrique :
# la rotation de 180° de tools/export_mesh_fbx.py ne change rien, elle est omise.
import sys

import bpy


# Cette méthode permet de créer un bloc de dimensions `size` (Blender) aux arêtes arrondies de `radius`, ombré lisse
# avec normales durcies (faces planes, arrondi doux) lorsqu'on construit les meshes.
def rounded_block(name, size, radius):
	bpy.ops.mesh.primitive_cube_add(size=1)
	obj = bpy.context.active_object
	obj.name = name
	obj.data.name = name
	obj.scale = size
	bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
	bevel = obj.modifiers.new("Arrondi", "BEVEL")
	bevel.width = radius
	bevel.segments = 5
	bevel.limit_method = "NONE"
	bevel.harden_normals = True
	bpy.ops.object.shade_smooth()
	bpy.ops.object.modifier_apply(modifier=bevel.name)
	return obj


args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
if len(args) != 4:
	sys.exit("usage : ... --python tools/anim/thin_arms_mesh.py -- <sortie.fbx> <section> <longueur> <rayon>")
out, width, length, radius = args[0], *map(float, args[1:])
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
rounded_block("ArmSegment", (width, width, length), radius)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.fbx(filepath=out, apply_scale_options="FBX_SCALE_ALL", object_types={"MESH"}, use_selection=True)
print(f"thin_arms_mesh : {out} (section {width}, longueur {length}, rayon {radius})")
