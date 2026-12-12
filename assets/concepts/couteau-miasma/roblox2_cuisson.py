# Préparation Roblox (#694), étape 2 : UV et cuisson des cartes de MIASMA depuis la version haute.
#   uv     : dépliage sans recouvrement (UV « UVRoblox », projection intelligente puis rangement, marges de 12 px à 1024)
#            de Lame, Chair, VeinesManche, Bande, Pommeau ; l'œil garde ses UV et ses cartes (sclère H_N, iris)
#            → roblox/miasma_roblox_uv.blend
#   cuire  : pour chaque pièce, cuisson « sélection vers active » depuis ses objets hauts (Cycles) : couleur de base
#            (diffuse, couleur seule), normales (tangentes, vert vers le haut : OpenGL, comme Roblox), rugosité ;
#            1024 px, marge de 8 px → roblox/cartes/<Piece>_<Couleur|Normales|Rugosite>.png ; puis chaque pièce basse
#            reçoit une matière « R_<Piece> » (Principled qui ne lit que ces trois cartes) → roblox/miasma_roblox_cuit.blend
#   blender -b --factory-startup --python roblox2_cuisson.py -- <dossier> uv
#   blender -b --factory-startup --python roblox2_cuisson.py -- <dossier> cuire [Piece,Piece]
import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, ETAPE = Path(ARGS[0]), ARGS[1]
R = ICI / "roblox"
CARTES = R / "cartes"
CARTES.mkdir(exist_ok=True)
TAILLE = 1024
# reprise de l'étape 2 : la lame en trois MeshParts (une carte 1024 chacune) pour la densité de près
PIECES = {"LameFace": ["Lame_H"], "LameDos": ["Lame_H"], "LameBords": ["Lame_H"], "Chair": ["Bourrelet_H"],
          "VeinesManche": ["VeinesManche_H"], "Bande": ["Bande_H", "Poignee_H"], "Pommeau": ["Pommeau_H"]}
LAMES = ("LameFace", "LameDos", "LameBords")
ANGLE_LAME = math.radians(15)  # arêtes entre le plat et les biseaux (composantes mesurées : plat face 8,28 stud², dos 7,81)
BANDE_PLAT = float(os.environ.get("ROBLOX_BANDE_PLAT", "0.5"))  # hauteur des bandes d'UV des plats de la lame
BANDE_LARGE = float(os.environ.get("ROBLOX_BANDE_LARGE", "0.7"))  # et largeur


# Cette méthode permet de couper la lame basse en LameFace (plat de la face de l'œil), LameDos (plat du dos) et LameBords
# (biseaux, tranches, cassures) le long des arêtes à plus de 15° lorsque l'on prépare les UV ; les normales de chaque coin
# sont figées avant la coupe (normales personnalisées), la jonction garde exactement l'ombrage de la lame entière.
def decouper_lame():
    lame = bpy.data.objects["Lame"]
    me = lame.data
    bm = bmesh.new()  # triangulée avant de figer les normales (la triangulation ne doit plus les toucher ensuite)
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bm.to_mesh(me)
    bm.free()
    me.normals_split_custom_set([tuple(c.vector) for c in me.corner_normals])
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    groupe, vu = {}, set()
    for f in bm.faces:
        if f.index in vu:
            continue
        pile, comp = [f], []
        vu.add(f.index)
        while pile:
            g = pile.pop()
            comp.append(g.index)
            for e in g.edges:
                if len(e.link_faces) == 2 and e.calc_face_angle(0) <= ANGLE_LAME:
                    for h in e.link_faces:
                        if h.index not in vu:
                            vu.add(h.index)
                            pile.append(h)
        aire = sum(bm.faces[i].calc_area() for i in comp)
        ny = sum(bm.faces[i].normal.y * bm.faces[i].calc_area() for i in comp) / max(aire, 1e-9)
        nom = "LameFace" if (aire > 1 and ny < -0.9) else ("LameDos" if (aire > 1 and ny > 0.9) else "LameBords")
        for i in comp:
            groupe[i] = nom
    bm.free()
    for nom in LAMES:
        ob = lame.copy()
        ob.data = me.copy()
        ob.name = ob.data.name = nom
        for c in lame.users_collection:
            c.objects.link(ob)
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if groupe[f.index] != nom], context="FACES")
        bm.to_mesh(ob.data)
        bm.free()
        print("LAME", nom, len(ob.data.polygons), "faces", round(sum(p.area for p in ob.data.polygons), 3), "stud²")
    bpy.data.objects.remove(lame, do_unlink=True)
