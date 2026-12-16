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
BUDGET = int(E("CHAIR_TRIANGLES", "6950"))
GAIN = float(E("CHAIR_GAIN", "2.4"))  # gain d'albédo, calé sur l'éclairage de la lame
# texture de chair (reprise 3) : dossier contenant cartes/couleur.jpg, normales.jpg, rugosite.jpg (chair_textures.py)
# retenue (reprise 3) : T4 « Bloody Organ » (Textures Can, BlenderKit Royalty Free), motif d'un stud par répétition
# reprise 4 : T1 « Flesh » (Anand Vk) : fibres fines dans le sens du cordon, chair lisse et mouillée (T4 faisait croûte)
_T1 = os.path.join(ICI, "chair", "textures", "T1_3aade0d0")
TEXTURE = E("CHAIR_TEXTURE", _T1 if os.path.isdir(_T1) else "")
TEX_TUILE = float(E("CHAIR_TEX_TUILE", "1.0"))  # studs par répétition le long de la fibre (lisible au 3/4)
TEX_ETIRE = float(E("CHAIR_TEX_ETIRE", "2.0"))  # répétition plus serrée en travers (grain étiré le long de la fibre)
TEX_FORCE = float(E("CHAIR_TEX_FORCE", "0.5"))  # part du détail de couleur de la texture (0 : couleur mesurée seule)
TEX_NORMALES = float(E("CHAIR_TEX_NORMALES", "0.6"))
SORTIE = E("CHAIR_SORTIE_NOM", NOM)  # nom du .blend écrit (variantes de texture sur un même bourrelet)
SANS_DEB = E("CHAIR_SANS_DEBATTEMENT") == "1"

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
forme = json.load(open(os.path.join(ICI, "forme_mesh.json"), encoding="utf-8"))
xc, yc, zc = forme["globe"]["centre"]
R = forme["globe"]["rayon"]
d = np.load(os.path.join(DOS, "bourrelet_dense.npz"))
# œil enfoncé (étape 1B) : profondeur sous la face, lue dans bourrelet.json (0 avant l'étape 1B)
DEPTH = float(json.load(open(os.path.join(DOS, "bourrelet.json"), encoding="utf-8")).get("enfonce", 0.0))
v, f, c = d["verts"].astype(float), d["faces"], d["att"].astype(float)  # attributs : RVB, rugosité, fibre (travers, long)

from mathutils.kdtree import KDTree  # noqa: E402

monde = lambda a: np.c_[xc + a[:, 0], yc - a[:, 2], zc + a[:, 1]]  # u → X, v → Z, hauteur vers −Y (face de l'œil)
lineaire = lambda a: np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)  # sRVB → linéaire

