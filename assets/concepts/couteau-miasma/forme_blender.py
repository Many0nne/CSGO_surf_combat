# Étape 1 (#694) : assemble le couteau MIASMA dans Blender (sans interface) et fait les rendus Workbench.
# blender -b --factory-startup --python forme_blender.py -- <dossier couteau-miasma>
# Lit forme_mesh.json (forme_geo.py) ; écrit miasma_forme.blend et controle/etape1_rendu_*.png.
import json
import math
import sys
import time
from pathlib import Path

import bpy
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1])
OUT = ICI / "controle"
D = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
YAW_34 = float(sys.argv[sys.argv.index("--") + 2]) if len(sys.argv) > sys.argv.index("--") + 2 else 33.4
PITCH_34 = 3.0  # reprise 1 : 12° abaissait la pointe gauche de 30 px ; l'image est presque de niveau

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene


# Cette méthode permet de créer un matériau à couleur unie (couleur Workbench) lorsqu'on différencie les pièces.
def materiau(nom, rgb):
    m = bpy.data.materials.new(nom)
    m.diffuse_color = (*rgb, 1)
    return m


M_PIERRE = materiau("Pierre", (0.30, 0.30, 0.32))
M_TRANCHE = materiau("PierreTranche", (0.30, 0.30, 0.32))
M_DOS = materiau("PierreDos", (0.30, 0.30, 0.32))
M_BANDE = materiau("Bande", (0.30, 0.20, 0.14))
M_POIGNEE = materiau("Ame", (0.18, 0.15, 0.13))
M_POMMEAU = materiau("PierrePommeau", (0.30, 0.30, 0.32))
M_FANTOME = materiau("Fantome", (0.80, 0.80, 0.80))
M_PERSO = materiau("Perso", (0.25, 0.32, 0.45))


# Cette méthode permet de créer un objet maillé à partir de sommets/faces (plusieurs parties fusionnées si besoin).
def objet(nom, parts, mat):
    vs, fs = [], []
    for p in parts:
        o = len(vs)
        vs += [tuple(v) for v in p["verts"]]
        fs += [tuple(i + o for i in f) for f in p["faces"]]
    me = bpy.data.meshes.new(nom)
    me.from_pydata(vs, [], fs)
    me.validate()
    me.update()
    ob = bpy.data.objects.new(nom, me)
    sc.collection.objects.link(ob)
    ob.data.materials.append(mat)
    return ob


racine = bpy.data.objects.new("Miasma", None)
racine.empty_display_type = "ARROWS"
racine.empty_display_size = 0.5
sc.collection.objects.link(racine)

# Cette méthode permet d'appliquer un booléen exact (INTERSECT ou DIFFERENCE) d'un objet outil sur un objet, puis de
# supprimer l'outil.
def booleen(ob, outil, op):
    md = ob.modifiers.new("b", "BOOLEAN")
    md.operation = op
    md.solver = "EXACT"
    md.object = outil
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=md.name)
    bpy.data.objects.remove(outil)


# Cette méthode permet de construire la lame par plans explicites (reprise 3) : solide des faces ∩ prisme du contour,
# puis découpes (face du dessus de l'épaulement, entailles, encoches, marche, alvéole) par booléens exacts.
def lame_par_plans(lp):
    ob = objet("Lame", [lp["F"]], M_PIERRE)
    booleen(ob, objet("Contour", [lp["C"]], M_PIERRE), "INTERSECT")
    for c in lp["coupes"]:
        booleen(ob, objet(c["nom"], [c], M_PIERRE), "DIFFERENCE")
    al = lp["alveole"]
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=al["rayon"], location=al["centre"])
    booleen(ob, bpy.context.active_object, "DIFFERENCE")
    co = al["cone"]
    bpy.ops.mesh.primitive_cone_add(vertices=64, radius1=co["r_haut"], radius2=co["r_bas"],  # base (radius1) vers -Y
                                    depth=co["y_bas"] - co["y_haut"],
                                    location=(al["centre"][0], (co["y_bas"] + co["y_haut"]) / 2, al["centre"][2]),
                                    rotation=(math.radians(-90), 0, 0))
    booleen(ob, bpy.context.active_object, "DIFFERENCE")
    return ob


