# Cette méthode permet de construire l'œil posé sur la face de la lame (étape 2b, #694) : OeilGlobe (demi-sphère
# exacte R 0,37, base plane fermée, fixe), OeilIris (calotte iris + pupille, pivot au centre de la sphère = OeilCentre)
# et OeilCornee (coque de A coupée, enfant de OeilIris), UV polaires, puis de mesurer le débattement de la calotte
# contre la lame, lorsqu'on remplace OeilFantome.
# blender -b --factory-startup --disable-autoexec --python oeil_pose.py -- <dossier_script> <V1|V2>
# Écrit oeil/pose/<V>/oeil_<V>.blend (objets en coordonnées monde, sans parent) et oeil/pose/<V>/pose.json.
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

_ARGS = sys.argv[sys.argv.index("--") + 1 :]
RACINE = _ARGS[0]
NOM = _ARGS[1] if len(_ARGS) > 1 else "O3N1"  # défaut : l'œil retenu (vaisseaux A, nappe N1)
DOSSIER = os.path.join(RACINE, "oeil", "pose", NOM)
FORME = json.load(open(os.path.join(RACINE, "forme_mesh.json"), encoding="utf-8"))
R = FORME["globe"]["rayon"]  # 0,37
THETA_CAL = 40.0  # calotte d'iris (même valeur que oeil_compose.THETA_CALOTTE)
THETA_COR = 42.0  # coupe de la cornée
DECOLLE = 1.004  # rayon de la calotte / R : au-dessus des facettes du globe (flèche des cordes < 0,4 %)
SEG_G, ANN_G = 40, 10  # globe : segments, anneaux sur 90°
SEG_C, ANN_C = 48, 8  # calotte : segments, anneaux sur 40°

bpy.ops.wm.open_mainfile(filepath=os.path.join(RACINE, "miasma_forme.blend"))
sc = bpy.context.scene
M_OEIL = sc.objects["OeilCentre"].matrix_world.copy()  # Z local = sortie de la face (−Y monde)
if os.environ.get("OEIL_X"):  # variante de position en X (œil étape 3 : −0,066 = sur l'axe du manche en vue 3/4)
    M_OEIL.translation.x = float(os.environ["OEIL_X"])
print("OEILCENTRE", tuple(round(v, 4) for v in M_OEIL.translation), "Z local monde", tuple(round(v, 3) for v in M_OEIL.to_3x3() @ Vector((0, 0, 1))))


# Cette méthode permet de donner à chaque coin d'un maillage (repère de l'œil, Z sortant) les UV polaires
# (rayon UV ∝ angle depuis l'axe, 0 à theta_max), lorsqu'on déplie une demi-sphère ou une calotte sans couture.
def uv_polaires(me, theta_max, nom="UVMap"):
    uv = me.uv_layers.new(name=nom)
    for p in me.polygons:
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            n = co.length or 1
            th = math.degrees(math.acos(max(-1, min(1, co.z / n))))
            phi = math.atan2(co.y, co.x)
            rho = min(th / theta_max, 1.0) * 0.5
            uv.data[li].uv = (0.5 + rho * math.cos(phi), 0.5 + rho * math.sin(phi))