# 1. couronne : champ de hauteur dense, décimé ; attributs repris du dense par plus proche voisin
vl, fl, cl = d["verts_l"].astype(float), d["faces_l"], d["att_l"].astype(float)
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
att.data.foreach_set("color", np.c_[lineaire(cols[:, :3]), np.ones(len(cols))].ravel())
me.attributes.new("Rugo", "FLOAT", "POINT").data.foreach_set("value", cols[:, 3])
me.attributes.new("Fib", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", np.c_[cols[:, 4], cols[:, 5], np.zeros(len(cols))].ravel())
# zone (étape 1B) : 1 sur la membrane (lisse, mouillée, sans texture de peau), 0 sur la paupière
me.attributes.new("Zone", "FLOAT", "POINT").data.foreach_set("value", cols[:, 6] if cols.shape[1] > 6 else np.zeros(len(cols)))
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
bm.to_mesh(me)
bm.free()
# UV « Fibres » : u = abscisse le long du cordon (ou du tour de la lèvre), v = décalage en travers ; la texture suit la chair
fib = np.zeros(len(me.vertices) * 3)
me.attributes["Fib"].data.foreach_get("vector", fib)
fib = fib.reshape(-1, 3)
uvl = me.uv_layers.new(name="Fibres")
vi = np.zeros(len(me.loops), int)
me.loops.foreach_get("vertex_index", vi)
uv = np.c_[fib[vi, 1] / TEX_TUILE, fib[vi, 0] * TEX_ETIRE / TEX_TUILE]
uvl.data.foreach_set("uv", uv.ravel())
# UV « Plan » (étape 4) : coordonnées dans le plan de la face (u = X − X centre, v = Z − Z centre) ramenées au cadre
# de la texture de fibres (plan.json) ; la projection sur le biseau ne touche pas X ni Z
if os.path.exists(os.path.join(DOS, "plan.json")):
    pl_ = json.load(open(os.path.join(DOS, "plan.json"), encoding="utf-8"))
    co_ = np.zeros(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co_)
    co_ = co_.reshape(-1, 3)[vi]
    uvp_ = me.uv_layers.new(name="Plan")
    uvp_.data.foreach_set("uv", np.c_[(co_[:, 0] - xc - pl_["u_min"]) / pl_["lu"], (co_[:, 2] - zc - pl_["v_min"]) / pl_["lv"]].ravel())
# veines (étape 2) : chaque sommet est reposé sur la surface réelle de la lame (biseau droit compris) à la même
# hauteur au-dessus d'elle ; près de l'œil la face est plane et rien ne bouge
if E("CHAIR_PROJETER", "1") == "1":
    with bpy.data.libraries.load(os.path.join(ICI, "miasma_forme.blend"), link=False) as (src_l, dst_l):
        dst_l.objects = ["Lame"]
    lame_ = dst_l.objects[0]
    sc.collection.objects.link(lame_)
    dg_ = bpy.context.evaluated_depsgraph_get()
    ev_ = lame_.evaluated_get(dg_)
    bm_l = bmesh.new()
    bm_l.from_mesh(ev_.to_mesh())
    bm_l.transform(ev_.matrix_world)
    bvh_l = BVHTree.FromBMesh(bm_l)
    n_dep = 0
    for vtx in me.vertices:
        h_ = yc - vtx.co.y
        hit = bvh_l.ray_cast(Vector((vtx.co.x, yc - 1.0, vtx.co.z)), Vector((0, 1, 0)), 2.0)
        if hit[0] is not None and abs(hit[0].y - yc) > 1e-4:
            vtx.co.y = hit[0].y - h_
            n_dep += 1
    print("PROJECTION sommets reposés sur le biseau", n_dep)
    ev_.to_mesh_clear()
    bm_l.free()
    bpy.data.objects.remove(lame_, do_unlink=True)
ob = bpy.data.objects.new("Bourrelet", me)
ob["oeil_enfonce"] = DEPTH  # lu par matiere_blender.py, qui enfonce l'œil d'autant
sc.collection.objects.link(ob)
for p in me.polygons:
    p.use_smooth = True
tris = sum(len(p.vertices) - 2 for p in me.polygons)
print(f"TRIANGLES Bourrelet {tris} (lèvre {len(fl)}, couronne {len(fc)}, dense {n0})")

# matière : Principled ; couleur = couleur mesurée par sommet × gain × détail de la texture de chair (couleur / couleur
# moyenne de la carte), rugosité par sommet × détail de la carte de rugosité, normales de la carte (UV « Fibres ») ;
# pas de diffusion sous la surface. Sans texture : couleur et rugosité par sommet seules.
m = bpy.data.materials.new("Chair")
m.use_nodes = True
nt = m.node_tree
b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
lk = nt.links.new
ca = nt.nodes.new("ShaderNodeVertexColor")
ca.layer_name = "Couleur"
ar = nt.nodes.new("ShaderNodeAttribute")
ar.attribute_name = "Rugo"
uvn = nt.nodes.new("ShaderNodeUVMap")
uvn.uv_map = "Fibres"


# Cette méthode permet de créer un nœud mathématique (opération, entrées) et de renvoyer sa sortie.
def op(o, a_, b_):
    n_ = nt.nodes.new("ShaderNodeMath")
    n_.operation = o
    for i_, v_ in enumerate((a_, b_)):
        if isinstance(v_, (int, float)):
            n_.inputs[i_].default_value = v_
        else:
            lk(v_, n_.inputs[i_])
    return n_.outputs[0]


# Cette méthode permet de charger une carte de la texture (si elle existe) dans un nœud image branché sur les UV « Fibres »
# et de renvoyer le nœud et la moyenne de ses pixels (canaux RVB, espace du nœud).
def carte(nom, couleur):
    f = os.path.join(TEXTURE, "cartes", nom + ".jpg")
    if not TEXTURE or not os.path.exists(f):
        return None, None
    im = bpy.data.images.load(f)
    im.colorspace_settings.name = "sRGB" if couleur else "Non-Color"
    px = np.zeros(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(px)
    rgb = px.reshape(-1, 4)[:, :3]
    if couleur:  # les pixels d'une image 8 bits sont lus en sRVB : moyenne prise en linéaire, comme le nœud
        rgb = lineaire(rgb)
    moy = rgb.mean(0)
    n_ = nt.nodes.new("ShaderNodeTexImage")
    n_.image = im
    lk(uvn.outputs["UV"], n_.inputs["Vector"])
    return n_, moy


az = nt.nodes.new("ShaderNodeAttribute")
az.attribute_name = "Zone"
peau = op("SUBTRACT", 1.0, az.outputs["Fac"])  # 1 sur la paupière, 0 sur la membrane
RIDES = float(E("CHAIR_RIDES", "0"))  # force des rides en travers de la paupière (relief du matériau)
RIDES_PROF = float(E("CHAIR_RIDES_PROF", "0.6"))  # assombrissement rouge des creux de rides
RIDES_N = float(E("CHAIR_RIDES_N", "160"))  # rides sur le tour (espacement moyen 0,017 à r 0,45)
VAISS = float(E("CHAIR_VAISSEAUX", "0"))  # petits vaisseaux rouges peints sur la paupière (0 à 1)
tc, mc = carte("couleur", True)
tr_, mr = carte("rugosite", False)
tn, _ = carte("normales", False)
base = nt.nodes.new("ShaderNodeVectorMath")
base.operation = "SCALE"
lk(ca.outputs["Color"], base.inputs[0])
base.inputs["Scale"].default_value = GAIN
coul = base.outputs["Vector"]
if tc:
    # détail en luminance seule (luminance / luminance moyenne), ramené vers 1 selon la force : la teinte reste celle
    # mesurée sur l'image (lèvre beige, pli rouge, cordons bordeaux), la texture n'apporte que le grain et les taches
    lum = nt.nodes.new("ShaderNodeRGBToBW")
    lk(tc.outputs["Color"], lum.inputs["Color"])
    l_moy = float(0.2126 * mc[0] + 0.7152 * mc[1] + 0.0722 * mc[2])
    k_c = op("ADD", op("MULTIPLY", op("MULTIPLY", op("SUBTRACT", op("DIVIDE", lum.outputs["Val"], l_moy), 1.0), TEX_FORCE), peau), 1.0)
    mul = nt.nodes.new("ShaderNodeVectorMath")
    mul.operation = "SCALE"
    lk(coul, mul.inputs[0])
    lk(k_c, mul.inputs["Scale"])
    coul = mul.outputs["Vector"]
lk(coul, b.inputs["Base Color"])
rug = ar.outputs["Fac"]
if tr_:
    k_r = op("ADD", op("MULTIPLY", op("MULTIPLY", op("SUBTRACT", op("DIVIDE", tr_.outputs["Color"], float(mr.mean())), 1.0), TEX_FORCE), peau), 1.0)
    rug = op("MULTIPLY", rug, k_r)
cl_ = nt.nodes.new("ShaderNodeClamp")
lk(rug, cl_.inputs["Value"])
lk(cl_.outputs["Result"], b.inputs["Roughness"])
nrm = None
if tn:
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.uv_map = "Fibres"
    lk(op("MULTIPLY", peau, TEX_NORMALES), nm.inputs["Strength"])  # pas de grain de peau sur la membrane
    lk(tn.outputs["Color"], nm.inputs["Color"])
    nrm = nm.outputs["Normal"]
if RIDES > 0:
    # rides fines en travers de la paupière (radiales autour de l'œil) : angle autour du centre, ~90 rides, phase
    # déformée par un bruit lent (irrégulières), amplitude modulée ; relief par Bump, nul sur la membrane
    af = nt.nodes.new("ShaderNodeAttribute")
    af.attribute_name = "Fib"
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    lk(af.outputs["Vector"], sep.inputs["Vector"])
    ang = op("ARCTAN2", sep.outputs["Y"], sep.outputs["X"])
    bn = nt.nodes.new("ShaderNodeTexNoise")
    bn.inputs["Scale"].default_value = 5.0
    lk(af.outputs["Vector"], bn.inputs["Vector"])
    # sillons étroits (rides) : creux là où le sinus vaut −1 ; phase déformée (espacement irrégulier 0,010 à 0,025)
    bn.inputs["Scale"].default_value = 2.5  # déformation lente : espacement très irrégulier
    phase = op("ADD", op("MULTIPLY", ang, RIDES_N), op("MULTIPLY", bn.outputs["Fac"], 22.0))
    sillon_r = op("POWER", op("MULTIPLY", op("SUBTRACT", 1.0, op("SINE", phase, 0.0)), 0.5), float(E("CHAIR_RIDES_POW", "7")))
    bn2 = nt.nodes.new("ShaderNodeTexNoise")
    bn2.inputs["Scale"].default_value = 9.0
    lk(af.outputs["Vector"], bn2.inputs["Vector"])
    prof = op("ADD", op("MULTIPLY", op("POWER", bn2.outputs["Fac"], 2.0), 2.2), 0.25)  # certaines bien plus profondes
    # rides interrompues : plages où elles existent (bruit seuillé), le reste de la peau reste lisse
    bn4 = nt.nodes.new("ShaderNodeTexNoise")
    bn4.inputs["Scale"].default_value = 7.0
    lk(af.outputs["Vector"], bn4.inputs["Vector"])
    couv = nt.nodes.new("ShaderNodeMapRange")
    lk(bn4.outputs["Fac"], couv.inputs["Value"])
    s0 = float(E("CHAIR_RIDES_SEUIL", "0.5"))
    couv.inputs["From Min"].default_value, couv.inputs["From Max"].default_value = s0, s0 + 0.08
    g_r = op("MULTIPLY", op("MULTIPLY", op("MULTIPLY", sillon_r, prof), peau), couv.outputs["Result"])
    haut_r = op("MULTIPLY", g_r, -1.0)
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = RIDES
    bump.inputs["Distance"].default_value = 0.003
    lk(haut_r, bump.inputs["Height"])
    # creux des rides rouge sombre
    mx = nt.nodes.new("ShaderNodeMixRGB")
    nc = nt.nodes.new("ShaderNodeClamp")
    lk(op("MULTIPLY", g_r, RIDES_PROF), nc.inputs["Value"])
    lk(nc.outputs["Result"], mx.inputs["Fac"])
    lk(coul, mx.inputs["Color1"])
    mx.inputs["Color2"].default_value = tuple(float(x) for x in E("CHAIR_RIDES_COUL", "0.12,0.012,0.016").split(",")) + (1,)
    coul = mx.outputs["Color"]
    if VAISS > 0:  # petits vaisseaux : bords d'un pavage de Voronoï, gardés par plages (bruit), fins et rouges
        vo = nt.nodes.new("ShaderNodeTexVoronoi")
        vo.feature = "DISTANCE_TO_EDGE"
        vo.inputs["Scale"].default_value = 16.0
        lk(af.outputs["Vector"], vo.inputs["Vector"])
        fin = nt.nodes.new("ShaderNodeMapRange")
        lk(vo.outputs["Distance"], fin.inputs["Value"])
        fin.inputs["From Min"].default_value, fin.inputs["From Max"].default_value = 0.0, float(E("CHAIR_VAISS_LARG", "0.035"))
        fin.inputs["To Min"].default_value, fin.inputs["To Max"].default_value = 1.0, 0.0
        bn3 = nt.nodes.new("ShaderNodeTexNoise")
        bn3.inputs["Scale"].default_value = 4.0
        lk(af.outputs["Vector"], bn3.inputs["Vector"])
        plage = nt.nodes.new("ShaderNodeMapRange")
        lk(bn3.outputs["Fac"], plage.inputs["Value"])
        p0 = float(E("CHAIR_VAISS_PLAGE", "0.5"))
        plage.inputs["From Min"].default_value, plage.inputs["From Max"].default_value = p0, p0 + 0.12
        mv = nt.nodes.new("ShaderNodeMixRGB")
        nv = nt.nodes.new("ShaderNodeClamp")
        lk(op("MULTIPLY", op("MULTIPLY", fin.outputs["Result"], plage.outputs["Result"]), op("MULTIPLY", peau, VAISS)), nv.inputs["Value"])
        lk(nv.outputs["Result"], mv.inputs["Fac"])
        lk(coul, mv.inputs["Color1"])
        mv.inputs["Color2"].default_value = tuple(float(x) for x in E("CHAIR_VAISS_COUL", "0.22,0.008,0.013").split(",")) + (1,)
        coul = mv.outputs["Color"]
    lk(coul, b.inputs["Base Color"])
    if nrm is not None:
        lk(nrm, bump.inputs["Normal"])
    nrm = bump.outputs["Normal"]
FIB = os.path.join(DOS, "fibres.png")
if os.path.exists(FIB) and E("CHAIR_FIBRES", "1") == "1":
    # étape 4 : fibres (chair4.py) dans le plan de la face, UV « Plan » ; R = relief (0 sillon, 1 crête), G = masque
    # (0 sur la membrane). Sillons plus sombres, crêtes plus claires et plus lisses : reflets en traits le long des fibres
    PLAN = json.load(open(os.path.join(DOS, "plan.json"), encoding="utf-8"))
    tf = nt.nodes.new("ShaderNodeTexImage")
    tf.image = bpy.data.images.load(FIB)
    tf.image.colorspace_settings.name = "Non-Color"
    tf.extension = "EXTEND"
    uvp = nt.nodes.new("ShaderNodeUVMap")
    uvp.uv_map = "Plan"
    lk(uvp.outputs["UV"], tf.inputs["Vector"])
    sp = nt.nodes.new("ShaderNodeSeparateColor")
    lk(tf.outputs["Color"], sp.inputs["Color"])
    rel = op("MULTIPLY", op("SUBTRACT", sp.outputs[0], 0.5), sp.outputs[1])  # −0,5 à 0,5, nul hors chair
    mulc = nt.nodes.new("ShaderNodeVectorMath")
    mulc.operation = "SCALE"
    lk(coul, mulc.inputs[0])
    # étape 5 : canal B = crête des bras (1 au milieu, 0 au pied) : plus claire (× 1 + CRETE_COUL) et plus lisse au milieu,
    # le flanc s'assombrit un peu ; le reflet se pose en trait fin sur l'arête
    cr2 = op("POWER", sp.outputs[2], 2.0)
    k_cr = op("ADD", op("MULTIPLY", cr2, float(E("CHAIR_CRETE_COUL", "3.5"))), op("MULTIPLY", op("SUBTRACT", 1.0, sp.outputs[2]), -0.4))
    k_cr = op("ADD", 1.0, op("MULTIPLY", k_cr, op("GREATER_THAN", sp.outputs[2], 0.001)))
    lk(op("MULTIPLY", op("ADD", 1.0, op("MULTIPLY", rel, 2 * float(E("CHAIR_FIB_COUL", "0.5")))), k_cr), mulc.inputs["Scale"])
    coul = mulc.outputs["Vector"]
    lk(coul, b.inputs["Base Color"])
    cl2 = nt.nodes.new("ShaderNodeClamp")
    rug_cr = op("MULTIPLY", op("POWER", sp.outputs[2], 4.0), float(E("CHAIR_CRETE_RUG", "0.40")))
    lk(op("SUBTRACT", op("SUBTRACT", cl_.outputs["Result"], op("MULTIPLY", rel, float(E("CHAIR_FIB_RUG", "0.15")))), rug_cr), cl2.inputs["Value"])
    lk(cl2.outputs["Result"], b.inputs["Roughness"])
    CRX = os.path.join(DOS, "creux.png")
    if os.path.exists(CRX) and E("CHAIR_6", "0") == "1":
        # étape 6 (matière seule) : occlusion cuite (creux.png) vers un rouge-noir ; flancs des bras bordeaux sombre ;
        # filet de crête gris-rosé désaturé ; vernis (coat) très lisse sur la seule ligne de crête (reflets fins)

        # Cette méthode permet de mélanger deux couleurs (prises ou tuples) selon un facteur, en mode donné.
        def mix6(fac, a_, b_, mode="MIX"):
            n_ = nt.nodes.new("ShaderNodeMix")
            n_.data_type, n_.blend_type = "RGBA", mode
            for s_, v_ in ((n_.inputs[0], fac), (n_.inputs[6], a_), (n_.inputs[7], b_)):
                if isinstance(v_, tuple):
                    s_.default_value = (*v_, 1.0)
                elif isinstance(v_, (int, float)):
                    s_.default_value = v_
                else:
                    lk(v_, s_)
            return n_.outputs[2]

        t6 = nt.nodes.new("ShaderNodeTexImage")
        t6.image = bpy.data.images.load(CRX)
        t6.image.colorspace_settings.name = "Non-Color"
        t6.extension = "EXTEND"
        lk(uvp.outputs["UV"], t6.inputs["Vector"])
        bwn = nt.nodes.new("ShaderNodeSeparateColor")  # R = creux, G = éclats cuits (reprise 1)
        lk(t6.outputs["Color"], bwn.inputs["Color"])
        bras6 = op("GREATER_THAN", sp.outputs[2], 0.001)
        crete6 = sp.outputs[2]
        # flancs : teinte bordeaux plus sombre (× FLANC sur les bras, d'autant plus loin de la crête)
        k_fl = op("MULTIPLY", bras6, op("SUBTRACT", 1.0, op("POWER", crete6, 1.5)))
        coul = mix6(k_fl, coul, tuple(float(x) for x in E("CHAIR6_FLANC", "0.70,0.78,0.84").split(",")), "MULTIPLY")
        # creux : rouge-noir profond
        k_ao = op("MINIMUM", op("MULTIPLY", bwn.outputs[0], float(E("CHAIR6_K_AO", "0.95"))), 1.0)
        coul = mix6(k_ao, coul, tuple(float(x) for x in E("CHAIR6_CREUX", "0.010,0.0015,0.002").split(",")))
        # filet de crête : gris-rosé désaturé, fin (puissance élevée de la crête)
        k_f = op("MULTIPLY", op("MULTIPLY", op("POWER", crete6, float(E("CHAIR6_P_FILET", "4"))), bras6), float(E("CHAIR6_K_FILET", "1.0")))
        coul = mix6(k_f, coul, tuple(float(x) for x in E("CHAIR6_FILET", "0.36,0.27,0.28").split(",")))
        # éclats cuits : la couleur du filet monte vers un blanc rosé, avec une petite émission (l'éclat est dans la
        # texture ; en jeu il se lit comme un point clair sur la crête)
        k_e = op("MULTIPLY", bwn.outputs[1], float(E("CHAIR6_K_ECLAT", "0")))
        coul = mix6(op("MINIMUM", k_e, 1.0), coul, (0.85, 0.74, 0.76))
        lk(op("MULTIPLY", k_e, float(E("CHAIR6_ECLAT_EMISSION", "0"))), b.inputs["Emission Strength"])
        b.inputs["Emission Color"].default_value = (1.0, 0.86, 0.88, 1.0)
        lk(coul, b.inputs["Base Color"])
        # vernis sur la ligne de crête seule
        k_c = op("MULTIPLY", op("MULTIPLY", op("POWER", crete6, float(E("CHAIR6_P_VERNIS", "8"))), bras6), float(E("CHAIR6_VERNIS", "1.0")))
        lk(k_c, b.inputs["Coat Weight"])
        b.inputs["Coat Roughness"].default_value = float(E("CHAIR6_VERNIS_RUG", "0.03"))
        b.inputs["Coat IOR"].default_value = float(E("CHAIR6_VERNIS_IOR", "1.9"))  # reflets plus francs sur la crête
    bf = nt.nodes.new("ShaderNodeBump")
    bf.inputs["Strength"].default_value = float(E("CHAIR_FIB_FORCE", "1.0"))
    bf.inputs["Distance"].default_value = float(E("CHAIR_FIB_D", "0.008"))
    lk(rel, bf.inputs["Height"])
    if nrm is not None:
        lk(nrm, bf.inputs["Normal"])
    nrm = bf.outputs["Normal"]
if nrm is not None:
    lk(nrm, b.inputs["Normal"])
b.inputs["Specular IOR Level"].default_value = float(E("CHAIR_SPECULAIRE", "0.5"))
for im in bpy.data.images:
    im.pack()
me.materials.append(m)

# ── débattement : calotte et cornée tournées autour du centre du globe, contact avec la chair ──
OEIL = os.path.join(ICI, "oeil", "pose", "O3N1", "oeil_O3N1.blend")
with bpy.data.libraries.load(OEIL, link=False) as (src, dst):
    dst.objects = ["OeilIris", "OeilCornee"]
iris, cornee = dst.objects
M_OEIL = iris.matrix_basis.copy() @ Matrix.Translation((0, 0, -DEPTH))  # centre enfoncé (Z local sortant)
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
    rl_ = Matrix.Rotation(math.radians(alpha), 4, axe)
    for bp in pieces:
        b2 = bp.copy()
        if DEPTH > 0 and min((rl_ @ v.co).z for v in b2.verts) < DEPTH + 0.002:  # passe sous la face de la lame
            touche = True
        b2.transform(rot)
        if BVHTree.FromBMesh(b2).overlap(bvh_c):
            touche = True
        for vv in b2.verts:
            hit = bvh_c.find_nearest(vv.co, 0.5)
            if hit[0] is not None:
                dmin = min(dmin, hit[3])
        b2.free()
    return touche, dmin


LIMITE_LAME = 49.5 if DEPTH == 0 else 89  # œil enfoncé : le contact avec la face est testé dans contact()
dirs = {"haut": (Vector((1, 0, 0)), -1), "bas": (Vector((1, 0, 0)), 1), "gauche": (Vector((0, 1, 0)), -1), "droite": (Vector((0, 1, 0)), 1),
        "haut_gauche": (Vector((1, 1, 0)).normalized(), -1), "bas_droite": (Vector((1, 1, 0)).normalized(), 1),
        "haut_droite": (Vector((1, -1, 0)).normalized(), -1), "bas_gauche": (Vector((1, -1, 0)).normalized(), 1)}
# débattement retenu (CHAIR_DEB, défaut : le plus petit sans contact, par pas de 0,5°, plafonné à 49,5) ;
# marge à cette pose : distance cornée/calotte → chair (studs), et angle restant avant le contact avec la chair seule
# (sans tenir compte de la lame), par direction
deb, deb_chair, marge = {}, {}, {}
for nom, (axe, sg) in dirs.items():
    a = 0.0
    while not SANS_DEB and a < 89 and not contact(axe, sg * (a + 0.5))[0]:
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
           "gain": GAIN, "texture": TEXTURE, "tuile": TEX_TUILE, "force": TEX_FORCE}, open(os.path.join(DOS, "pose.json" if SORTIE == NOM else f"pose_{SORTIE}.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
for o in (iris, cornee):
    bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.outliner.orphans_purge(do_recursive=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(DOS, f"bourrelet_{SORTIE}.blend"), compress=True)
print("ECRIT", os.path.join(DOS, f"bourrelet_{SORTIE}.blend"))
