# Cette méthode permet de régler le candidat E (œil procédural) vers la référence par ses seuls paramètres (couleurs
# du groupe `Eyeball`, vaisseaux), de réduire l'iris en mettant ses UV à l'échelle autour du centre de l'iris et de
# resserrer la cornée d'autant, lorsqu'on prépare M3 sans cuisson.
# blender -b --factory-startup --disable-autoexec <E.blend> --python oeil_m3.py -- <dossier_script>
import json
import math
import os
import sys

import bpy
from mathutils import Vector

RACINE = sys.argv[sys.argv.index("--") + 1]
DOSSIER = os.path.join(RACINE, "oeil", "assemblages", "M3")
os.makedirs(DOSSIER, exist_ok=True)
ECHELLE = float(os.environ.get("OEIL_M3_ECHELLE", str(0.62 / 0.52)))  # iris mesuré 0,62 → 0,52


# Cette méthode permet de convertir une couleur sRGB 0-255 en linéaire RVBA (entrées couleur des nœuds).
def lin(r, g, b):
    f = lambda c: (c / 255 / 12.92) if c / 255 <= 0.04045 else ((c / 255 + 0.055) / 1.055) ** 2.4
    return (f(r), f(g), f(b), 1.0)


# couleurs relevées sur la référence (profil de l'iris et sclère, cf. oeil_compose.py mesure)
REGLAGES = {
    "Iris Primary": lin(110, 80, 120),  # mauve (éclairci : la diffusion sous la surface l'assombrit)
    "Iris Secondary": lin(150, 120, 165),  # fibres lilas claires
    "Iris Tertiary": lin(102, 62, 45),  # ambre
    "Iris Dark Gaps": lin(30, 18, 26),
    "Splotches": lin(120, 70, 40),
    "Limbus Primary": lin(45, 26, 37),
    "Limbus Secondary": lin(25, 14, 20),
    "Scelera": lin(225, 200, 190),
    "Blood Vessels/SSS": lin(110, 12, 12),
    "Blood Vessels": 1.0,
    "Blood Vessels Coverage": 1.0,
    "Subsurface Scattering": 0.2,  # 0,65 d'origine : la diffusion rouge virait l'iris au rouge-brun
}

mat = bpy.data.materials["Eyeball"]
grp = next(n for n in mat.node_tree.nodes if n.type == "GROUP")
avant = {}
for cle, val in REGLAGES.items():
    s = grp.inputs[cle]
    avant[cle] = list(s.default_value) if hasattr(s.default_value, "__len__") else s.default_value
    s.default_value = val

# centre de l'iris en UV : moyenne des UV d'une couronne de coins entre 8° et 30° de l'axe de la pupille (+Z) ; le
# centre du maillage est troué (pupille géométrique), la couronne symétrique retombe sur le centre
globe = bpy.data.objects["Eyeball"]
me = globe.data
centre_obj = Vector((0, 0, 0))
uvl = me.uv_layers.active
pres = []
for p in me.polygons:
    for li in p.loop_indices:
        d = (me.vertices[me.loops[li].vertex_index].co - centre_obj).normalized()
        if math.cos(math.radians(30)) < d.z < math.cos(math.radians(8)):
            pres.append(uvl.data[li].uv.copy())
cu = sum(pres, Vector((0, 0))) / len(pres)
for d in uvl.data:
    d.uv = cu + (d.uv - cu) * ECHELLE

# cornée resserrée autour de l'axe (X, Y) d'autant ; son bord passe sous la surface du globe
cornee = bpy.data.objects["Cornea"]
cornee.scale.x /= ECHELLE
cornee.scale.y /= ECHELLE

for o in [o for o in bpy.data.objects if o.type == "LIGHT"]:
    bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(DOSSIER, "M3.blend"), compress=True)
json.dump({"centre_uv_iris": list(cu), "echelle_uv": ECHELLE, "reglages": {k: (list(v) if isinstance(v, tuple) else v) for k, v in REGLAGES.items()}, "origine": avant},
          open(os.path.join(DOSSIER, "reglages.json"), "w"), indent=1)
print("M3 centre uv", tuple(round(c, 4) for c in cu), "n", len(pres), "echelle", round(ECHELLE, 3))