if "lame_biseaux" in D:
    # reprise 7 : lame entière jusqu'à la pointe virtuelle, biseaux plans, puis coupe du bout par booléen exact
    lb = D["lame_biseaux"]
    lame = objet("Lame", [lb], M_PIERRE)
    import bmesh as _bm  # noqa: E402

    _b = _bm.new()
    _b.from_mesh(lame.data)
    _bm.ops.remove_doubles(_b, verts=_b.verts, dist=1e-5)
    _bm.ops.recalc_face_normals(_b, faces=_b.faces)
    _b.to_mesh(lame.data)
    _b.free()
    if lb.get("coupe"):  # reprise 8 : sans coupe, pointe complète
        (gx, gz), (dx, dz) = lb["coupe"]
        cg, cd = Vector((gx, 0, gz)), Vector((dx, 0, dz))
        tg = (cd - cg).normalized()
        nb = Vector((tg.z, 0, -tg.x))  # perpendiculaire dans le plan de la face, vers le bas
        if nb.z > 0:
            nb = -nb
        coins = []
        for p_ in (cg - tg * 2, cd + tg * 2):
            for q_ in (p_, p_ + nb * 3):
                for y_ in (-1.0, 1.0):
                    coins.append(tuple(q_ + Vector((0, y_, 0))))
        me_c = bpy.data.meshes.new("CoupeBout")
        me_c.from_pydata(coins, [], [(0, 1, 3, 2), (4, 6, 7, 5), (0, 2, 6, 4), (1, 5, 7, 3), (0, 4, 5, 1), (2, 3, 7, 6)])
        me_c.validate()
        oc = bpy.data.objects.new("CoupeBout", me_c)
        sc.collection.objects.link(oc)
        _b = _bm.new()
        _b.from_mesh(me_c)
        _bm.ops.recalc_face_normals(_b, faces=_b.faces)
        _b.to_mesh(me_c)
        _b.free()
        booleen(lame, oc, "DIFFERENCE")
elif "lame_simple" in D:
    lame = objet("Lame", [D["lame_simple"]], M_PIERRE)
    import bmesh as _bm  # noqa: E402

    _b = _bm.new()
    _b.from_mesh(lame.data)
    _bm.ops.remove_doubles(_b, verts=_b.verts, dist=1e-5)
    _bm.ops.recalc_face_normals(_b, faces=_b.faces)
    _b.to_mesh(lame.data)
    _b.free()
elif "lame_plans" in D:
    lame = lame_par_plans(D["lame_plans"])
else:
    lame = objet("Lame", [D["objets"]["Lame"]], M_PIERRE)
lame.data.materials.clear()  # les booléens ajoutent les matériaux des outils
for m_ in (M_PIERRE, M_TRANCHE, M_DOS):
    lame.data.materials.append(m_)
# matériaux : 0 face avant, 1 tranches (faces presque perpendiculaires à Y), 2 dos (normales +Y)
for poly in lame.data.polygons:
    poly.material_index = 0
    if poly.normal.y > 0.99:
        poly.material_index = 2
    elif abs(poly.normal.y) < 0.35:
        poly.material_index = 1
poignee = objet("Poignee", D["objets"]["Poignee"]["parts"], M_POIGNEE)
bande = objet("Bande", [D["objets"]["Bande"]], M_BANDE)
pommeau = objet("Pommeau", [D["objets"]["Pommeau"]], M_POMMEAU)
for ob in (lame, poignee, bande, pommeau):
    ob.parent = racine
    for p in ob.data.polygons:
        p.use_smooth = False
# pommeau et bande : lissage par angle pour la lecture des volumes (la lame reste en facettes)
for ob in (bande, poignee, pommeau):
    for p in ob.data.polygons:
        p.use_smooth = True

for nom, e in D["empties"].items():
    em = bpy.data.objects.new(nom, None)
    em.empty_display_type = "ARROWS"
    em.empty_display_size = 0.3
    em.location = e["loc"]
    em.rotation_euler = [math.radians(a) for a in e["rot"]]
    em.parent = racine
    sc.collection.objects.link(em)