# distance de la cage (le bas est au plus à 0,017 sous le haut et 0,005 au-dessus, mesures de l'étape 1)
# Lame, Bande, Pommeau : même géométrie en haut et en bas, cage quasi nulle (une cage de 0,01 dépassait l'épaisseur d'un
# tour de bande : les rayons touchaient le dessous du tour superposé, cuir assombri et taches noires)
# objets bas qui partagent la carte d'une pièce (joints à l'export) : l'âme de la bande
COMPAGNONS = {"Bande": ["BandeAme"]}
CAGE = {"LameFace": 0.003, "LameDos": 0.003, "LameBords": 0.003, "Chair": 0.03, "VeinesManche": 0.025, "Bande": 0.001, "Pommeau": 0.001}


# Cette méthode permet de rendre un seul objet actif et sélectionné (avec, en option, d'autres objets sélectionnés).
def activer(ob, autres=()):
    bpy.ops.object.mode_set(mode="OBJECT") if bpy.context.object and bpy.context.object.mode != "OBJECT" else None
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    for o in autres:
        o.select_set(True)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


# Cette méthode permet de déplier une pièce basse sans recouvrement lorsque ses anciennes UV ne servent plus :
# projection intelligente (66°), puis rangement des îlots avec rotation et marge.
def deplier(ob, compagnons=()):
    me = ob.data
    # triangulé d'abord : la carte de normales est cuite sur les triangles mêmes qui partent dans le FBX (mêmes tangentes)
    for o_ in (ob, *compagnons):
        bm = bmesh.new()
        bm.from_mesh(o_.data)
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.to_mesh(o_.data)
        bm.free()
    for c_ in compagnons:  # compagnon (âme de la bande) : dans la même carte, déplié et rangé avec la pièce
        while c_.data.uv_layers:
            c_.data.uv_layers.remove(c_.data.uv_layers[0])
        c_.data.uv_layers.new(name="UVRoblox")
    garde = ob.name == "VeinesManche" and "UVRoblox" in me.uv_layers  # bandes faites à la construction (roblox1_bas.py)
    for uvl_ in [u for u in me.uv_layers if not (garde and u.name == "UVRoblox")]:
        me.uv_layers.remove(uvl_)
    if not garde:
        me.uv_layers.new(name="UVRoblox")
    if ob.name == "Chair":
        # champ de hauteur posé sur la face : projection plane de face (X, Z), découpée en carreaux de 0,3 (le rangement
        # serre mieux des carreaux qu'un arbre clairsemé) ; les faces tournées vers l'arrière (sous un repli) à part
        co = np.zeros(len(me.vertices) * 3)
        me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        uvd = me.uv_layers["UVRoblox"].data
        for p in me.polygons:
            c = p.center
            dessous = p.normal.y > 0.0
            cle = (math.floor(c.x / 0.3), math.floor(c.z / 0.3), dessous)
            dx = cle[0] * 0.05 + (40 if dessous else 0)  # écart entre carreaux, le rangement les sépare ensuite
            dz = cle[1] * 0.05
            for li in p.loop_indices:
                v = co[me.loops[li].vertex_index]
                uvd[li].uv = ((-v[0] if dessous else v[0]) + dx, v[2] + dz)
    if ob.name in ("LameFace", "LameDos"):
        # plat de la lame : projection de face (X, Z ; le dos en miroir pour garder l'endroit), découpé en bandes
        # horizontales de BANDE_PLAT que le rangement emboîte (une seule île en forme de lame remplit mal un carré)
        sg = 1.0 if ob.name == "LameFace" else -1.0
        uvd = me.uv_layers["UVRoblox"].data
        # faces du plat entièrement cachées par la chair ou le globe (tous les coins couverts, vus de face et à ±35°) :
        # leurs texels ne se voient jamais, on leur donne le cinquième de la densité
        caches = set()
        if ob.name == "LameFace":
            arbres = []
            for nom_c in ("Chair", "OeilGlobe"):
                oc = bpy.data.objects[nom_c]
                arbres.append(BVHTree.FromPolygons([oc.matrix_world @ v.co for v in oc.data.vertices],
                                                   [tuple(p_.vertices) for p_ in oc.data.polygons]))
            dirs = [Vector((0, -1, 0)), Vector((0.57, -0.82, 0)), Vector((-0.57, -0.82, 0)), Vector((0, -0.82, 0.57)), Vector((0, -0.82, -0.57))]
            for p in me.polygons:
                pts = [ob.matrix_world @ me.vertices[i].co for i in p.vertices] + [ob.matrix_world @ p.center]
                if all(any(t_.ray_cast(q + d_ * 0.001, d_, 0.5)[0] is not None for t_ in arbres) for q in pts for d_ in dirs):
                    caches.add(p.index)
            print("LAMEFACE faces cachées par la chair", len(caches), round(sum(me.polygons[i].area for i in caches), 3), "stud²")
        for p in me.polygons:
            k = math.floor(p.center.z / BANDE_PLAT)
            j = math.floor(p.center.x / BANDE_LARGE)  # et en largeur : des pièces plus carrées s'emboîtent mieux
            ech, dz = (0.1, 30.0) if p.index in caches else (1.0, 0.0)
            for li in p.loop_indices:
                v = me.vertices[me.loops[li].vertex_index].co
                uvd[li].uv = ((sg * v.x + k * 5.0 + j * 0.3) * ech, (v.z + k * 0.2) * ech + dz)
    activer(ob, compagnons)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    if ob.name == "Bande":
        # bande enroulée : la projection superpose les tours ; coutures sur les arêtes vives (tranches), puis dépliage
        # conforme : chaque face de la bande se déroule en ruban
        # coutures seulement à la frontière face / tranche (attribut « tranche » des faces) : une règle d'angle (45°)
        # découpait les tours froissés du bas en centaines d'îlots de 2 à 4 px, noircis à la cuisson
        for o_ in (ob, *compagnons):
            bm_ = bmesh.from_edit_mesh(o_.data)
            lay = bm_.faces.layers.float.get("tranche")
            if lay is not None:
                for e in bm_.edges:
                    if len(e.link_faces) == 2 and (e.link_faces[0][lay] > 0.75) != (e.link_faces[1][lay] > 0.75):
                        e.seam = True
            bmesh.update_edit_mesh(o_.data)
        # et deux coupes verticales (plan Y = 0, côtés X > 0 et X < 0) : un ruban ne dépasse pas un demi-tour, il ne
        # peut plus se replier sur lui-même une fois déroulé
        for o_ in (ob, *compagnons):
            bm_ = bmesh.from_edit_mesh(o_.data)
            for e in bm_.edges:
                a, b = e.verts[0].co, e.verts[1].co
                if (a.y > 0) != (b.y > 0) and abs(a.y - b.y) > 1e-9:
                    t = a.y / (a.y - b.y)
                    if abs(a.x + (b.x - a.x) * t) > 0.02:
                        e.seam = True
                if math.floor(a.z / 0.15) != math.floor(b.z / 0.15):  # et tous les 0,15 en hauteur : rubans courts
                    e.seam = True
            bmesh.update_edit_mesh(o_.data)
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.004)
    elif not garde and ob.name not in ("Chair", "LameFace", "LameDos"):
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
        if ob.name == "LameBords":
            # rubans de biseau de 6 studs : l'île la plus longue fixe l'échelle de la carte ; tronçons de 0,6 en hauteur
            bpy.ops.object.mode_set(mode="OBJECT")
            uvd = me.uv_layers["UVRoblox"].data
            for p in me.polygons:
                k = math.floor(p.center.z / 0.6)
                for li in p.loop_indices:
                    uvd[li].uv = (uvd[li].uv[0] + k * 3.0, uvd[li].uv[1])
            bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.uv.select_all(action="SELECT")
    try:  # emboîtement des formes concaves (bandes de lame en trapèzes) si la version le permet
        bpy.ops.uv.pack_islands(rotate=True, rotate_method="ANY", margin=0.001 if ob.name in ("LameFace", "LameDos") else 0.004, shape_method="CONCAVE")
    except TypeError:
        bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")


