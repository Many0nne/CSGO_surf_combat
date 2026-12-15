# Jonction (#694), étape 1 : vue de face orthographique de l'arme assemblée (chair G_E1 + œil de H_N), cadrée sur la
# jonction et l'œil, pour y transposer le tracé de la référence en studs.
#   blender -b --factory-startup --python jonction1_face.py -- <dossier> <jonction.blend> [échantillons]
# Sortie : controle/jonction1_face.png et controle/jonction1_face_cadre.json (centre, échelle, repère Miasma).
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, BLEND = Path(ARGS[0]), ARGS[1]
ECH = int(ARGS[2]) if len(ARGS) > 2 else 32
bpy.ops.wm.open_mainfile(filepath=BLEND)
sc = bpy.context.scene
cam = sc.camera
# cadre : X de -1,35 à 1,35, Z de -1,9 à 1,7 (œil, jonction, PriseBasse et PriseHaute)
CX, CZ, HAUT, RX, RY = 0.0, -0.1, 3.6, 900, 1200
cam.data.type = "ORTHO"
cam.data.ortho_scale = HAUT  # dimension la plus grande (hauteur, image en portrait)
cam.data.sensor_fit = "AUTO"
cam.location = Vector((CX, -30.0, CZ))
cam.rotation_euler = (math.radians(90), 0.0, 0.0)  # regarde vers +Y : face de l'œil (−Y)
sc.render.resolution_x, sc.render.resolution_y = RX, RY
sc.render.resolution_percentage = 100
sc.cycles.samples = ECH
sc.render.filepath = str(ICI / "controle" / "jonction1_face.png")
bpy.ops.render.render(write_still=True)
mi = bpy.data.objects.get("Miasma")
cadre = {"cx": CX, "cz": CZ, "px_par_stud": RY / HAUT, "rx": RX, "ry": RY,
         "miasma": [list(r) for r in mi.matrix_world] if mi else None}
(ICI / "controle" / "jonction1_face_cadre.json").write_text(json.dumps(cadre, indent=1), encoding="utf-8")
print("FACE", cadre)