# origines : la lame et les pièces au repère de l'arme (axe de poignée, jonction) ; le pommeau à sa base
pommeau_base = Vector((0, 0, D["info"]["Z_pom"]))
me = pommeau.data
for v in me.vertices:
    v.co -= pommeau_base
pommeau.location = pommeau_base

g = D["globe"]
gc = Vector(g["centre"])
# ── contrôle de planéité (avant le bevel) : facettes = faces voisines de même normale (< 0,5°) ; alvéole à part ──
import bmesh  # noqa: E402

bm = bmesh.new()
bm.from_mesh(lame.data)
bm.faces.ensure_lookup_table()
R_AL = D["lame_plans"]["alveole"]["rayon"] if "lame_plans" in D else 0
vu, facettes = set(), []
for f in bm.faces:
    if f.index in vu:
        continue
    pile, grp = [f], []
    vu.add(f.index)
    while pile:
        g_ = pile.pop()
        grp.append(g_)
        for e in g_.edges:
            for h in e.link_faces:
                if h.index not in vu and h.normal.angle(f.normal, 9) < math.radians(0.5):
                    vu.add(h.index)
                    pile.append(h)
    facettes.append(grp)
planeite = []
n_courbes = 0
for grp in facettes:
    pts = {v.index: v.co.copy() for f in grp for v in f.verts}
    cen = sum(pts.values(), Vector()) / len(pts)
    surf = sum(f.calc_area() for f in grp)
    if all(abs((v - gc).length - R_AL) < 0.01 for v in pts.values()) or (
            surf < 0.01 and all(math.hypot(v.x - gc.x, v.z - gc.z) < 0.41 for v in pts.values())):
        n_courbes += 1  # alvéole (sphère, cône) : surface courbe, hors contrôle
        continue
    nrm = grp[0].normal
    dev = max(abs((v - cen).dot(nrm)) for v in pts.values())
    planeite.append((dev, surf, len(grp), tuple(round(c, 3) for c in nrm), tuple(round(c, 2) for c in cen)))
planeite.sort(reverse=True)
with open(OUT / "etape1_planeite.txt", "w", encoding="utf-8") as fh:
    fh.write("écart max (stud) | aire (stud²) | faces | normale | centre\n")
    for row in planeite:
        fh.write(f"{row[0]:.6f} | {row[1]:.4f} | {row[2]} | {row[3]} | {row[4]}\n")
print("PLANEITE facettes", len(planeite), "pire", planeite[0][0] if planeite else None, "courbes", n_courbes)
bm.free()
# alvéole : faces de la sphère et du cône lissées ; le reste en ombrage plat ; bevel fin sur les arêtes vives
for poly in lame.data.polygons:
    if math.hypot(poly.center.x - gc.x, poly.center.z - gc.z) < 0.42 and poly.normal.y > -0.9:
        poly.use_smooth = True
if "lame_simple" in D:
    # lame propre : ombrage lisse sur les bandes, arêtes vives (plis des biseaux, fils) au-delà de 20°
    _b = bmesh.new()
    _b.from_mesh(lame.data)
    for f_ in _b.faces:
        f_.smooth = True
    for e_ in _b.edges:
        e_.smooth = not (len(e_.link_faces) == 2 and e_.calc_face_angle(0) > math.radians(20))
    _b.to_mesh(lame.data)
    _b.free()
bev = lame.modifiers.new("Bevel", "BEVEL")
bev.width = 0.008
bev.segments = 1
bev.limit_method = "ANGLE"
bev.angle_limit = math.radians(25)
bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=g["rayon"], location=g["centre"])
fantome = bpy.context.active_object
fantome.name = "OeilFantome"
if g.get("demi"):
    # demi-sphère côté pupille (-Y), base plane posée sur la face
    _b = bmesh.new()
    _b.from_mesh(fantome.data)
    res = bmesh.ops.bisect_plane(_b, geom=_b.verts[:] + _b.edges[:] + _b.faces[:], plane_co=(0, 0, 0),
                                 plane_no=(0, 1, 0), clear_outer=True)
    bord = [e_ for e_ in _b.edges if len(e_.link_faces) == 1]
    bmesh.ops.edgenet_fill(_b, edges=bord)
    _b.to_mesh(fantome.data)
    _b.free()