if ETAPE == "uv":
    bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox.blend"))
    for lc in bpy.context.view_layer.layer_collection.children:
        lc.exclude = False
    decouper_lame()
    for nom in PIECES:
        deplier(bpy.data.objects[nom], [bpy.data.objects[c] for c in COMPAGNONS.get(nom, [])])
        print("UV", nom, len(bpy.data.objects[nom].data.polygons))
    bpy.ops.wm.save_as_mainfile(filepath=str(R / "miasma_roblox_uv.blend"))
    print("FIN")
    sys.exit(0)

# ── cuisson ──
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_uv.blend"))
sc = bpy.context.scene
for lc in bpy.context.view_layer.layer_collection.children:
    lc.exclude = False
for ob in bpy.data.objects:
    ob.hide_set(False)
    ob.hide_render = False
sc.render.engine = "CYCLES"
try:  # carte graphique si disponible, sinon processeur
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for typ in ("OPTIX", "CUDA", "HIP", "ONEAPI"):
        try:
            prefs.compute_device_type = typ
            prefs.get_devices()
            if any(d.type == typ for d in prefs.devices):
                for d in prefs.devices:
                    d.use = d.type == typ
                sc.cycles.device = "GPU"
                print("CYCLES", typ)
                break
        except TypeError:
            continue
