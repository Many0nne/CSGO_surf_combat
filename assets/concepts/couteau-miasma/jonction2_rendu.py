# Jonction (#694), étape 2 : pose de la souche (objet Racines, décimé à 6 000 triangles au plus) sur l'arme assemblée
# de l'étape 1, puis rendus en argile : 3/4 de la référence, gros plan 3/4, face, dos, profil.
#   blender -b --factory-startup --python jonction2_rendu.py -- <dossier> <variante> <wb|cy> [vues]
# wb : Workbench, tout en gris (lecture de la forme, quelques secondes) ; cy : Cycles, souche en argile sur l'arme en
# couleur. Vues : 34,34z,face,dos,profil,profilg. Sorties : controle/jonction2_<v>_<mode>_<vue>.png, cadres en JSON,
# et jonction/J2/<v>/racines.blend.
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, VAR, MODE = Path(ARGS[0]), ARGS[1], ARGS[2]
VUES = ARGS[3].split(",") if len(ARGS) > 3 else ["34", "face", "dos", "profil"]
MAX_TRI = 6000
import os  # noqa: E402

# J3 (reprise 3) : scène de base (chair J3, manche sans bague) et brins dans jonction/J3 ; sinon étape 1 + jonction/J2/<v>
VJ = ("J3", "J4", "J5", "J6", "J7")
DOS_V = ICI / "jonction" / VAR if VAR in VJ else ICI / "jonction" / "J2" / VAR
BASE = DOS_V / "miasma_jonction.blend" if VAR in VJ else ICI / "jonction" / "J1" / "miasma_jonction.blend"
bpy.ops.wm.open_mainfile(filepath=str(BASE))
sc = bpy.context.scene
if "Racines" in bpy.data.objects:  # J6 : la scène de la session contient déjà la souche ; on la remplace par l'export
    bpy.data.objects.remove(bpy.data.objects["Racines"])
if VAR in ("J6", "J7"):  # étape en argile : pas de budget de triangles, pas de décimation
    MAX_TRI = 10 ** 9
d = np.load(DOS_V / "souche.npz")
me = bpy.data.meshes.new("Racines")
me.from_pydata(d["v"].tolist(), [], d["f"].tolist())
me.validate()
ob = bpy.data.objects.new("Racines", me)
sc.collection.objects.link(ob)
if "Miasma" in bpy.data.objects:
    ob.parent = bpy.data.objects["Miasma"]
bpy.context.view_layer.objects.active = ob
for o in sc.objects:
    o.select_set(o == ob)
# normales : marching cubes de skimage oriente les faces vers les valeurs croissantes ; on les retourne si besoin
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.normals_make_consistent(inside=False)
bpy.ops.object.mode_set(mode="OBJECT")
n0 = len(me.polygons)
if n0 > MAX_TRI:
    md = ob.modifiers.new("Decim", "DECIMATE")
    md.ratio = (MAX_TRI - 50) / n0
    bpy.ops.object.modifier_apply(modifier=md.name)
for p in me.polygons:
    p.use_smooth = True
ntri = sum(len(p.vertices) - 2 for p in me.polygons)
me.calc_loop_triangles()  # maillage final (décimé) pour les mesures
np.savez_compressed(DOS_V / "racines_finale.npz",
                    v=np.array([x.co[:] for x in me.vertices], np.float32),
                    f=np.array([t.vertices[:] for t in me.loop_triangles], np.int32))