fantome.data.materials.append(M_FANTOME)
for p in fantome.data.polygons:
    p.use_smooth = True
fantome.parent = racine
fantome.visible_shadow = False  # repère seulement : son ombre portée masquait le bas de lame dans l'aperçu

# triangles de l'arme (hors fantôme)
ntri = sum(sum(len(p.vertices) - 2 for p in ob.data.polygons) for ob in (lame, poignee, bande, pommeau))
print("TRIANGLES", ntri)

# ── rendu Workbench ──
try:
    sc.render.engine = "BLENDER_WORKBENCH"
except TypeError as e:
    print("moteurs :", e)
    raise
sh = sc.display.shading
sh.light = "STUDIO"
# lumière studio en espace monde, tournée pour venir du haut à gauche de la vue 3/4 (comme l'image)
sh.studio_light = "studio.sl"  # choisie sur planche (sonde) : plans de la face et tranche lisibles
sh.use_world_space_lighting = True
sh.studiolight_rotate_z = math.radians(-140)
sh.color_type = "MATERIAL"
sh.show_cavity = False
sh.cavity_type = "BOTH"
sh.curvature_ridge_factor = 1.0
sh.curvature_valley_factor = 1.0
sh.show_object_outline = False
sh.show_specular_highlight = False  # le reflet blanchissait toute la face au 3/4
sc.display.render_aa = "8"
sc.render.film_transparent = False
sh.background_type = "VIEWPORT"
sh.background_color = (0.05, 0.05, 0.06)
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"

cam_d = bpy.data.cameras.new("Cam")
cam = bpy.data.objects.new("Cam", cam_d)
sc.collection.objects.link(cam)
sc.camera = cam


# Cette méthode permet de rendre une vue (caméra ortho ou perspective) dans controle/<nom>.png et de chronométrer.
def rendu(nom, loc, rot=None, cible=None, ortho=None, focale=85, res=(864, 1152), transparent=False):
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    cam.constraints.clear()
    cam.location = loc
    if rot is not None:
        cam.rotation_euler = [math.radians(a) for a in rot]
    if cible is not None:
        d = Vector(cible) - Vector(loc)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam_d.type = "ORTHO"
        cam_d.ortho_scale = ortho
    else:
        cam_d.type = "PERSP"
        cam_d.lens = focale
    cam_d.clip_start, cam_d.clip_end = 0.01, 200
    sc.render.film_transparent = transparent
    sc.render.filepath = str(OUT / f"{nom}.png")
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    print(f"RENDU {nom} {time.time() - t0:.1f}s")


cf = D["camera_face"]
s = cf["s"]
xc = (cf["W"] / 2 - cf["x_axe_px"]) * s
zc = (cf["y_jonction_px"] - cf["H"] / 2) * s
scale_img = max(cf["W"], cf["H"]) * s
# 1. face à l'œil, ortho calée pixel pour pixel sur l'image redressée
rendu("etape1_rendu_face", (xc, -30, zc), rot=(90, 0, 0), ortho=scale_img)
# silhouette (alpha) sans le fantôme
fantome.hide_render = True
rendu("etape1_silhouette_face", (xc, -30, zc), rot=(90, 0, 0), ortho=scale_img, transparent=True)
fantome.hide_render = False
# 2. autre face (dos plan), miroir
rendu("etape1_rendu_dos", (-xc, 30, zc), rot=(90, 0, 180), ortho=scale_img)
# 3. tranches : côté dos (gauche) et côté fil (droite)
rendu("etape1_rendu_tranche_dos", (-30, 0, zc), rot=(90, 0, -90), ortho=scale_img)
rendu("etape1_rendu_tranche_fil", (30, 0, zc), rot=(90, 0, 90), ortho=scale_img)

# 4. trois-quarts : vue de gauche (côté dos) et d'un peu au-dessus, comme l'image
cible = Vector((0.0, 0.0, -1.2))


# Cette méthode permet de placer une caméra à une distance donnée, tournée de yaw vers la gauche et pitch vers le haut.
def orbite(yaw, pitch, dist, c=cible):
    y, p = math.radians(yaw), math.radians(pitch)
    return tuple(c + Vector((-math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p))) * dist)