except Exception as e:  # noqa: BLE001
    print("CYCLES processeur", e)
sc.render.bake.margin = 8
sc.render.bake.normal_space = "TANGENT"
sc.render.bake.normal_r, sc.render.bake.normal_g, sc.render.bake.normal_b = "POS_X", "POS_Y", "POS_Z"
choix = ARGS[2].split(",") if len(ARGS) > 2 else list(PIECES)
if os.environ.get("ROBLOX_SANS_AO") == "1":  # diagnostic : occlusion des matières coupée
    for m_ in bpy.data.materials:
        for n_ in (m_.node_tree.nodes if m_.use_nodes else []):
            if n_.type == "AMBIENT_OCCLUSION":
                n_.mute = True
PASSES = (("Couleur", "DIFFUSE", "sRGB", 64), ("Normales", "NORMAL", "Non-Color", 16), ("Rugosite", "ROUGHNESS", "Non-Color", 16))
# ROBLOX_PASSES=Couleur : seulement certaines cartes ; ROBLOX_SUFFIXE=_sansAO : écrites à côté (variante de diagnostic)
if os.environ.get("ROBLOX_PASSES"):
    PASSES = tuple(p for p in PASSES if p[0] in os.environ["ROBLOX_PASSES"].split(","))
SUFFIXE = os.environ.get("ROBLOX_SUFFIXE", "")


# Cette méthode permet de donner à une pièce basse une matière de cuisson neuve (un nœud image actif) lorsqu'elle
# partage encore ses matières avec la version haute.
def matiere_cuisson(ob, img):
    m = bpy.data.materials.get("Cuisson_" + ob.name) or bpy.data.materials.new("Cuisson_" + ob.name)
    m.use_nodes = True
    nt = m.node_tree
    for n in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
        nt.nodes.remove(n)
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = img
    nt.nodes.active = t
    ob.data.materials.clear()
    ob.data.materials.append(m)


# Lame, Bande, Pommeau : même géométrie que le haut et mêmes attributs (copies) → cuites directement avec leurs propres
# matières hautes, sans lancer de rayons vers une copie. Chair et VeinesManche : sélection vers active depuis le haut.
# la lame coupée en trois se cuit depuis la lame haute entière (projection) : cuite pièce par pièce, le nœud Bevel de la
# pierre (usure claire des arêtes) voyait chaque bord de coupe comme une arête et éclaircissait tout le biseau
IDENTIQUES = ("Bande", "Pommeau")
TOUS_HAUTS = [o for o in bpy.data.collections["Haut"].objects]
TOUS_BAS = [o for o in bpy.data.collections["Bas"].objects]


# Cette méthode permet de régler la scène vue par les rayons de cuisson (occlusion locale des matières) lorsque l'on cuit
# une pièce : la scène haute seule, sans la copie haute de la pièce si elle est cuite directement ; la pièce basse
# visible pour la cuisson mais transparente aux rayons quand elle est cuite depuis le haut.
def scene_cuisson(nom):
    direct = nom in IDENTIQUES
    bpy.data.collections["Haut"].hide_render = False  # masquée dans miasma_roblox.blend : la scène haute doit compter
    for o in TOUS_HAUTS:
        o.hide_render = direct and o.name in PIECES[nom]
    for o in TOUS_BAS:
        o.hide_render = o.name != nom
    low_ = bpy.data.objects[nom]
    for attr in ("visible_diffuse", "visible_glossy", "visible_transmission", "visible_volume_scatter", "visible_shadow"):
        setattr(low_, attr, direct)


