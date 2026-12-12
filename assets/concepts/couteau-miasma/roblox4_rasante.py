# Préparation Roblox (#694), étape 4 : rendus Blender de la version basse avec cartes (roblox/miasma_roblox_cuit.blend,
# matières R_ : seulement les trois cartes) sous la même lumière rasante que le contrôle Studio (spot venant de -X) et aux
# mêmes cadrages (perspective, FOV vertical 40°, 1611 × 685), pour juger le sens du relief des cartes de normales dans
# Roblox par comparaison. Positions données dans le repère Roblox de l'arme, converties : Blender = (x, -z, y).
#   blender -b --factory-startup --python roblox4_rasante.py -- <dossier>   → roblox/controle4/B_rasante_<vue>.png
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1 :][0])
R = ICI / "roblox"
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
sc = bpy.context.scene
bpy.data.collections["Haut"].hide_render = True
bpy.data.collections["Bas"].hide_render = False
for o in sc.objects:
    if o.type == "LIGHT":
        o.hide_render = True
if sc.world and sc.world.use_nodes:
    bg = next((n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs["Strength"].default_value = 0.15
sc.render.engine = "CYCLES"
sc.cycles.samples = 64
sc.render.resolution_x, sc.render.resolution_y = 1611, 685
sc.render.film_transparent = True
cam = sc.camera
cam.data.type = "PERSP"
cam.data.sensor_fit = "VERTICAL"
cam.data.angle = math.radians(40)
b = lambda v: Vector((v[0], -v[2], v[1]))  # noqa: E731  (Roblox → Blender)
spot_d = bpy.data.lights.new("Rasante", "SPOT")
spot_d.energy = 60
spot_d.spot_size = math.radians(70)
spot = bpy.data.objects.new("Rasante", spot_d)
sc.collection.objects.link(spot)
# (nom, lumière, visée de la lumière, direction caméra, cible, hauteur de cadre) — repère Roblox, comme dans Studio
VUES = [("jonction", (-2.5, 0.4, 0.35), (0, 0.4, 0.15), (0, 0.05, 1), (0, 0.25, 0), 0.9),
        ("casse", (-2.5, -3.3, 0.35), (0.45, -3.3, 0.1), (0, 0, 1), (0.45, -3.3, 0), 1.6)]
for nom, lum, vise, d, cible, h in VUES:
    spot.location = b(lum)
    spot.rotation_euler = (b(vise) - b(lum)).to_track_quat("-Z", "Y").to_euler()
    pos = Vector(cible) + Vector(d).normalized() * (h * 1.37)
    cam.location = b(pos)
    cam.rotation_euler = (b(cible) - b(pos)).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = str(R / "controle4" / f"B_rasante_{nom}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU", nom)
