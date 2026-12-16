# Cette méthode permet de rendre un œil candidat de face, en orthographique, couleurs à plat (émission seule, sans
# lumière, vue « Standard ») avec le globe remplissant exactement le cadre, lorsqu'on veut sa sclère dans l'espace de
# la vue de face (x, z) pour la recomposer en 2D.
# blender -b --factory-startup --disable-autoexec --python oeil_aplat.py -- <fichier.blend> <sortie.png> <avant ex. -Y>
#   <objets à masquer séparés par des virgules>
import os
import sys

import bpy
from mathutils import Matrix, Vector

SOURCE, SORTIE, AVANT, MASQUES = sys.argv[sys.argv.index("--") + 1 :][:4]
MASQUES = set(filter(None, MASQUES.split(",")))
TAILLE = int(os.environ.get("OEIL_RES", "1024"))

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
with bpy.data.libraries.load(SOURCE, link=False) as (src, dst):
    dst.objects = list(src.objects)
objs = [o for o in dst.objects if o is not None and o.type in {"MESH", "EMPTY"}]
for o in objs:
    bpy.context.scene.collection.objects.link(o)
    o.hide_render = o.name in MASQUES


# Cette méthode permet de remplacer chaque BSDF diffus ou principled d'une matière par une émission de même couleur, et
# chaque BSDF brillant par du noir, lorsqu'on veut la couleur de surface sans éclairage.
def aplatir(m):
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type not in {"BSDF_DIFFUSE", "BSDF_PRINCIPLED", "BSDF_GLOSSY", "EMISSION"}:
            continue
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Strength"].default_value = 1.0
        if n.type in {"BSDF_DIFFUSE", "BSDF_PRINCIPLED"}:
            entree = n.inputs["Color"] if n.type == "BSDF_DIFFUSE" else n.inputs["Base Color"]
            if entree.is_linked:
                nt.links.new(entree.links[0].from_socket, em.inputs["Color"])
            else:
                em.inputs["Color"].default_value = entree.default_value
        else:
            em.inputs["Color"].default_value = (0, 0, 0, 1)
        sortie = n.outputs[0]
        for l in list(sortie.links):
            nt.links.new(em.outputs[0], l.to_socket)


for m in bpy.data.materials:
    if m.node_tree:
        aplatir(m)

# repère : centre du globe et rayon pris sur les objets visibles, pupille vers −Y
dg = bpy.context.evaluated_depsgraph_get()
pts = []
for o in objs:
    if o.type == "MESH" and not o.hide_render:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [ev.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
mn = Vector([min(p[i] for p in pts) for i in range(3)])
mx = Vector([max(p[i] for p in pts) for i in range(3)])
axe = "XYZ".index(AVANT[1])
signe = 1 if AVANT[0] == "+" else -1
autres = [i for i in range(3) if i != axe]
r = max(mx[i] - mn[i] for i in autres) / 2
centre = (mn + mx) / 2
centre[axe] = (mn[axe] + r) if signe > 0 else (mx[axe] - r)
av = Vector((0, 0, 0))
av[axe] = signe
pivot = bpy.data.objects.new("Normalise", None)
bpy.context.scene.collection.objects.link(pivot)
for o in objs:
    if o.parent is None:
        o.parent = pivot
pivot.matrix_world = av.rotation_difference(Vector((0, -1, 0))).to_matrix().to_4x4() @ Matrix.Scale(1 / r, 4) @ Matrix.Translation(-centre)

sc = bpy.context.scene
sc.world = sc.world or bpy.data.worlds.new("W")
sc.world.use_nodes = True
fond = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
fond.inputs[0].default_value = (0, 0, 0, 1)
cam_d = bpy.data.cameras.new("Cam")
cam_d.type = "ORTHO"
cam_d.ortho_scale = 2.0
cam = bpy.data.objects.new("Cam", cam_d)
sc.collection.objects.link(cam)
sc.camera = cam
cam.location = (0, -10, 0)
cam.rotation_euler = Vector((0, 1, 0)).to_track_quat("-Z", "Y").to_euler()
sc.render.engine = "CYCLES"
sc.cycles.samples = 32
sc.cycles.use_denoising = False
sc.render.resolution_x = sc.render.resolution_y = TAILLE
sc.view_settings.view_transform = "Standard"
sc.render.filepath = SORTIE
bpy.ops.render.render(write_still=True)
print("APLAT", SORTIE, "r", round(r, 5))
