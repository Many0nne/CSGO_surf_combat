# Chair, étape 1 (#694) : pose du bourrelet sur la face de l'œil. Blender sans interface :
#   blender -b --factory-startup --python chair_pose.py -- <dossier> <nom>
# Entrées : chair/<nom>/bourrelet_dense.npz (chair_bourrelet.py), forme_mesh.json (OeilCentre),
# oeil/pose/O3N1/oeil_O3N1.blend (calotte et cornée, pour le débattement).
# Sorties : chair/<nom>/bourrelet_<nom>.blend (objet Bourrelet, matière Chair), chair/<nom>/pose.json (triangles,
# débattement dans 8 directions, marge entre la cornée et la chair à la pose extrême).
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, NOM = ARGS[0], ARGS[1]
DOS = os.path.join(ICI, "chair", NOM)
E = os.environ.get
BUDGET = int(E("CHAIR_TRIANGLES", "2950"))
GAIN = float(E("CHAIR_GAIN", "2.4"))  # gain d'albédo, calé sur l'éclairage de la lame
RUGO = float(E("CHAIR_RUGOSITE", "0.26"))

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
forme = json.load(open(os.path.join(ICI, "forme_mesh.json"), encoding="utf-8"))
xc, yc, zc = forme["globe"]["centre"]
R = forme["globe"]["rayon"]
d = np.load(os.path.join(DOS, "bourrelet_dense.npz"))
v, f, c = d["verts"].astype(float), d["faces"], d["cols"].astype(float)

from mathutils.kdtree import KDTree  # noqa: E402

monde = lambda a: np.c_[xc + a[:, 0], yc - a[:, 2], zc + a[:, 1]]  # u → X, v → Z, hauteur vers −Y (face de l'œil)
lineaire = lambda a: np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)  # sRVB → linéaire

# 1. couronne : champ de hauteur dense, décimé ; couleurs reprises du dense par plus proche voisin
vl, fl, cl = d["verts_l"].astype(float), d["faces_l"], d["cols_l"].astype(float)
budget_c = BUDGET - len(fl)
me = bpy.data.meshes.new("Couronne")
me.from_pydata(monde(v).tolist(), [], f.tolist())
ob = bpy.data.objects.new("Couronne", me)
sc.collection.objects.link(ob)
bpy.context.view_layer.objects.active = ob
ob.select_set(True)
n0 = len(me.polygons)
md = ob.modifiers.new("Decime", "DECIMATE")
md.decimate_type = "COLLAPSE"
md.ratio = budget_c / n0
md.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier=md.name)
kd = KDTree(len(v))
for i, co in enumerate(monde(v)):
    kd.insert(co, i)
kd.balance()
vc = np.array([list(w.co) for w in ob.data.vertices])
cc = np.array([c[kd.find(co)[1]] for co in vc])
fc = np.array([list(p.vertices) for p in ob.data.polygons])
bpy.data.objects.remove(ob, do_unlink=True)

# 2. lèvre balayée + couronne, un seul objet
verts = np.r_[monde(vl), vc]
faces = np.r_[fl, fc + len(vl)]
cols = np.r_[cl, cc]
me = bpy.data.meshes.new("Bourrelet")
me.from_pydata(verts.tolist(), [], faces.tolist())
att = me.color_attributes.new("Couleur", "FLOAT_COLOR", "POINT")
att.data.foreach_set("color", np.c_[lineaire(cols), np.ones(len(cols))].ravel())
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
bm.to_mesh(me)
bm.free()
ob = bpy.data.objects.new("Bourrelet", me)
sc.collection.objects.link(ob)
for p in me.polygons:
    p.use_smooth = True
tris = sum(len(p.vertices) - 2 for p in me.polygons)
print(f"TRIANGLES Bourrelet {tris} (lèvre {len(fl)}, couronne {len(fc)}, dense {n0})")

# matière : Principled simple, couleur par sommet (lèvre beige, pli et gouttière rouges, cordons beige → bordeaux),
# surface humide et brillante ; pas de diffusion sous la surface
m = bpy.data.materials.new("Chair")
m.use_nodes = True
nt = m.node_tree
b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
ca = nt.nodes.new("ShaderNodeVertexColor")
ca.layer_name = "Couleur"
mul = nt.nodes.new("ShaderNodeMixRGB")
mul.blend_type = "MULTIPLY"
mul.inputs["Fac"].default_value = 1.0
mul.inputs["Color2"].default_value = (GAIN, GAIN, GAIN, 1)
nt.links.new(ca.outputs["Color"], mul.inputs["Color1"])
nt.links.new(mul.outputs["Color"], b.inputs["Base Color"])
b.inputs["Roughness"].default_value = RUGO
b.inputs["Specular IOR Level"].default_value = float(E("CHAIR_SPECULAIRE", "0.6"))
me.materials.append(m)