print("RACINES triangles", n0, "->", ntri)
argile = bpy.data.materials.new("Argile")
argile.use_nodes = True
b_ = next(n for n in argile.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
b_.inputs["Base Color"].default_value = (0.13, 0.125, 0.12, 1)  # argile au niveau de valeur de la pierre
b_.inputs["Roughness"].default_value = 0.6
if MODE == "co":  # couleur : brins teintés comme les bras de la chair vers leurs bouts (bordeaux-violet, crête lisse)
    b_.inputs["Base Color"].default_value = (0.040, 0.016, 0.024, 1)
    b_.inputs["Roughness"].default_value = 0.42
    if VAR == "J4":  # brins : bordeaux de la langue au départ → violet des bouts de bras (dégradé selon Z)
        nt_ = argile.node_tree
        tc_ = nt_.nodes.new("ShaderNodeTexCoord")
        sx_ = nt_.nodes.new("ShaderNodeSeparateXYZ")
        mr_ = nt_.nodes.new("ShaderNodeMapRange")
        mr_.inputs["From Min"].default_value, mr_.inputs["From Max"].default_value = 0.0, 0.40
        cr_ = nt_.nodes.new("ShaderNodeValToRGB")
        cr_.color_ramp.elements[0].color = (0.072, 0.020, 0.030, 1)  # bordeaux (sRVB ≈ 75, 40, 48)
        cr_.color_ramp.elements[1].color = (0.040, 0.020, 0.052, 1)  # violet sombre (sRVB ≈ 56, 40, 64)
        nt_.links.new(tc_.outputs["Object"], sx_.inputs["Vector"])
        nt_.links.new(sx_.outputs["Z"], mr_.inputs["Value"])
        nt_.links.new(mr_.outputs["Result"], cr_.inputs["Fac"])
        nt_.links.new(cr_.outputs["Color"], b_.inputs["Base Color"])
    MODE = "cy"
ob.data.materials.append(argile)
cam = sc.camera
cam34 = (cam.location.copy(), cam.rotation_euler.copy(), cam.data.lens, cam.data.type)
res34 = (sc.render.resolution_x, sc.render.resolution_y)
if MODE == "wb":
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "SINGLE"
    sh.single_color = (0.62, 0.60, 0.58)
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = True
    sc.render.film_transparent = True
else:
    sc.cycles.samples = 48
    sc.render.film_transparent = True
cadres = {}


# Cette méthode permet de placer une caméra orthographique (direction de visée, haut, centre, hauteur de cadre).
def ortho(vise, haut, centre, hauteur, rx=900, ry=1200):
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = hauteur
    cam.location = Vector(centre) - Vector(vise).normalized() * 30
    cam.rotation_euler = Vector(vise).to_track_quat("-Z", "Y").to_euler()
    q = Vector(vise).to_track_quat("-Z", "Y")
    cam.rotation_euler = q.to_euler()
    # le haut de l'image doit être `haut` : on corrige la rotation autour de l'axe de visée
    up_cam = q @ Vector((0, 1, 0))
    if up_cam.dot(Vector(haut)) < 0.99:
        ang = math.atan2(Vector(vise).normalized().dot(up_cam.cross(Vector(haut))), up_cam.dot(Vector(haut)))
        cam.rotation_euler.rotate_axis("Z", -ang)
    sc.render.resolution_x, sc.render.resolution_y = rx, ry


for vue in VUES:
    if MODE == "wb":  # 34r : même cadrage que 34, lumière studio tournée de 100° (rasante depuis la droite)
        sc.display.shading.use_world_space_lighting = vue == "34r"
        sc.display.shading.studiolight_rotate_z = math.radians(100) if vue == "34r" else 0.0
    if vue in ("34", "34z", "34r"):
        cam.location, cam.rotation_euler, cam.data.lens, cam.data.type = cam34
        f = 2.0  # double résolution : le gros plan au cadrage du ×3 est recadré dans ce rendu
        sc.render.resolution_x, sc.render.resolution_y = round(res34[0] * f), round(res34[1] * f)
        if vue == "34z":  # gros plan : même caméra, cadre restreint à la jonction (border)
            sc.render.use_border = True
            sc.render.use_crop_to_border = True
            sc.render.border_min_x, sc.render.border_max_x = 0.30, 0.70
            sc.render.border_min_y, sc.render.border_max_y = 0.48, 0.80
    else:
        sc.render.use_border = False
        if vue == "face":
            ortho((0, 1, 0), (0, 0, 1), (0, 0, -0.12), 1.6)
        elif vue == "oeilmanche":  # de face, de l'œil (bas) au manche (haut)
            ortho((0, 1, 0), (0, 0, 1), (-0.03, 0, -0.62), 2.3)
        elif vue == "rasant":  # rasant à 20° de la face, depuis la droite : relief de la langue
            ortho((-math.cos(math.radians(20)), math.sin(math.radians(20)), 0), (0, 0, 1), (0, -0.1, -0.55), 2.0)
        elif vue == "dos":
            ortho((0, -1, 0), (0, 0, 1), (0, 0, -0.12), 1.6)
        elif vue == "profil":  # de droite (+X), un peu plongeant pour passer au-dessus du coin droit
            v_ = Vector((-math.cos(math.radians(20)), 0, -math.sin(math.radians(20))))
            ortho(v_, (0, 0, 1), (0, 0, 0.0), 1.6)
        elif vue == "profilg":
            v_ = Vector((math.cos(math.radians(20)), 0, -math.sin(math.radians(20))))
            ortho(v_, (0, 0, 1), (0, 0, 0.0), 1.6)
        cadres[vue] = {"ortho_scale": cam.data.ortho_scale, "loc": list(cam.location),
                       "matrice": [list(r) for r in cam.matrix_world], "rx": sc.render.resolution_x,
                       "ry": sc.render.resolution_y}
    sc.render.filepath = str(ICI / "controle" / f"jonction2_{VAR}_{MODE}_{vue}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", vue)
    sc.render.use_border = False
(ICI / "controle" / f"jonction2_{VAR}_cadres.json").write_text(json.dumps(cadres, indent=1), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(DOS_V / "racines.blend"))
print("FIN", ntri)