import os  # noqa: E402

if os.environ.get("MIASMA_SONDE"):
    # sonde : 3/4 sous chaque lumière studio (espace vue), pour choisir celle qui vient du haut à gauche
    sh.use_world_space_lighting = True
    M_PIERRE.diffuse_color = M_TRANCHE.diffuse_color = M_DOS.diffuse_color = (0.3, 0.3, 0.32, 1)
    for nl in ("Default", "studio.sl", "paint.sl", "outdoor.sl"):
        sh.studio_light = nl
        for rz in (-140, -100, -60, 160):
            sh.studiolight_rotate_z = math.radians(rz)
            rendu(f"sonde_{nl[:5]}_{rz + 200:03d}", orbite(YAW_34, PITCH_34, 22, Vector((0, 0, -1.0))),
                  cible=Vector((0, 0, -1.0)), focale=180, res=(300, 500))
    sys.exit(0)
rendu("etape1_rendu_34", orbite(YAW_34, PITCH_34, 40), cible=cible, focale=180, res=(1200, 1600), transparent=True)
# vue « normales » : matcap de normales, ombrage plat → chaque plan est un aplat d'une seule couleur
_l, _sl, _ws = sh.light, sh.studio_light, sh.use_world_space_lighting
sh.light = "MATCAP"
sh.studio_light = "check_normal+y.exr"
rendu("etape1_normales_34", orbite(YAW_34, PITCH_34, 40), cible=cible, focale=180, res=(1200, 1600))
sh.light, sh.studio_light, sh.use_world_space_lighting = _l, _sl, _ws
# mesure de la tranche vue au trois-quarts : ortho, sans tangage, tranche en rouge, éclairage plat
sh.light = "FLAT"
M_TRANCHE.diffuse_color = (1, 0, 0, 1)
M_DOS.diffuse_color = (0, 0, 1, 1)
sh.show_cavity = False
rendu("etape1_mesure_tranche_34", orbite(YAW_34, 0, 40, Vector((0, 0, zc))), cible=Vector((0, 0, zc)),
      ortho=scale_img)
sh.light = "STUDIO"
sh.show_cavity = False
M_TRANCHE.diffuse_color = M_PIERRE.diffuse_color
M_DOS.diffuse_color = M_PIERRE.diffuse_color

# 5. gros plans
oc = Vector(g["centre"])
rendu("etape1_gp_creux_34", tuple(oc + Vector((-1.1, -2.6, 0.9))), cible=oc, focale=60, res=(900, 900))
rendu("etape1_gp_creux_profil", (-30, oc.y, oc.z), rot=(90, 0, -90), ortho=2.2, res=(900, 900))
fantome.hide_render = True
rendu("etape1_gp_creux_vide", tuple(oc + Vector((-0.9, -2.8, 0.7))), cible=oc, focale=60, res=(900, 900))
fantome.hide_render = False
pt = Vector(D["empties"]["Pointe"]["loc"])
rendu("etape1_gp_pointe", tuple(pt + Vector((-1.6, -2.4, -0.9))), cible=pt + Vector((0, 0, 0.35)), focale=60,
      res=(900, 900))
zb = (D["info"]["Z_pom"] + D["info"]["Z_lame_axe"]) / 2 + 0.3
rendu("etape1_gp_poignee", (-1.2, -3.2, zb + 0.6), cible=(0, 0, zb + 0.25), focale=55, res=(900, 1100))

# 6. échelle : personnage R15 en blocs (8,3 studs) à côté de l'arme debout sur son bout
H_JOUEUR = 8.3
k = H_JOUEUR / 5.0  # gabarit R15 en blocs : jambes 2, torse 2, tête 1 (hauteurs relatives)
z_sol = D["empties"]["Pointe"]["loc"][2] - 0.02
blocs = [  # (cx, cz, largeur, hauteur) en unités de gabarit, x relatif au centre du perso
    (-0.5, 1.0, 0.95, 2.0), (0.5, 1.0, 0.95, 2.0), (0, 3.0, 2.0, 2.0), (-1.5, 3.0, 0.95, 2.0), (1.5, 3.0, 0.95, 2.0),
    (0, 4.5, 1.1, 1.0),
]
x_perso = -4.6
for i, (bx, bz, bw, bh) in enumerate(blocs):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x_perso + bx * k, 0.6, z_sol + bz * k))
    cube = bpy.context.active_object
    cube.scale = (bw * k * 0.98, 1.0 * k * 0.5, bh * k * 0.98)
    cube.name = f"EchelleR15_{i}"
    cube.data.materials.append(M_PERSO)