# ── débattement : calotte et cornée tournées autour du centre du globe, contact avec la chair ──
OEIL = os.path.join(ICI, "oeil", "pose", "O3N1", "oeil_O3N1.blend")
with bpy.data.libraries.load(OEIL, link=False) as (src, dst):
    dst.objects = ["OeilIris", "OeilCornee"]
iris, cornee = dst.objects
M_OEIL = iris.matrix_basis.copy()
bm_c = bmesh.new()
bm_c.from_mesh(me)
bvh_c = BVHTree.FromBMesh(bm_c)
pieces = []
for o in (iris, cornee):
    bp = bmesh.new()
    bp.from_mesh(o.data)
    pieces.append(bp)


# Cette méthode permet de dire si la calotte ou la cornée, tournées de alpha autour d'un axe local, touchent la chair,
# et de renvoyer aussi la plus petite distance entre leurs sommets et la chair.
def contact(axe, alpha):
    rot = M_OEIL @ Matrix.Rotation(math.radians(alpha), 4, axe)
    touche, dmin = False, 9.0
    for bp in pieces:
        b2 = bp.copy()
        b2.transform(rot)
        if BVHTree.FromBMesh(b2).overlap(bvh_c):
            touche = True
        for vv in b2.verts:
            hit = bvh_c.find_nearest(vv.co, 0.5)
            if hit[0] is not None:
                dmin = min(dmin, hit[3])
        b2.free()
    return touche, dmin


LIMITE_LAME = 49.5  # débattement de l'œil seul (contact avec la face de la lame)
dirs = {"haut": (Vector((1, 0, 0)), -1), "bas": (Vector((1, 0, 0)), 1), "gauche": (Vector((0, 1, 0)), -1), "droite": (Vector((0, 1, 0)), 1),
        "haut_gauche": (Vector((1, 1, 0)).normalized(), -1), "bas_droite": (Vector((1, 1, 0)).normalized(), 1),
        "haut_droite": (Vector((1, -1, 0)).normalized(), -1), "bas_gauche": (Vector((1, -1, 0)).normalized(), 1)}
# débattement retenu (CHAIR_DEB, défaut : le plus petit sans contact, par pas de 0,5°, plafonné à 49,5) ;
# marge à cette pose : distance cornée/calotte → chair (studs), et angle restant avant le contact avec la chair seule
# (sans tenir compte de la lame), par direction
deb, deb_chair, marge = {}, {}, {}
for nom, (axe, sg) in dirs.items():
    a = 0.0
    while a < 89 and not contact(axe, sg * (a + 0.5))[0]:
        a += 0.5
    deb_chair[nom] = a
    deb[nom] = min(a, LIMITE_LAME)
retenu = float(E("CHAIR_DEB", str(min(LIMITE_LAME, min(deb.values())))))
for nom, (axe, sg) in dirs.items():
    marge[nom] = {"studs": round(contact(axe, sg * retenu)[1], 4), "degres": round(deb_chair[nom] - retenu, 1)}
d_min = retenu
# marge angulaire : angle (depuis l'axe de la face) du point de chair le plus proche de l'axe parmi ceux que la cornée
# peut atteindre (à moins de 1,01 R du centre), moins le bord de la cornée (42°) et le débattement retenu
ctr = Vector((xc, yc, zc))
ang = [math.degrees(math.acos(max(-1, min(1, -(vv.co - ctr).normalized().y)))) for vv in bm_c.verts if R * 0.995 < (vv.co - ctr).length < R * 1.01]
print("DEBATTEMENT", deb, "RETENU", retenu, "MARGE", marge, "angle mini de la chair au contact du globe", round(min(ang), 1) if ang else None)
json.dump({"triangles": tris, "triangles_dense": n0, "debattement_deg": deb, "debattement_retenu": d_min, "contact_chair_seule_deg": deb_chair,
           "marge_studs_a_la_pose_extreme": marge, "angle_mini_chair_sur_globe_deg": round(min(ang), 1) if ang else None,
           "gain": GAIN, "rugosite": RUGO}, open(os.path.join(DOS, "pose.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
for o in (iris, cornee):
    bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.outliner.orphans_purge(do_recursive=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(DOS, f"bourrelet_{NOM}.blend"), compress=True)
print("ECRIT", os.path.join(DOS, f"bourrelet_{NOM}.blend"))