# Cette méthode permet de construire une calotte sphérique (rayon r, demi-angle theta) en anneaux réguliers, pôle sur
# +Z, lorsqu'on veut une demi-sphère exacte ou une calotte qui épouse le globe.
def calotte(nom, r, theta, seg, ann, fermer_base=False):
    bm = bmesh.new()
    pole = bm.verts.new((0, 0, r))
    anneaux = []
    for i in range(1, ann + 1):
        t = math.radians(theta) * i / ann
        anneaux.append([bm.verts.new((r * math.sin(t) * math.cos(2 * math.pi * k / seg),
                                      r * math.sin(t) * math.sin(2 * math.pi * k / seg), r * math.cos(t)))
                        for k in range(seg)])
    for k in range(seg):
        bm.faces.new((pole, anneaux[0][k], anneaux[0][(k + 1) % seg]))
    for a, b in zip(anneaux[:-1], anneaux[1:]):
        for k in range(seg):
            bm.faces.new((a[k], b[k], b[(k + 1) % seg], a[(k + 1) % seg]))
    if fermer_base:
        bm.faces.new(list(reversed(anneaux[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(nom)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = len(p.vertices) < 5
    return me


# Cette méthode permet de créer un matériau à texture (couleur, alpha éventuel) sur les UV polaires.
def matiere_texture(nom, image, rugo, spec, alpha=False, emission=0.0):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Roughness"].default_value = rugo
    b.inputs["Specular IOR Level"].default_value = spec
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(image)
    t.image.pack()
    t.extension = "EXTEND"
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    if alpha:
        nt.links.new(t.outputs["Alpha"], b.inputs["Alpha"])
    if emission > 0:
        # émission faible de la couleur de la texture (lisible sous la clé rasante de la lame ; faisable en Roblox)
        nt.links.new(t.outputs["Color"], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = emission
    return m


# Cette méthode permet de créer la matière de cornée de M1 : transparent + reflet brillant pondéré par Fresnel.
def matiere_cornee():
    m = bpy.data.materials.new("OeilCornee")
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(n)
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    fr = nt.nodes.new("ShaderNodeFresnel")
    fr.inputs["IOR"].default_value = 1.376
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    gl = nt.nodes.new("ShaderNodeBsdfGlossy")
    gl.inputs["Roughness"].default_value = 0.03
    mx = nt.nodes.new("ShaderNodeMixShader")
    # reflet éteint près du bord coupé (42°) : sinon le bord rasant reflète le monde noir et dessine un pli sombre
    # sur la sclère quand l'iris tourne. Masque = cos de l'angle à l'axe (coordonnées objet), de cos 42° à cos 32°.
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nz = nt.nodes.new("ShaderNodeVectorMath")
    nz.operation = "NORMALIZE"
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = math.cos(math.radians(THETA_COR))
    mr.inputs["From Max"].default_value = math.cos(math.radians(THETA_COR - 10))
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(tc.outputs["Object"], nz.inputs[0])
    nt.links.new(nz.outputs["Vector"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    nt.links.new(fr.outputs[0], mul.inputs[0])
    nt.links.new(mr.outputs["Result"], mul.inputs[1])
    nt.links.new(mul.outputs[0], mx.inputs[0])
    nt.links.new(tr.outputs[0], mx.inputs[1])
    nt.links.new(gl.outputs[0], mx.inputs[2])
    nt.links.new(mx.outputs[0], out.inputs["Surface"])
    return m


def ntri(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


# ── OeilGlobe : demi-sphère exacte, base plane fermée sur la face ──
me_g = calotte("OeilGlobe", R, 90.0, SEG_G, ANN_G, fermer_base=True)
uv_polaires(me_g, 90.0)
me_g.materials.append(matiere_texture("OeilSclere", os.path.join(DOSSIER, "oeil_sclere.png"), 0.18, 0.5))
globe = bpy.data.objects.new("OeilGlobe", me_g)
sc.collection.objects.link(globe)
globe.matrix_world = M_OEIL

# ── OeilIris : calotte iris + pupille, décollée de 0,4 %, pivot au centre de la sphère ──
me_i = calotte("OeilIris", R * DECOLLE, THETA_CAL, SEG_C, ANN_C)
uv_polaires(me_i, THETA_CAL)
EMISSION_IRIS = float(os.environ.get("OEIL_EMISSION_IRIS", "0"))
mi = matiere_texture("OeilIris", os.path.join(DOSSIER, "oeil_iris.png"), 0.45, 0.2, alpha=True, emission=EMISSION_IRIS)
me_i.materials.append(mi)
iris = bpy.data.objects.new("OeilIris", me_i)
sc.collection.objects.link(iris)
iris.matrix_world = M_OEIL
iris.visible_shadow = False

# ── OeilCornee : coque de A (sans subdivision), coupée à 42°, enfant de OeilIris ──
dossier_a = os.path.join(RACINE, "oeil", "candidats", "A")
blend_a = next(f for f in os.listdir(dossier_a) if f.endswith(".blend"))
with bpy.data.libraries.load(os.path.join(dossier_a, blend_a), link=False) as (src, dst):
    dst.objects = ["Lens_01"]
lens = dst.objects[0]
sc.collection.objects.link(lens)
for md in lens.modifiers:
    if md.type == "SUBSURF":
        md.levels = md.render_levels = 1  # un niveau : bombé lisse sans dépasser le budget
dg = bpy.context.evaluated_depsgraph_get()
me_c = bpy.data.meshes.new_from_object(lens.evaluated_get(dg), depsgraph=dg)
me_c.transform(lens.matrix_world)
bpy.data.objects.remove(lens, do_unlink=True)
me_c.name = "OeilCornee"
me_c.materials.clear()
# repère de A (pupille vers −Y, globe R 0,01737) → repère de l'œil (pupille vers +Z, R 0,37) : rotation X −90°
me_c.transform(Matrix.Scale(1.003 * R / 0.01737, 4) @ Matrix.Rotation(math.radians(-90), 4, "X"))  # +0,3 % : jeu avec la calotte
bm = bmesh.new()
bm.from_mesh(me_c)
cz = math.cos(math.radians(THETA_COR))
hors = [f for f in bm.faces if any(v.co.normalized().z < cz for v in f.verts)]
bmesh.ops.delete(bm, geom=hors, context="FACES")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
bm.to_mesh(me_c)
bm.free()
avant_z = max(v.co.z for v in me_c.vertices)
r_min = min(v.co.length for v in me_c.vertices)
for p in me_c.polygons:
    p.use_smooth = True
me_c.materials.append(matiere_cornee())
cornee = bpy.data.objects.new("OeilCornee", me_c)
sc.collection.objects.link(cornee)
cornee.parent = iris
cornee.matrix_parent_inverse = Matrix.Identity(4)
cornee.visible_shadow = False
print(f"CORNEE pointe {avant_z / R:.3f} R, rayon mini {r_min / R:.4f} R (calotte {DECOLLE} R)")

tris = {"OeilGlobe": ntri(me_g), "OeilIris": ntri(me_i), "OeilCornee": ntri(me_c)}
tris["total"] = sum(tris.values())
print("TRIANGLES", tris)

# ── débattement : rotation de la calotte et de la cornée autour du centre, test de contact avec la lame ──
lame = sc.objects["Lame"]
dg = bpy.context.evaluated_depsgraph_get()
ev = lame.evaluated_get(dg)
me_l = ev.to_mesh()
bm_l = bmesh.new()
bm_l.from_mesh(me_l)
bm_l.transform(ev.matrix_world)
bvh_l = BVHTree.FromBMesh(bm_l)
ev.to_mesh_clear()
pieces = []
for me_, decal in ((me_i, Matrix.Identity(4)), (me_c, Matrix.Identity(4))):
    b = bmesh.new()
    b.from_mesh(me_)
    pieces.append(b)
# face de la lame sous l'œil : hauteur (Z local) des points de la lame près du bord de la demi-sphère
pts_bord = []
for k in range(36):
    a = 2 * math.pi * k / 36
    o = M_OEIL @ Vector((1.05 * R * math.cos(a), 1.05 * R * math.sin(a), 0.2))
    d = (M_OEIL.to_3x3() @ Vector((0, 0, -1))).normalized()
    hit = bvh_l.ray_cast(o, d, 1.0)
    if hit[0] is not None:
        pts_bord.append((M_OEIL.inverted() @ hit[0]).z)
print(f"FACE autour de l'œil : z local min {min(pts_bord):+.4f} max {max(pts_bord):+.4f} ({len(pts_bord)} rayons)")


# Cette méthode permet de dire si la calotte et la cornée, tournées de alpha autour d'un axe local, touchent la lame
# ou descendent sous le plan de la face (z local < 0).
def contact(axe, alpha):
    rot = Matrix.Rotation(math.radians(alpha), 4, axe)
    m = M_OEIL @ rot
    for b in pieces:
        b2 = b.copy()
        z_min = min((rot @ v.co).z for v in b2.verts)
        b2.transform(m)
        if z_min < 0.002 or BVHTree.FromBMesh(b2).overlap(bvh_l):
            b2.free()
            return True
        b2.free()
    return False


deb = {}
for nom_d, axe, signe in (("haut", Vector((1, 0, 0)), -1), ("bas", Vector((1, 0, 0)), 1),
                          ("gauche", Vector((0, 1, 0)), -1), ("droite", Vector((0, 1, 0)), 1)):
    a = 0.0
    while a < 89 and not contact(axe, signe * (a + 0.5)):
        a += 0.5
    deb[nom_d] = a
print("DEBATTEMENT", deb)

os.makedirs(DOSSIER, exist_ok=True)
for o in (globe, iris, cornee):
    o.select_set(True)
json.dump({"triangles": tris, "debattement_deg": deb, "theta_calotte": THETA_CAL, "theta_cornee": THETA_COR,
           "decolle": DECOLLE, "R": R, "pointe_cornee_R": avant_z / R,
           "axes": "OeilIris local : X → droite (+X monde), Y → haut (+Z monde), Z sortant ; haut = rotation X négative"},
          open(os.path.join(DOSSIER, "pose.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
# fichier de l'œil seul : on retire tout le reste
garde = {"OeilGlobe", "OeilIris", "OeilCornee"}
for o in list(bpy.data.objects):
    if o.name not in garde:
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.outliner.orphans_purge(do_recursive=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(DOSSIER, f"oeil_{NOM}.blend"), compress=True)
print("ECRIT", os.path.join(DOSSIER, f"oeil_{NOM}.blend"))