hz = z_sol + H_JOUEUR / 2
rendu("etape1_echelle_r15", (-2.6, -60, hz), rot=(90, 0, 0), ortho=12.0, res=(1000, 1000))
for ob in [o for o in sc.objects if o.name.startswith("EchelleR15_")]:
    bpy.data.objects.remove(ob)



# ── 7. Aperçu éclairé du 3/4 (reprise 2) : EEVEE, pierre gris foncé uniforme, cuir brun foncé, lumière principale
# en haut à gauche de la vue + contre-jour léger, fond sombre. Résolution et échantillons réglés par MIASMA_APERCU.
# Cette méthode permet de donner à un matériau des nœuds Principled unis (couleur, rugosité) pour le rendu EEVEE.
def principled(m, rgb, rugo):
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = rugo
    try:
        bsdf.inputs["Specular IOR Level"].default_value = 0.15  # pierre mate : le reflet faussait la valeur des plans
    except KeyError:
        pass


# albédo uniforme de la pierre (reprise 4) : réglé pour que la clarté médiane de la face tombe à ±10 % de l'image
# (calib_clarte.py) ; surchargeable par MIASMA_ALBEDO
ALB = float(os.environ.get("MIASMA_ALBEDO", "0.012"))


def apercu_34(res_h=864, echantillons=32):
    for m in (M_PIERRE, M_TRANCHE, M_DOS, M_POMMEAU):
        principled(m, (ALB, ALB, ALB * 1.06), 0.55)
    principled(M_BANDE, (0.022, 0.013, 0.009), 0.6)
    principled(M_POIGNEE, (0.04, 0.03, 0.025), 0.7)
    principled(M_FANTOME, (0.18, 0.18, 0.18), 0.5)
    moteurs = [i.identifier for i in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    sc.render.engine = next(m for m in moteurs if "EEVEE" in m)
    try:
        sc.eevee.taa_render_samples = echantillons
    except AttributeError:
        pass
    sc.world = bpy.data.worlds.new("FondApercu")
    sc.world.use_nodes = True
    fond = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
    fond.inputs["Color"].default_value = (0.004, 0.004, 0.005, 1)
    cpos = Vector(orbite(YAW_34, PITCH_34, 40))
    f = (cible - cpos).normalized()
    droite = f.cross(Vector((0, 0, 1))).normalized()
    haut_v = droite.cross(f)
    # reprise 5 : la lumière principale de l'image vient du haut à droite (reflet à droite de la ligne centrale,
    # chanfrein de la corne tourné vers le haut et la droite)
    for nom, d, force, angle in (("Cle", droite * 1.2 + haut_v * 1.5 - f * 0.7, 8.0, 2.0),
                                 ("ContreJour", -droite * 1.0 + haut_v * 0.5 + f * 0.3, 5.0, 2.0),
                                 ("Debouche", droite * 0.5 - f * 0.8, 0.35, 10.0)):
        ld = bpy.data.lights.new(nom, "SUN")
        ld.energy = force
        ld.angle = math.radians(angle)
        lo = bpy.data.objects.new(nom, ld)
        sc.collection.objects.link(lo)
        lo.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    sc.view_settings.view_transform = "Standard"
    largeur = round(res_h * 1200 / 1600)
    rendu("etape1_apercu_34", tuple(cpos), cible=cible, focale=180, res=(largeur, res_h), transparent=True)


if os.environ.get("MIASMA_APERCU"):
    h_, e_ = (int(v) for v in os.environ["MIASMA_APERCU"].split(","))
    apercu_34(h_, e_)

cam.hide_render = True
bpy.ops.wm.save_as_mainfile(filepath=str(ICI / "miasma_forme.blend"))
print("FIN")