# Cette méthode permet d'ajouter un nœud image actif dans chaque matière d'une pièce cuite directement (matières hautes
# partagées) et de les retirer ensuite.
def noeuds_image(ob, img, retirer=False):
    for m in {s.material for s in ob.material_slots if s.material}:
        nt = m.node_tree
        for n in [n for n in nt.nodes if n.name == "CuissonRoblox"]:
            nt.nodes.remove(n)
        if not retirer:
            t = nt.nodes.new("ShaderNodeTexImage")
            t.name = "CuissonRoblox"
            t.image = img
            nt.nodes.active = t


for nom in choix:
    low = bpy.data.objects[nom]
    hauts = [bpy.data.objects[h] for h in PIECES[nom]]
    direct = nom in IDENTIQUES
    scene_cuisson(nom)
    for suffixe, typ, espace, ech in PASSES:
        img = bpy.data.images.new(f"{nom}_{suffixe}", TAILLE, TAILLE, alpha=False, float_buffer=False)
        img.colorspace_settings.name = espace
        if direct:
            # les compagnons d'abord, la pièce en dernier, dans la même image (sans l'effacer) : la marge de 8 px de la
            # dernière cuisson déborde sur les îlots voisins, elle doit venir de la pièce visible (la bande), pas de l'âme
            for i_, o_ in enumerate([bpy.data.objects[c] for c in COMPAGNONS.get(nom, [])] + [low]):
                for b_ in TOUS_BAS:  # seul l'objet cuit est visible : l'occlusion « locale » voit les autres à la cuisson
                    b_.hide_render = b_ is not o_
                noeuds_image(o_, img)
                activer(o_)
                kw_ = {"type": typ, "use_selected_to_active": False, "margin": 8, "use_clear": i_ == 0}
                if typ == "DIFFUSE":
                    kw_["pass_filter"] = {"COLOR"}
                sc.cycles.samples = ech
                bpy.ops.object.bake(**kw_)
                noeuds_image(o_, img, retirer=True)
            kw = None
        else:
            matiere_cuisson(low, img)
            activer(low, hauts)
            kw = {"type": typ, "use_selected_to_active": True, "cage_extrusion": CAGE[nom], "max_ray_distance": CAGE[nom] * 3,
                  "margin": 8, "use_clear": True}
        if kw is not None:
            sc.cycles.samples = ech
            if typ == "DIFFUSE":
                kw["pass_filter"] = {"COLOR"}
            bpy.ops.object.bake(**kw)
        img.filepath_raw = str(CARTES / f"{nom}_{suffixe}{SUFFIXE}.png")
        img.file_format = "PNG"
        img.save()
        print("CUIT", nom, suffixe)

if SUFFIXE or os.environ.get("ROBLOX_PASSES"):  # variante ou cuisson partielle : cartes écrites, rien d'autre
    print("FIN")
    sys.exit(0)
for o in bpy.data.objects:  # visibilité rendue à tous (les rendus de comparaison basculent les collections)
    o.hide_render = False
    for attr in ("visible_diffuse", "visible_glossy", "visible_transmission", "visible_volume_scatter", "visible_shadow"):
        setattr(o, attr, True)
# matières de comparaison : Principled qui ne lit que les trois cartes
for nom in PIECES:
    low = bpy.data.objects[nom]
    m = bpy.data.materials.new("R_" + nom)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    imgs = {}
    for suffixe, _, espace, _ in PASSES:
        p = CARTES / f"{nom}_{suffixe}.png"
        if not p.exists():
            continue
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(str(p), check_existing=True)
        t.image.colorspace_settings.name = espace
        imgs[suffixe] = t
    if "Couleur" in imgs:
        nt.links.new(imgs["Couleur"].outputs["Color"], b.inputs["Base Color"])
    if "Rugosite" in imgs:
        nt.links.new(imgs["Rugosite"].outputs["Color"], b.inputs["Roughness"])
    if "Normales" in imgs:
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.uv_map = "UVRoblox"
        nt.links.new(imgs["Normales"].outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    low.data.materials.clear()
    low.data.materials.append(m)
    for c_ in COMPAGNONS.get(nom, []):
        bpy.data.objects[c_].data.materials.clear()
        bpy.data.objects[c_].data.materials.append(m)
bpy.ops.wm.save_as_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
json.dump({"pieces": choix, "taille": TAILLE, "cage": CAGE}, open(R / "cuisson.json", "w"), indent=1)
print("FIN")
