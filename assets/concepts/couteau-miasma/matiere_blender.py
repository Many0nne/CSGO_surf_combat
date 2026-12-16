# Étape 2 (#694) : matière du couteau MIASMA, variantes A (pierre grise) et B (obsidienne), rendu Cycles du 3/4,
# UV et cuisson des cartes de A en 1024 (couleur, rugosité, normales), aperçu de A avec les cartes cuites seules.
# blender -b --factory-startup --python matiere_blender.py -- <dossier couteau-miasma> [etapes: A,B,cuire]
# Lit miasma_forme.blend (forme gelée en reprise 5). Écrit controle/etape2_*.png, textures/*.png, miasma_matiere.blend.
import math
import os
import sys
import time
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI = Path(ARGS[0])
ETAPES = ARGS[1].split(",") if len(ARGS) > 1 else ["A", "B", "cuire"]
OUT = ICI / "controle"
TEX = ICI / "textures"
TEX.mkdir(exist_ok=True)
E = os.environ.get
# réglages surchargeables (calage sur les mesures de l'image)
FACE = float(E("MIASMA_FACE", "0.067"))  # albédo de la face (gris légèrement chaud)
ARETE = float(E("MIASMA_ARETE", "0.92"))  # albédo des arêtes usées
CLE, CJ = float(E("MIASMA_CLE", "1.6")), float(E("MIASMA_CJ", "1.4"))
ECH = int(E("MIASMA_ECH", "128"))
RES_H = int(E("MIASMA_RES", "1000"))

bpy.ops.wm.open_mainfile(filepath=str(ICI / "miasma_forme.blend"))
sc = bpy.context.scene
for ob in [o for o in sc.objects if o.type == "LIGHT" or o.name.startswith("EchelleR15")]:
    bpy.data.objects.remove(ob)
lame, bande, pommeau, poignee = (sc.objects[n] for n in ("Lame", "Bande", "Pommeau", "Poignee"))
# jonction (#694) : MIASMA_MANCHE = jonction/J3/manche.json (jonction3_manche.py) remplace la poignée (sans bague, col
# arrêté au haut de la lame) et la bande (descendue jusqu'à la lame) ; matériaux gardés
if E("MIASMA_MANCHE"):
    import json as _json

    _mj = _json.loads(Path(E("MIASMA_MANCHE")).read_text(encoding="utf-8"))
    for _ob, _cle in ((poignee, "Poignee"), (bande, "Bande")):
        _vs, _fs = [], []
        for _p in _mj[_cle]["parts"]:
            _o = len(_vs)
            _vs += _p["verts"]
            _fs += [[i + _o for i in f] for f in _p["faces"]]
        _me = bpy.data.meshes.new(_cle + "J")
        _me.from_pydata(_vs, [], _fs)
        for _m in _ob.data.materials:
            _me.materials.append(_m)
        for _poly in _me.polygons:
            _poly.use_smooth = True
        _ob.data = _me
    print("MANCHE remplacé", E("MIASMA_MANCHE"))
fantome = sc.objects["OeilFantome"]
fantome.visible_shadow = False
# œil posé (#694, étape œil) : MIASMA_OEIL = chemin de oeil/pose/<V>/oeil_<V>.blend (oeil_pose.py). L'œil remplace
# OeilFantome (supprimé) ; OeilGlobe et OeilIris deviennent enfants de Miasma. Par défaut : l'œil retenu
# oeil/pose/O3N1/oeil_O3N1.blend s'il existe, pupille en « regard caméra » au 3/4 (−3:−33,4) ; MIASMA_OEIL=aucun
# garde OeilFantome (rendu de la lame seule), MIASMA_OEIL_POSE_34=0:0 laisse la pupille au repos.
OEIL = E("MIASMA_OEIL", str(ICI / "oeil" / "pose" / "O3N1" / "oeil_O3N1.blend"))
if OEIL == "aucun" or not Path(OEIL).exists():
    OEIL = None
if OEIL and "MIASMA_OEIL_POSE_34" not in os.environ:
    os.environ["MIASMA_OEIL_POSE_34"] = "-3:-33.4"
oeil_iris = None
if OEIL:
    with bpy.data.libraries.load(OEIL, link=False) as (src_, dst_):
        dst_.objects = ["OeilGlobe", "OeilIris", "OeilCornee"]
    racine_ = fantome.parent
    for o_ in dst_.objects:
        sc.collection.objects.link(o_)
    for o_ in dst_.objects:
        if o_.parent is None:  # OeilGlobe, OeilIris (la cornée reste enfant de l'iris)
            mw_ = o_.matrix_basis.copy()  # sans parent, basis = monde (matrix_world pas encore évaluée à l'import)
            if o_.name == "OeilIris" and E("MIASMA_OEIL_POSE_34"):
                # pose de la pupille pour le rendu 3/4 (« ax:ay » en degrés autour des axes locaux X et Y)
                ax_, ay_ = (math.radians(float(v)) for v in E("MIASMA_OEIL_POSE_34").split(":"))
                mw_ = mw_ @ Matrix.Rotation(ax_, 4, "X") @ Matrix.Rotation(ay_, 4, "Y")
            o_.parent = racine_
            o_.matrix_world = mw_
    oeil_iris = sc.objects["OeilIris"]
    bpy.data.objects.remove(fantome)
    fantome = None

# chair posée (#694, étape chair) : MIASMA_CHAIR = chemin de chair/<V>/bourrelet_<V>.blend (chair_pose.py). Ses objets
# (Bourrelet, plus tard Veines et Racines) deviennent enfants de Miasma. Sans la variable : arme sans chair.
CHAIR = E("MIASMA_CHAIR")
if CHAIR and Path(CHAIR).exists():
    with bpy.data.libraries.load(CHAIR, link=False) as (src_, dst_):
        dst_.objects = [n_ for n_ in src_.objects if n_ in ("Bourrelet", "Veines", "Racines")]
    for o_ in dst_.objects:
        sc.collection.objects.link(o_)
        mw_ = o_.matrix_basis.copy()
        o_.parent = lame.parent
        o_.matrix_world = mw_
        # étape 1B : l'œil est enfoncé dans la lame (vers +Y, la face de l'œil étant −Y) de la profondeur du bourrelet
        if o_.get("oeil_enfonce") and OEIL:
            bpy.context.view_layer.update()
            for n_ in ("OeilGlobe", "OeilIris"):
                ob_ = sc.objects.get(n_)
                if ob_:
                    ob_.matrix_world = Matrix.Translation((0, float(o_["oeil_enfonce"]), 0)) @ ob_.matrix_world
            bpy.context.view_layer.update()
else:
    CHAIR = None

# ── moteur ──
sc.render.engine = "CYCLES"
sc.cycles.samples = ECH
sc.cycles.sample_clamp_direct = 6.0  # sans débruitage : coupe les points blancs isolés sur le tranchant poli
sc.cycles.sample_clamp_indirect = 3.0
sc.cycles.use_denoising = E("MIASMA_DEBRUITE", "0") == "1"  # le débruitage efface le grain piqué
sc.cycles.device = "CPU"
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.world = bpy.data.worlds.new("FondMatiere")
sc.world.use_nodes = True
next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs["Color"].default_value = (0.012, 0.012, 0.014, 1)


# Cette méthode permet d'ajouter un nœud de shader par son type (identifiant bl_idname) à une position donnée.
def nd(nt, typ, x=0, y=0, **props):
    n = nt.nodes.new(typ)
    n.location = (x, y)
    for k, v in props.items():
        setattr(n, k, v)
    return n


# Cette méthode permet de relier deux prises (sortie → entrée) d'un arbre de nœuds.
def lien(nt, a, b):
    nt.links.new(a, b)


# Cette méthode permet de créer un nœud mathématique (opération, entrées a, b éventuelles) et de renvoyer sa sortie.
def op(nt, operation, a, b=None, x=0, y=0, clamp=False):
    n = nd(nt, "ShaderNodeMath", x, y, operation=operation, use_clamp=clamp)
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            lien(nt, v, n.inputs[i])
    return n.outputs[0]


# Cette méthode permet de remapper une valeur entre deux seuils (0 sous lo, 1 au-dessus de hi, lissé).
def seuil(nt, v, lo, hi, x=0, y=0):
    n = nd(nt, "ShaderNodeMapRange", x, y, interpolation_type="SMOOTHSTEP")
    lien(nt, v, n.inputs["Value"])
    n.inputs["From Min"].default_value, n.inputs["From Max"].default_value = lo, hi
    return n.outputs["Result"]


# Cette méthode permet de construire les masques communs (usure des arêtes saillantes, creux, grain, rayures,
# fissures) à partir des coordonnées objet, de la normale biseautée et de l'occlusion locale.
def masques(nt, r_bevel=0.06):
    tc = nd(nt, "ShaderNodeTexCoord", -1600, 0)
    geo = nd(nt, "ShaderNodeNewGeometry", -1600, -300)
    bev = nd(nt, "ShaderNodeBevel", -1400, -300, samples=8)
    bev.inputs["Radius"].default_value = r_bevel
    dot = nd(nt, "ShaderNodeVectorMath", -1200, -300, operation="DOT_PRODUCT")
    lien(nt, bev.outputs["Normal"], dot.inputs[0])
    lien(nt, geo.outputs["Normal"], dot.inputs[1])
    courbe = op(nt, "SUBTRACT", 1.0, dot.outputs["Value"], -1000, -300)
    ao = nd(nt, "ShaderNodeAmbientOcclusion", -1400, -600, samples=8)
    ao.inputs["Distance"].default_value = 0.08
    convexe = seuil(nt, ao.outputs["AO"], 0.75, 0.95, -1200, -600)
    arete = op(nt, "MULTIPLY", seuil(nt, courbe, 0.0005, 0.02, -900, -300), convexe, -700, -300)
    creux = op(nt, "SUBTRACT", 1.0, seuil(nt, ao.outputs["AO"], 0.35, 0.9, -1000, -800), -800, -800)
    # grain fin et marbrure
    g = nd(nt, "ShaderNodeTexNoise", -1200, 300)
    g.inputs["Scale"].default_value, g.inputs["Detail"].default_value = 140.0, 6.0
    lien(nt, tc.outputs["Object"], g.inputs["Vector"])
    mb = nd(nt, "ShaderNodeTexNoise", -1200, 600)
    mb.inputs["Scale"].default_value, mb.inputs["Detail"].default_value = 3.0, 4.0
    lien(nt, tc.outputs["Object"], mb.inputs["Vector"])
    # rayures : bruit très étiré dans une direction en biais (dans le plan de la face), seuillé, coupé en tronçons
    mr = nd(nt, "ShaderNodeMapping", -1550, 900)
    lien(nt, tc.outputs["Object"], mr.inputs["Vector"])
    mr.inputs["Rotation"].default_value = (0.0, math.radians(-35), 0.0)  # biais dans le plan de la face (X, Z)
    mp = nd(nt, "ShaderNodeMapping", -1400, 900)
    lien(nt, mr.outputs["Vector"], mp.inputs["Vector"])
    mp.inputs["Scale"].default_value = (3.0, 160.0, 160.0)  # étiré le long de X tourné
    r = nd(nt, "ShaderNodeTexNoise", -1200, 900)
    r.inputs["Scale"].default_value, r.inputs["Detail"].default_value = 1.0, 2.0
    lien(nt, mp.outputs["Vector"], r.inputs["Vector"])
    tron = nd(nt, "ShaderNodeTexNoise", -1200, 1200)
    tron.inputs["Scale"].default_value = 9.0
    lien(nt, tc.outputs["Object"], tron.inputs["Vector"])
    rayure = op(nt, "MULTIPLY", seuil(nt, r.outputs["Fac"], 0.66, 0.72, -1000, 900),
                seuil(nt, tron.outputs["Fac"], 0.55, 0.62, -1000, 1200), -800, 1000)
    # fissures : bords de cellules de Voronoï, fins, présents par endroits
    vo = nd(nt, "ShaderNodeTexVoronoi", -1200, 1500, feature="DISTANCE_TO_EDGE")
    vo.inputs["Scale"].default_value = 4.0
    vo.inputs["Randomness"].default_value = 1.0
    wd = nd(nt, "ShaderNodeTexNoise", -1400, 1500)
    wd.inputs["Scale"].default_value = 6.0
    lien(nt, tc.outputs["Object"], wd.inputs["Vector"])
    dist = nd(nt, "ShaderNodeVectorMath", -1300, 1600, operation="MULTIPLY_ADD")
    lien(nt, wd.outputs["Color"], dist.inputs[0])
    dist.inputs[1].default_value = (0.18, 0.18, 0.18)
    lien(nt, tc.outputs["Object"], dist.inputs[2])
    lien(nt, dist.outputs["Vector"], vo.inputs["Vector"])
    trait = op(nt, "SUBTRACT", 1.0, seuil(nt, vo.outputs["Distance"], 0.0, 0.007, -1000, 1500), -850, 1500)
    pres = nd(nt, "ShaderNodeTexNoise", -1200, 1800)
    pres.inputs["Scale"].default_value = 2.0
    lien(nt, tc.outputs["Object"], pres.inputs["Vector"])
    fissure = op(nt, "MULTIPLY", trait, seuil(nt, pres.outputs["Fac"], 0.6, 0.64, -1000, 1800), -700, 1600)
    # usure : bande des arêtes, élargie et rongée par un bruit (bord irrégulier, pas un liseré)
    ub = nd(nt, "ShaderNodeTexNoise", -1000, -450)
    ub.inputs["Scale"].default_value, ub.inputs["Detail"].default_value = 25.0, 5.0
    lien(nt, tc.outputs["Object"], ub.inputs["Vector"])
    bande_ = seuil(nt, op(nt, "ADD", courbe, op(nt, "MULTIPLY", op(nt, "SUBTRACT", ub.outputs["Fac"], 0.5, -900, -500),
                                                 0.03, -850, -450), -750, -400), 0.006, 0.03, -650, -400)
    var = nd(nt, "ShaderNodeTexNoise", -1000, -650)
    var.inputs["Scale"].default_value, var.inputs["Detail"].default_value = 7.0, 3.0
    lien(nt, tc.outputs["Object"], var.inputs["Vector"])
    usure = op(nt, "MULTIPLY", op(nt, "MULTIPLY", bande_, seuil(nt, var.outputs["Fac"], 0.3, 0.55, -800, -650),
                                  -600, -500), convexe, -500, -400)
    return {"courbe": courbe, "convexe": convexe, "var": var.outputs["Fac"], "arete": arete, "usure": usure,
            "creux": creux, "grain": g.outputs["Fac"], "marbre": mb.outputs["Fac"], "rayure": rayure,
            "fissure": fissure, "tc": tc}


# Cette méthode permet de mélanger deux couleurs (ou une couleur et une prise) selon un facteur.
def melange(nt, fac, a, b, x=0, y=0, mode="MIX"):
    n = nd(nt, "ShaderNodeMix", x, y, data_type="RGBA", blend_type=mode)
    for prise, v in ((n.inputs[0], fac), (n.inputs[6], a), (n.inputs[7], b)):
        if isinstance(v, (int, float)):
            prise.default_value = v
        elif isinstance(v, tuple):
            prise.default_value = (*v, 1.0) if len(v) == 3 else v
        else:
            lien(nt, v, prise)
    return n.outputs[2]


# Cette méthode permet de créer la matière A (pierre grise usée de l'image) ; sombre=True pour le pommeau provisoire.
def matiere_pierre(nom, sombre=False):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    k = 0.55 if sombre else 1.0
    M = masques(nt)
    base = (FACE * 1.09 * k, FACE * 1.0 * k, FACE * 0.86 * k)
    claire = (ARETE * 1.05, ARETE, ARETE * 0.92)
    # face : base modulée par la marbrure (±15 %) et le grain (±10 %)
    mod = op(nt, "ADD", op(nt, "MULTIPLY", M["marbre"], 0.7, -500, 600), op(nt, "MULTIPLY", M["grain"], 0.35, -500, 300),
             -350, 450)
    mod = op(nt, "ADD", mod, 0.47, -200, 450)
    c = melange(nt, 1.0, base, mod, -100, 200, "MULTIPLY")  # base × (0,75 + marbrure + grain)
    c = melange(nt, op(nt, "MULTIPLY", M["rayure"], 0.85, -100, 900), c, claire, 150, 300)
    c = melange(nt, M["usure"], c, claire, 300, 200)
    c = melange(nt, op(nt, "MULTIPLY", M["fissure"], 0.9, -100, 1500), c, (0.012, 0.011, 0.011), 450, 300)
    c = melange(nt, op(nt, "MULTIPLY", M["creux"], 0.85, -100, -800), c, (0.01, 0.01, 0.01), 600, 200)
    bsdf = nd(nt, "ShaderNodeBsdfPrincipled", 900, 0)
    lien(nt, c, bsdf.inputs["Base Color"])
    rug = op(nt, "SUBTRACT", 0.78, op(nt, "MULTIPLY", M["usure"], 0.25, 500, -300), 700, -300)
    lien(nt, rug, bsdf.inputs["Roughness"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.35
    hauteur = op(nt, "SUBTRACT", op(nt, "ADD", op(nt, "MULTIPLY", M["grain"], 0.35, 400, -600),
                                      op(nt, "MULTIPLY", M["rayure"], 0.5, 400, -700), 550, -650),
                 op(nt, "MULTIPLY", M["fissure"], 1.0, 400, -800), 700, -700)
    bump = nd(nt, "ShaderNodeBump", 800, -500)
    bump.inputs["Strength"].default_value = 0.6
    bump.inputs["Distance"].default_value = 0.006
    # relief moyen (bosses de pierre) en plus du grain, pour accrocher la lumière comme sur l'image
    rm = nd(nt, "ShaderNodeTexNoise", 400, -1000)
    rm.inputs["Scale"].default_value, rm.inputs["Detail"].default_value = 30.0, 8.0
    lien(nt, M["tc"].outputs["Object"], rm.inputs["Vector"])
    lien(nt, op(nt, "ADD", hauteur, op(nt, "MULTIPLY", rm.outputs["Fac"], 0.6, 600, -1000), 750, -900),
         bump.inputs["Height"])
    lien(nt, bump.outputs["Normal"], bsdf.inputs["Normal"])
    sortie = nd(nt, "ShaderNodeOutputMaterial", 1100, 0)
    lien(nt, bsdf.outputs["BSDF"], sortie.inputs["Surface"])
    return m


SCAN = E("MIASMA_SCAN", "rock_face_03")
TUILE = float(E("MIASMA_TUILE", "1.5"))  # studs par répétition du scan (grandes taches ≈ 0,2 à 0,5 stud)
GRIS = float(E("MIASMA_GRIS", "0.58"))  # gain de clarté du scan désaturé
USURE_CLAIRE = float(E("MIASMA_USURE", "4.0"))
POLI = float(E("MIASMA_POLI", "2.2"))  # éclaircissement des biseaux polis (× la face)  # éclaircissement des plaques d'usure (× la face)


# Cette méthode permet de charger une carte du scan (couleur en sRVB, les autres en non-couleur) dans un nœud image
# projeté en boîte sur les coordonnées objet (échelle TUILE).
def carte_scan(nt, suffixe, x, y, couleur=False):
    im = bpy.data.images.load(str(ICI / "scans" / SCAN / f"{SCAN}_{suffixe}_2k.png"), check_existing=True)
    im.colorspace_settings.name = "sRGB" if couleur else "Non-Color"
    n = nd(nt, "ShaderNodeTexImage", x, y, projection="BOX", projection_blend=0.25)
    n.image = im
    return n


# Cette méthode permet de créer la matière A à partir du scan rock_face_03 : couleur désaturée et recalée en gris,
# normales du scan à pleine force, rugosité du scan, usure des arêtes en plaques rongées par la hauteur du scan,
# creux et fonds d'éclats assombris.
def matiere_pierre_scan(nom, sombre=False):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    M = masques(nt, 0.15)
    mp = nd(nt, "ShaderNodeMapping", -1900, -1400)
    lien(nt, M["tc"].outputs["Object"], mp.inputs["Vector"])
    mp.inputs["Scale"].default_value = (1 / TUILE,) * 3
    cartes = {}
    for i, (suf, coul) in enumerate((("diff", True), ("nor_gl", False), ("rough", False), ("disp", False))):
        n = carte_scan(nt, suf, -1700, -1400 - 300 * i, coul)
        lien(nt, mp.outputs["Vector"], n.inputs["Vector"])
        cartes[suf] = n.outputs["Color"]
    # couleur : désaturée, contraste de mi-échelle renforcé, teinte grise légèrement chaude, gain GRIS
    hsv = nd(nt, "ShaderNodeHueSaturation", -1400, -1400)
    hsv.inputs["Saturation"].default_value = 0.05
    lien(nt, cartes["diff"], hsv.inputs["Color"])
    bc = nd(nt, "ShaderNodeBrightContrast", -1250, -1400)
    bc.inputs["Contrast"].default_value = 0.12  # reprise 2 : contraste réduit pour relire les plans
    lien(nt, hsv.outputs["Color"], bc.inputs["Color"])
    k = GRIS * (0.55 if sombre else 1.0)
    # scan mélangé à 20 % avec son gris moyen (contraste -20 %), teinte un peu plus chaude
    plat = melange(nt, 0.2, bc.outputs["Color"], (0.13, 0.13, 0.13), -1180, -1300)
    c = melange(nt, 1.0, plat, (k * 1.07, k * 1.0, k * 0.90), -1100, -1400, "MULTIPLY")
    # usure en plaques : courbure élargie (0,09) et rongée par la hauteur du scan (largeur variable 0,03-0,15)
    sep = nd(nt, "ShaderNodeSeparateColor", -1450, -2300)
    lien(nt, cartes["disp"], sep.inputs["Color"])
    # bande large le long des arêtes (rayon du Bevel 0,15), rongée par la hauteur du scan : pleine près de l'arête,
    # trouée de plus en plus loin → plaques de 0,03 à 0,15, aucune tache sur la face plate (bande nulle)
    large = op(nt, "MULTIPLY", seuil(nt, M["courbe"], 0.0004, 0.006, -1300, -2200), M["convexe"], -1150, -2200)
    # hauteur du scan (16 bits) : p10 0,42, médiane 0,57, p90 0,74 → au ras de l'arête ~65 % couvert, à mi-bande ~20 %
    plaque = seuil(nt, op(nt, "ADD", sep.outputs[0], op(nt, "MULTIPLY", large, 0.3, -1000, -2350), -850, -2300),
                   0.8, 0.86, -700, -2300)
    plaque = op(nt, "MULTIPLY", op(nt, "MULTIPLY", plaque, large, -550, -2250),
                seuil(nt, M["var"], 0.2, 0.5, -700, -2450), -400, -2300)
    # plaques d'usure : le scan lui-même, éclairci (USURE × la face) → claires mais toujours grenues
    claire = melange(nt, 1.0, bc.outputs["Color"], (k * USURE_CLAIRE, k * USURE_CLAIRE, k * USURE_CLAIRE * 0.96),
                     -500, -1700, "MULTIPLY")
    c = melange(nt, plaque, c, claire, -300, -1500)
    if E("MIASMA_DEBUG_PLAQUE"):
        dbg = nd(nt, "ShaderNodeEmission", 400, -1000)
        lien(nt, plaque, dbg.inputs["Color"])
        so = nd(nt, "ShaderNodeOutputMaterial", 700, -1000)
        lien(nt, dbg.outputs["Emission"], so.inputs["Surface"])
        return m
    c = melange(nt, op(nt, "MULTIPLY", M["rayure"], 0.95, -400, -1100), c, claire, -150, -1400)
    # plans tournés vers le haut (chanfrein de la corne, dessus de l'épaulement droit) : usure renforcée, plus clairs
    sn = nd(nt, "ShaderNodeSeparateXYZ", -600, -2600)
    lien(nt, M["tc"].outputs["Normal"], sn.inputs["Vector"])
    haut_ = op(nt, "MULTIPLY", seuil(nt, sn.outputs["Z"], 0.3, 0.5, -450, -2600), 0.7, -300, -2600)
    c = melange(nt, haut_, c, claire, -50, -1450)
    c = melange(nt, op(nt, "MULTIPLY", M["creux"], 0.85, -300, -1900), c, (0.008, 0.008, 0.008), 0, -1500)
    # reprise 7 : biseaux polis (faces inclinées de 15 à 60° sur la face ; ni la face plane, ni les flancs ni la coupe)
    ay = op(nt, "ABSOLUTE", sn.outputs["Y"], None, -450, -2800)
    poli = op(nt, "MULTIPLY", seuil(nt, ay, 0.45, 0.6, -300, -2800),
              op(nt, "SUBTRACT", 1.0, seuil(nt, ay, 0.975, 0.99, -300, -2950), -150, -2900), 0, -2850)
    if sombre:  # pommeau : pas de biseaux
        poli = op(nt, "MULTIPLY", poli, 0.0, 0, -2950)
    lisse = melange(nt, 0.8, bc.outputs["Color"], (0.13, 0.13, 0.13), -200, -2700)  # contraste du scan -80 %
    clair_poli = melange(nt, 1.0, lisse, (k * POLI, k * POLI, k * POLI * 0.97), -50, -2700, "MULTIPLY")
    c = melange(nt, poli, c, clair_poli, 150, -1550)
    # liseré de lumière au fil : courbure fine (Bevel 0,012) très forte = arêtes vives du fil seulement
    bv2 = nd(nt, "ShaderNodeBevel", -600, -3100, samples=8)
    bv2.inputs["Radius"].default_value = 0.012
    geo2 = nd(nt, "ShaderNodeNewGeometry", -600, -3300)
    dt2 = nd(nt, "ShaderNodeVectorMath", -450, -3200, operation="DOT_PRODUCT")
    lien(nt, bv2.outputs["Normal"], dt2.inputs[0])
    lien(nt, geo2.outputs["Normal"], dt2.inputs[1])
    lisere = op(nt, "MULTIPLY", seuil(nt, op(nt, "SUBTRACT", 1.0, dt2.outputs["Value"], -300, -3200), 0.08, 0.16,
                                     -150, -3200), M["convexe"], 0, -3200)
    c = melange(nt, op(nt, "MULTIPLY", lisere, 0.9, 150, -3200), c, (0.55, 0.54, 0.52), 300, -1600)
    bsdf = nd(nt, "ShaderNodeBsdfPrincipled", 400, -1400)
    lien(nt, c, bsdf.inputs["Base Color"])
    rug = nd(nt, "ShaderNodeMapRange", -200, -1900)
    lien(nt, cartes["rough"], rug.inputs["Value"])
    rug.inputs["To Min"].default_value, rug.inputs["To Max"].default_value = 0.32, 0.8
    rug_f = op(nt, "SUBTRACT", rug.outputs["Result"], op(nt, "MULTIPLY", plaque, 0.2, -100, -2100), 0, -2000)
    rug_m = nd(nt, "ShaderNodeMix", 150, -2000, data_type="FLOAT")
    lien(nt, poli, rug_m.inputs[0])
    lien(nt, rug_f, rug_m.inputs[2])
    rug_m.inputs[3].default_value = 0.22  # biseaux polis
    lien(nt, rug_m.outputs[0], bsdf.inputs["Roughness"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.4
    nm = nd(nt, "ShaderNodeNormalMap", 100, -2400)
    lien(nt, op(nt, "SUBTRACT", 1.0, op(nt, "MULTIPLY", poli, 0.85, 0, -2500), 50, -2500), nm.inputs["Strength"])
    lien(nt, cartes["nor_gl"], nm.inputs["Color"])
    bump = nd(nt, "ShaderNodeBump", 250, -2300)
    bump.inputs["Strength"].default_value = 0.4
    bump.inputs["Distance"].default_value = 0.004
    lien(nt, op(nt, "SUBTRACT", M["rayure"], M["fissure"], 100, -2100), bump.inputs["Height"])
    lien(nt, nm.outputs["Normal"], bump.inputs["Normal"])
    lien(nt, bump.outputs["Normal"], bsdf.inputs["Normal"])
    sortie = nd(nt, "ShaderNodeOutputMaterial", 700, -1400)
    lien(nt, bsdf.outputs["BSDF"], sortie.inputs["Surface"])
    return m


G_GRIS = float(E("MIASMA_G_GRIS", "0.24"))  # gain de clarté de la pierre grenue
G_CONTRASTE = float(E("MIASMA_G_CONTRASTE", "0.35"))  # contraste du scan
G_MARBRE = float(E("MIASMA_G_MARBRE", "1.5"))  # amplitude des taches à mi-échelle (0,3 stud)
G_MARBRE2 = float(E("MIASMA_G_MARBRE2", "5.0"))  # amplitude des taches plus petites (0,1 stud)
G_PIQUE = float(E("MIASMA_G_PIQUE", "0.85"))  # force des piqûres sombres
G_ECH_PIQUE = float(E("MIASMA_G_ECH_PIQUE", "55"))  # échelle du grain piqué (par stud)
G_USURE = float(E("MIASMA_G_USURE", "2.2"))  # éclaircissement des plaques d'usure
G_RUG = (float(E("MIASMA_G_RUG_MIN", "0.25")), float(E("MIASMA_G_RUG_MAX", "0.62")))
G_ARETE = float(E("MIASMA_G_ARETE", "0.85"))  # force du liseré clair sur l'arête face/biseau
G_R_ARETE = float(E("MIASMA_G_R_ARETE", "0.03"))  # demi-largeur du liseré (studs)
G_APLAT = float(E("MIASMA_G_APLAT", "0.3"))  # part de gris moyen mêlée au scan (atténue ses veines)
G_POLI = float(E("MIASMA_G_POLI", "1.3"))  # éclaircissement des biseaux (× la face)
G_LISSE = float(E("MIASMA_G_LISSE", "0.9"))  # part de pierre polie unie sur le tranchant (0 = grenu comme la face)
G_TRANCHANT = float(E("MIASMA_G_TRANCHANT", "0.075"))  # albédo du tranchant poli
G_RUG_TRANCHANT = float(E("MIASMA_G_RUG_TRANCHANT", "0.2"))  # rugosité du tranchant poli
G_POINT = float(E("MIASMA_G_POINT", "0.4"))  # force des points clairs du grain
G_NORMALES = float(E("MIASMA_G_NORMALES", "1.0"))  # force des normales du scan
# reprise 12 : variante du tranchant. r11 = poli uni ; A = mélange (la pierre du plat revient) ; B = poli sali ;
# C = mélange + salissure, dosés plus légers. Chaque valeur est surchargeable (MIASMA_T_*).
TRANCHANT = E("MIASMA_TRANCHANT", "C2")  # reprise 14 : C2 retenue par l'utilisateur
_TV = {"r11": (G_LISSE, 0.0, G_RUG_TRANCHANT, G_RUG_TRANCHANT, 0.0, 0.0),
       "A": (0.3, 0.55, 0.38, 0.52, 0.0, 1.0),
       "B": (0.9, 0.0, 0.22, 0.30, 1.0, 1.0),
       "C": (0.35, 0.5, 0.32, 0.45, 1.0, 1.0),
       "C1": (0.35, 0.5, 0.32, 0.45, 1.0, 1.0),
       "C2": (0.35, 0.5, 0.32, 0.45, 1.0, 1.0)}[TRANCHANT]
T_LISSE = float(E("MIASMA_T_LISSE", _TV[0]))  # part de pierre unie sur le biseau
T_NORMALES = float(E("MIASMA_T_NORMALES", _TV[1]))  # part des normales et du relief du plat gardée sur le biseau
T_RUG = (float(E("MIASMA_T_RUG_MIN", _TV[2])), float(E("MIASMA_T_RUG_MAX", _TV[3])))  # rugosité du biseau (scan)
T_SALE = float(E("MIASMA_T_SALE", _TV[4]))  # force de la salissure (dépôt, taches mates, rayures, piqûres)
T_RONGE = float(E("MIASMA_T_RONGE", _TV[5]))
# reprise 13 : éclaircissement du biseau (C1 ≈ médiane 55, C2 ≈ 65) et liserés plus marqués et irréguliers
T_GAIN = float(E("MIASMA_T_GAIN", {"C1": 3.4, "C2": 5.3}.get(TRANCHANT, 1.0)))  # calé sur la médiane du biseau
CASSE_CLAIR = float(E("MIASMA_CASSE_CLAIR", "3.6"))  # cassures : albédo du plat × 3,6 (un peu plus claire que le biseau poli)
CASSE_RUG = float(E("MIASMA_CASSE_RUG", "0.15"))  # cassures : rugosité du plat + 0,15 (plus mate)
CASSE_FOND = float(E("MIASMA_CASSE_FOND", "0.2"))  # cassures : assombrissement au fond (creux)
T_LISERES = TRANCHANT in ("C1", "C2") or E("MIASMA_T_LISERES") == "1"  # limite plat/biseau rongée par le bruit (1) ou nette (0)


# Cette méthode permet de créer un bruit sur les coordonnées objet (échelle par stud, détail) et de renvoyer sa valeur.
def bruit(nt, tc, echelle, detail, x=0, y=0):
    n = nd(nt, "ShaderNodeTexNoise", x, y)
    n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = echelle, detail
    lien(nt, tc.outputs["Object"], n.inputs["Vector"])
    return n.outputs["Fac"]


# Cette méthode permet de créer la matière A, reprise 10 : pierre sombre grenue de l'image. Scan rock_face_03 contrasté,
# taches à mi-échelle, grain piqué, biseaux dans la même pierre (lus par la lumière et un liseré d'arête), reflets satinés.
def matiere_pierre_grenue(nom, sombre=False, casse=False):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    M = masques(nt, 0.15)
    tc = M["tc"]
    mp = nd(nt, "ShaderNodeMapping", -1900, -1400)
    lien(nt, tc.outputs["Object"], mp.inputs["Vector"])
    mp.inputs["Scale"].default_value = (1 / TUILE,) * 3
    cartes = {}
    for i, (suf, coul) in enumerate((("diff", True), ("nor_gl", False), ("rough", False), ("disp", False))):
        n = carte_scan(nt, suf, -1700, -1400 - 300 * i, coul)
        lien(nt, mp.outputs["Vector"], n.inputs["Vector"])
        cartes[suf] = n.outputs["Color"]
    hsv = nd(nt, "ShaderNodeHueSaturation", -1400, -1400)
    hsv.inputs["Saturation"].default_value = 0.12
    lien(nt, cartes["diff"], hsv.inputs["Color"])
    bc = nd(nt, "ShaderNodeBrightContrast", -1250, -1400)
    bc.inputs["Contrast"].default_value = G_CONTRASTE
    lien(nt, hsv.outputs["Color"], bc.inputs["Color"])
    k = G_GRIS * (0.55 if sombre else 1.0) * (CASSE_CLAIR if casse else 1.0)  # cassure : un peu plus claire
    # veines sombres du scan atténuées (mélange G_APLAT avec son gris moyen) : le dessin vient des taches et du grain
    plat = melange(nt, G_APLAT, bc.outputs["Color"], (0.13, 0.13, 0.13), -1180, -1300)
    c = melange(nt, 1.0, plat, (k * 1.06, k * 1.0, k * 0.92), -1100, -1400, "MULTIPLY")
    # biseaux (faces inclinées sur la face, ni la face plane ni les flancs) : même pierre, un peu plus claire et lisse
    sn = nd(nt, "ShaderNodeSeparateXYZ", -600, -2600)
    lien(nt, tc.outputs["Normal"], sn.inputs["Vector"])
    ay = op(nt, "ABSOLUTE", sn.outputs["Y"], None, -450, -2800)
    poli = op(nt, "MULTIPLY", seuil(nt, ay, 0.2, 0.3, -300, -2800),
              op(nt, "SUBTRACT", 1.0, seuil(nt, ay, 0.993, 0.998, -300, -2950), -150, -2900), 0, -2850)
    poli = op(nt, "MULTIPLY", poli, 0.0 if (sombre or casse) else 1.0, 0, -2950)  # cassure : jamais polie
    if T_RONGE > 0 and not (sombre or casse):
        # reprise 12 : près de l'arête douce plat/biseau (courbure faible, pas le fil), le masque est remplacé par un
        # bruit binaire fin : la limite devient une ligne rongée sur ~0,035 de chaque côté
        bvb = nd(nt, "ShaderNodeBevel", -600, -3500, samples=8)
        bvb.inputs["Radius"].default_value = 0.05
        geob = nd(nt, "ShaderNodeNewGeometry", -600, -3700)
        dtb = nd(nt, "ShaderNodeVectorMath", -450, -3600, operation="DOT_PRODUCT")
        lien(nt, bvb.outputs["Normal"], dtb.inputs[0])
        lien(nt, geob.outputs["Normal"], dtb.inputs[1])
        fb = op(nt, "SUBTRACT", 1.0, dtb.outputs["Value"], -300, -3600)
        bande = op(nt, "MULTIPLY", seuil(nt, fb, 0.0003, 0.0025, -150, -3550),
                   op(nt, "SUBTRACT", 1.0, seuil(nt, fb, 0.04, 0.08, -150, -3700), 0, -3700), 0, -3600)
        rn = bruit(nt, tc, 12.0, 7.0, -300, -3800)
        binaire = seuil(nt, rn, 0.47, 0.53, -150, -3800)
        poli = op(nt, "ADD", poli, op(nt, "MULTIPLY", bande, op(nt, "SUBTRACT", binaire, poli, 0, -3850), 150, -3800),
                  300, -3700, clamp=True)
    if E("MIASMA_DEBUG_POLI"):
        em = nd(nt, "ShaderNodeEmission", 400, -3700)
        lien(nt, poli, em.inputs["Color"])
        so = nd(nt, "ShaderNodeOutputMaterial", 700, -3700)
        lien(nt, em.outputs["Emission"], so.inputs["Surface"])
        return m
    c = melange(nt, poli, c, melange(nt, 1.0, c, (G_POLI, G_POLI, G_POLI), -1000, -1550, "MULTIPLY"), -900, -1400)
    # taches à mi-échelle : gain = 1 + (b1 − 0,5)·G_MARBRE + (b2 − 0,5)·G_MARBRE2, borné à 0,25
    b1 = bruit(nt, tc, 2.5, 5.0, -1400, -600)
    b2 = bruit(nt, tc, 11.0, 6.0, -1400, -850)
    # grandes taches franches (b1 seuillé : de 1 − G_MARBRE/2 à 1 + G_MARBRE/2), petites taches en plus
    gain = op(nt, "ADD", op(nt, "MULTIPLY", op(nt, "SUBTRACT", seuil(nt, b1, 0.36, 0.64, -1200, -600), 0.5, -1100, -600),
                            G_MARBRE, -1050, -600),
              op(nt, "MULTIPLY", op(nt, "SUBTRACT", b2, 0.5, -1200, -850), G_MARBRE2, -1050, -850), -900, -700)
    gain = op(nt, "MAXIMUM", op(nt, "ADD", gain, 1.0, -750, -700), 0.25, -600, -700)
    c = melange(nt, 1.0, c, gain, -450, -1400, "MULTIPLY")
    # grain piqué : piqûres sombres et points clairs, de 2 à 4 px à l'échelle de l'image
    g = bruit(nt, tc, G_ECH_PIQUE, 3.0, -1400, -1100)
    pique = op(nt, "SUBTRACT", 1.0, seuil(nt, g, 0.40, 0.46, -1200, -1100), -1050, -1100)
    point = seuil(nt, g, 0.62, 0.68, -1200, -1250)
    c = melange(nt, op(nt, "MULTIPLY", pique, G_PIQUE, -900, -1100), c, (0.008, 0.008, 0.008), -300, -1400)
    c = melange(nt, op(nt, "MULTIPLY", point, G_POINT, -900, -1250), c, (0.45, 0.44, 0.41), -150, -1400)
    # plaques d'usure le long des arêtes saillantes, rongées par la hauteur du scan
    sep = nd(nt, "ShaderNodeSeparateColor", -1450, -2300)
    lien(nt, cartes["disp"], sep.inputs["Color"])
    large = op(nt, "MULTIPLY", seuil(nt, M["courbe"], 0.0004, 0.006, -1300, -2200), M["convexe"], -1150, -2200)
    plaque = seuil(nt, op(nt, "ADD", sep.outputs[0], op(nt, "MULTIPLY", large, 0.3, -1000, -2350), -850, -2300),
                   0.8, 0.86, -700, -2300)
    plaque = op(nt, "MULTIPLY", op(nt, "MULTIPLY", plaque, large, -550, -2250),
                seuil(nt, M["var"], 0.2, 0.5, -700, -2450), -400, -2300)
    claire = melange(nt, 1.0, bc.outputs["Color"], (k * G_USURE, k * G_USURE, k * G_USURE * 0.96), -500, -1700,
                     "MULTIPLY")
    c = melange(nt, plaque, c, claire, 0, -1500)
    c = melange(nt, op(nt, "MULTIPLY", M["rayure"], 0.8, -400, -1100), c, claire, 150, -1400)
    c = melange(nt, op(nt, "MULTIPLY", M["creux"], 0.85, -300, -1900), c, (0.008, 0.008, 0.008), 300, -1500)
    # reprise 11 : tranchant poli. Sur les biseaux, la pierre grenue est remplacée à G_LISSE par une pierre unie,
    # affûtée (teinte G_TRANCHANT, légère nuance à grande échelle), sans piqûres ni relief.
    lissage = op(nt, "MULTIPLY", poli, T_LISSE, 300, -2850)
    nuance = op(nt, "ADD", 0.85, op(nt, "MULTIPLY", b1, 0.3, 300, -2750), 450, -2750)
    uni = melange(nt, 1.0, (G_TRANCHANT * 1.03, G_TRANCHANT, G_TRANCHANT * 0.95), nuance, 450, -2650, "MULTIPLY")
    c = melange(nt, lissage, c, uni, 400, -1500)
    if T_GAIN != 1.0 and not sombre:  # éclaircit le biseau avant la salissure (dépôts et taches gardent leur contraste)
        c = melange(nt, poli, c, melange(nt, 1.0, c, (T_GAIN, T_GAIN, T_GAIN * 0.97), 450, -1450, "MULTIPLY"),
                    500, -1500)
    sale_rug = sale_spec = None
    if T_SALE > 0 and not sombre:
        # dépôt sombre accumulé le long de l'arête plat/biseau : bande large (Bevel 0,07) côté biseau, largeur rongée
        bvd = nd(nt, "ShaderNodeBevel", -600, -4100, samples=8)
        bvd.inputs["Radius"].default_value = 0.1
        geod = nd(nt, "ShaderNodeNewGeometry", -600, -4300)
        dtd = nd(nt, "ShaderNodeVectorMath", -450, -4200, operation="DOT_PRODUCT")
        lien(nt, bvd.outputs["Normal"], dtd.inputs[0])
        lien(nt, geod.outputs["Normal"], dtd.inputs[1])
        fd = op(nt, "SUBTRACT", 1.0, dtd.outputs["Value"], -300, -4200)
        depot = op(nt, "MULTIPLY", seuil(nt, fd, 0.0002, 0.003, -150, -4150),
                   op(nt, "SUBTRACT", 1.0, seuil(nt, fd, 0.05, 0.1, -150, -4300), 0, -4300), 0, -4200)
        depot = op(nt, "MULTIPLY", op(nt, "MULTIPLY", depot, poli, 150, -4200),
                   seuil(nt, bruit(nt, tc, 7.0, 5.0, -300, -4400), 0.32, 0.55, -150, -4400), 300, -4250)
        c = melange(nt, op(nt, "MULTIPLY", depot, 0.9 * T_SALE, 450, -4250), c,
                    melange(nt, 1.0, c, (0.10, 0.10, 0.10), 300, -4100, "MULTIPLY"), 600, -1550)
        # taches et coulures mates à mi-échelle (≈ 0,2 stud), un peu plus sombres
        tache = op(nt, "MULTIPLY", seuil(nt, bruit(nt, tc, 5.0, 6.0, -300, -4600), 0.5, 0.6, -150, -4600), poli,
                   0, -4600)
        c = melange(nt, op(nt, "MULTIPLY", tache, 0.9 * T_SALE, 150, -4600), c,
                    melange(nt, 1.0, c, (0.32, 0.31, 0.30), 300, -4500, "MULTIPLY"), 650, -1550)
        # poussière fine sur le poli : grain sombre et clair épars (relève le contraste fin)
        pous = bruit(nt, tc, 70.0, 3.0, -300, -4750)
        c = melange(nt, op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, pous, 0.38, 0.44, -150, -4750), poli, 0, -4750),
                                     0.5 * T_SALE, 150, -4750), c, (0.02, 0.02, 0.02), 680, -1550)
        c = melange(nt, op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, pous, 0.62, 0.68, -150, -4800), poli, 0, -4800),
                                     0.35 * T_SALE, 150, -4800), c, (0.25, 0.24, 0.23), 690, -1550)
        # rayures fines en travers du fil (bruit étiré le long de X, haute fréquence en Z), par tronçons
        mpr = nd(nt, "ShaderNodeMapping", -450, -4900)
        lien(nt, tc.outputs["Object"], mpr.inputs["Vector"])
        mpr.inputs["Scale"].default_value = (2.0, 2.0, 260.0)
        nr = nd(nt, "ShaderNodeTexNoise", -300, -4900)
        nr.inputs["Scale"].default_value, nr.inputs["Detail"].default_value = 1.0, 2.0
        lien(nt, mpr.outputs["Vector"], nr.inputs["Vector"])
        ray_t = op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, nr.outputs["Fac"], 0.64, 0.69, -150, -4900),
                                      seuil(nt, bruit(nt, tc, 14.0, 2.0, -300, -5050), 0.45, 0.55, -150, -5050),
                                      0, -4950), poli, 150, -4950)
        c = melange(nt, op(nt, "MULTIPLY", ray_t, 0.5 * T_SALE, 300, -4950), c, (0.30, 0.29, 0.28), 700, -1550)
        # piqûres et petits éclats sombres : points de Voronoï (≈ 6 par stud, 5 à 10 par segment de biseau)
        vo = nd(nt, "ShaderNodeTexVoronoi", -300, -5300)
        vo.inputs["Scale"].default_value = 6.0
        # coordonnées déformées par un bruit fin : éclats irréguliers, pas des disques
        dfo = nd(nt, "ShaderNodeTexNoise", -600, -5400)
        dfo.inputs["Scale"].default_value, dfo.inputs["Detail"].default_value = 60.0, 4.0
        lien(nt, tc.outputs["Object"], dfo.inputs["Vector"])
        vd = nd(nt, "ShaderNodeVectorMath", -450, -5400, operation="MULTIPLY_ADD")
        lien(nt, dfo.outputs["Color"], vd.inputs[0])
        vd.inputs[1].default_value = (0.012, 0.012, 0.012)
        lien(nt, tc.outputs["Object"], vd.inputs[2])
        lien(nt, vd.outputs["Vector"], vo.inputs["Vector"])
        piq = op(nt, "MULTIPLY", op(nt, "SUBTRACT", 1.0, seuil(nt, vo.outputs["Distance"], 0.06, 0.1, -150, -5300),
                                    0, -5300), poli, 150, -5300)
        c = melange(nt, op(nt, "MULTIPLY", piq, 0.9 * T_SALE, 300, -5300), c, (0.01, 0.01, 0.01), 750, -1550)
        if E("MIASMA_DEBUG_SALE"):
            em = nd(nt, "ShaderNodeEmission", 400, -5500)
            dbg = nd(nt, "ShaderNodeCombineColor", 300, -5500)
            lien(nt, depot, dbg.inputs[0])
            lien(nt, tache, dbg.inputs[1])
            lien(nt, piq, dbg.inputs[2])
            lien(nt, dbg.outputs["Color"], em.inputs["Color"])
            so = nd(nt, "ShaderNodeOutputMaterial", 700, -5500)
            lien(nt, em.outputs["Emission"], so.inputs["Surface"])
            return m
        sale_rug = op(nt, "ADD", op(nt, "MULTIPLY", tache, 0.55 * T_SALE, 450, -4650),
                      op(nt, "ADD", op(nt, "MULTIPLY", piq, 0.4 * T_SALE, 450, -5300),
                         op(nt, "MULTIPLY", depot, 0.3 * T_SALE, 450, -4300), 600, -4800), 750, -4700)
        # la salissure éteint aussi le reflet (sur le poli, c'est lui qui fait la clarté : la couleur seule ne se voit pas)
        sale_spec = op(nt, "MINIMUM", op(nt, "ADD", op(nt, "ADD", tache, depot, 450, -4900), piq, 600, -4900), 1.0,
                       750, -4900)
    # arêtes vives : courbure fine (Bevel 0,012). Arête face/biseau en liseré clair interrompu, fil en liseré net.
    bv2 = nd(nt, "ShaderNodeBevel", -600, -3100, samples=8)
    bv2.inputs["Radius"].default_value = G_R_ARETE
    geo2 = nd(nt, "ShaderNodeNewGeometry", -600, -3300)
    dt2 = nd(nt, "ShaderNodeVectorMath", -450, -3200, operation="DOT_PRODUCT")
    lien(nt, bv2.outputs["Normal"], dt2.inputs[0])
    lien(nt, geo2.outputs["Normal"], dt2.inputs[1])
    fine = op(nt, "SUBTRACT", 1.0, dt2.outputs["Value"], -300, -3200)
    arete = op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, fine, 0.001, 0.008, -150, -3050), M["convexe"], 0, -3050),
               seuil(nt, b2, 0.43, 0.53, -150, -2950), 150, -3050)
    if T_LISERES and not sombre:
        # arête plat/biseau : liseré plus large (seuil de courbure plus bas) et plus clair, toujours interrompu
        arete = op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, fine, 0.0004, 0.004, -150, -3000), M["convexe"], 0,
                                      -3000), seuil(nt, b2, 0.40, 0.50, -150, -2900), 150, -3000)
    c = melange(nt, op(nt, "MULTIPLY", arete, 0.0 if sombre else (1.0 if T_LISERES else G_ARETE), 300, -3050), c,
                (0.52, 0.51, 0.49) if T_LISERES else (0.40, 0.39, 0.37), 450, -1600)
    lisere = op(nt, "MULTIPLY", seuil(nt, fine, 0.08, 0.16, -150, -3200), M["convexe"], 0, -3200)
    if T_LISERES and not sombre:
        # fil irrégulier : largeur variable (seuil de courbure modulé par un bruit) et interruptions plus fréquentes
        var_f = bruit(nt, tc, 18.0, 4.0, -300, -3400)
        bas_f = op(nt, "ADD", 0.04, op(nt, "MULTIPLY", var_f, 0.12, -150, -3400), 0, -3400)
        lisere = op(nt, "MULTIPLY", op(nt, "MULTIPLY", op(nt, "GREATER_THAN", fine, bas_f, 150, -3350),
                                       M["convexe"], 300, -3350),
                    seuil(nt, bruit(nt, tc, 6.0, 3.0, -150, -3500), 0.4, 0.5, 0, -3500), 450, -3400)
    if T_SALE > 0 and not sombre:
        lisere = op(nt, "MULTIPLY", lisere, seuil(nt, bruit(nt, tc, 9.0, 3.0, -150, -3350), 0.3, 0.42, 0, -3350),
                     150, -3300)
    c = melange(nt, op(nt, "MULTIPLY", lisere, 0.9, 150, -3200), c, (0.55, 0.54, 0.52), 600, -1600)
    bsdf = nd(nt, "ShaderNodeBsdfPrincipled", 800, -1400)
    lien(nt, c, bsdf.inputs["Base Color"])
    # rugosité : scan ramené entre G_RUG, plus lisse sur les taches claires et les arêtes (reflets satinés)
    rug = nd(nt, "ShaderNodeMapRange", -200, -1900)
    lien(nt, cartes["rough"], rug.inputs["Value"])
    rug.inputs["To Min"].default_value, rug.inputs["To Max"].default_value = G_RUG
    rug_f = op(nt, "SUBTRACT", rug.outputs["Result"],
               op(nt, "ADD", op(nt, "MULTIPLY", plaque, 0.15, -100, -2100), op(nt, "MULTIPLY", arete, 0.15, -100, -2200),
                  0, -2150), 150, -2000)
    rug_f = op(nt, "ADD", rug_f, op(nt, "MULTIPLY", pique, 0.2, 150, -2150), 300, -2000)
    rug_f = op(nt, "SUBTRACT", rug_f, op(nt, "ADD", op(nt, "MULTIPLY", point, 0.2, 300, -2150),
                                         op(nt, "MULTIPLY", poli, 0.08, 300, -2250), 450, -2200), 600, -2000, clamp=True)
    rug_m = nd(nt, "ShaderNodeMix", 700, -2000, data_type="FLOAT")
    lien(nt, lissage, rug_m.inputs[0])
    lien(nt, rug_f, rug_m.inputs[2])
    rug_t = nd(nt, "ShaderNodeMapRange", 550, -2100)
    lien(nt, cartes["rough"], rug_t.inputs["Value"])
    rug_t.inputs["To Min"].default_value, rug_t.inputs["To Max"].default_value = T_RUG
    rug_tr = rug_t.outputs["Result"]
    if sale_rug is not None:
        rug_tr = op(nt, "ADD", rug_tr, sale_rug, 650, -2150, clamp=True)
    lien(nt, rug_tr, rug_m.inputs[3])
    lien(nt, rug_m.outputs[0], bsdf.inputs["Roughness"])
    if casse:  # cassure : plus mate (rugosité relevée), léger assombrissement au fond (creux, occlusion)
        lien(nt, op(nt, "ADD", rug_m.outputs[0], CASSE_RUG, 850, -2000, clamp=True), bsdf.inputs["Roughness"])
        lien(nt, melange(nt, op(nt, "MULTIPLY", M["creux"], CASSE_FOND, 600, -1300), c, (0.0, 0.0, 0.0), 700, -1300),
             bsdf.inputs["Base Color"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.5
    if sale_spec is not None:
        lien(nt, op(nt, "SUBTRACT", 0.5, op(nt, "MULTIPLY", sale_spec, 0.42 * T_SALE, 650, -2300), 750, -2300),
             bsdf.inputs["Specular IOR Level"])
    # relief coupé entièrement sur le tranchant : un reste de 10 % suffit à grener le reflet de la surface polie
    brut = op(nt, "SUBTRACT", 1.0, op(nt, "MULTIPLY", poli, 1.0 - T_NORMALES, -100, -2500), 0, -2500)
    nm = nd(nt, "ShaderNodeNormalMap", 100, -2400)
    lien(nt, op(nt, "MULTIPLY", brut, G_NORMALES, 50, -2500), nm.inputs["Strength"])
    lien(nt, cartes["nor_gl"], nm.inputs["Color"])
    bump = nd(nt, "ShaderNodeBump", 450, -2300)
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = 0.012
    haut_r = op(nt, "SUBTRACT", op(nt, "ADD", op(nt, "MULTIPLY", b2, 0.6, 100, -2600), M["rayure"], 250, -2600),
                op(nt, "MULTIPLY", pique, 0.8, 100, -2750), 400, -2650)
    lien(nt, op(nt, "MULTIPLY", haut_r, brut, 500, -2650), bump.inputs["Height"])
    lien(nt, nm.outputs["Normal"], bump.inputs["Normal"])
    lien(nt, bump.outputs["Normal"], bsdf.inputs["Normal"])
    sortie = nd(nt, "ShaderNodeOutputMaterial", 1100, -1400)
    lien(nt, bsdf.outputs["BSDF"], sortie.inputs["Surface"])
    return m


# Cette méthode permet de créer la matière B (obsidienne : noir vitreux, reflets nets, éclats conchoïdaux aux arêtes).
def matiere_obsidienne(nom):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    M = masques(nt, 0.05)
    # ondes conchoïdales : anneaux autour de points de Voronoï, seulement près des arêtes
    vo = nd(nt, "ShaderNodeTexVoronoi", -1000, -1100)
    vo.inputs["Scale"].default_value = 7.0
    lien(nt, M["tc"].outputs["Object"], vo.inputs["Vector"])
    onde = op(nt, "SINE", op(nt, "MULTIPLY", vo.outputs["Distance"], 90.0, -800, -1100), None, -650, -1100)
    pres = seuil(nt, M["arete"], 0.0, 0.6, -800, -1300)
    haut_ = op(nt, "MULTIPLY", onde, pres, -500, -1100)
    c = melange(nt, M["arete"], (0.006, 0.006, 0.007), (0.05, 0.045, 0.05), 300, 200)
    bsdf = nd(nt, "ShaderNodeBsdfPrincipled", 900, 0)
    lien(nt, c, bsdf.inputs["Base Color"])
    lien(nt, op(nt, "ADD", 0.06, op(nt, "MULTIPLY", M["rayure"], 0.15, 500, -300), 700, -300), bsdf.inputs["Roughness"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.8
    bsdf.inputs["Coat Weight"].default_value = 0.6
    bsdf.inputs["Coat Roughness"].default_value = 0.03
    bump = nd(nt, "ShaderNodeBump", 700, -700)
    bump.inputs["Strength"].default_value = 0.25
    bump.inputs["Distance"].default_value = 0.003
    lien(nt, op(nt, "ADD", haut_, op(nt, "MULTIPLY", M["grain"], 0.05, -400, -900), -300, -1000), bump.inputs["Height"])
    lien(nt, bump.outputs["Normal"], bsdf.inputs["Normal"])
    sortie = nd(nt, "ShaderNodeOutputMaterial", 1100, 0)
    lien(nt, bsdf.outputs["BSDF"], sortie.inputs["Surface"])
    return m


# Cette méthode permet de créer le cuir brun foncé de la bande (grain léger).
def matiere_cuir():
    m = bpy.data.materials.new("Cuir")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.05, 0.03, 0.02, 1)
    bsdf.inputs["Roughness"].default_value = 0.65
    tc = nd(nt, "ShaderNodeTexCoord", -800, -300)
    no = nd(nt, "ShaderNodeTexNoise", -600, -300)
    no.inputs["Scale"].default_value = 200.0
    lien(nt, tc.outputs["Object"], no.inputs["Vector"])
    bp = nd(nt, "ShaderNodeBump", -300, -300)
    bp.inputs["Strength"].default_value = 0.2
    lien(nt, no.outputs["Fac"], bp.inputs["Height"])
    lien(nt, bp.outputs["Normal"], bsdf.inputs["Normal"])
    return m


# Cette méthode permet d'affecter un seul matériau à tous les polygones d'un objet.
def affecte(ob, m):
    ob.data.materials.clear()
    ob.data.materials.append(m)
    for p in ob.data.polygons:
        p.material_index = 0


CUIR = matiere_cuir()
affecte(bande, CUIR)
affecte(poignee, CUIR)
fm = bpy.data.materials.new("FantomeMat")
fm.use_nodes = True
next(n for n in fm.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (0.12, 0.12, 0.12, 1)
if fantome:
    affecte(fantome, fm)

# ── caméra 3/4 (mêmes réglages que la forme) et lumières ──
cam = sc.camera if sc.camera else bpy.data.objects["Cam"]
cam.hide_render = False
sc.camera = cam
cible = Vector((0.0, 0.0, -1.2))
y_, p_ = math.radians(33.4), math.radians(3.0)
cpos = cible + Vector((-math.sin(y_) * math.cos(p_), -math.cos(y_) * math.cos(p_), math.sin(p_))) * 40
cam.location = cpos
cam.rotation_euler = (cible - cpos).to_track_quat("-Z", "Y").to_euler()
cam.data.type, cam.data.lens = "PERSP", 180
f = (cible - cpos).normalized()
droite = f.cross(Vector((0, 0, 1))).normalized()
haut_v = droite.cross(f)
# côté de la lumière principale : −1 = en haut à gauche comme sur l'image (biseau gauche éclairé, droit dans l'ombre)
COTE = float(E("MIASMA_COTE", "-1"))
droite = droite * COTE
CLE_DIR = [float(v) for v in E("MIASMA_CLE_DIR", "1.5,1.0,1.2").split(",")]  # côté, haut, vers la caméra (rasant)
for nom, d, force in (("Cle", droite * CLE_DIR[0] + haut_v * CLE_DIR[1] - f * CLE_DIR[2], CLE),
                      ("ContreJour", -droite * 1.0 + haut_v * 0.4 + f * 0.1, CJ),
                      ("Debouche", droite * 0.5 - f * 0.8, 0.08)):
    ld = bpy.data.lights.new(nom, "SUN")
    ld.energy = force
    ld.angle = math.radians(3)
    lo = bpy.data.objects.new(nom, ld)
    sc.collection.objects.link(lo)
    lo.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
sc.render.resolution_x, sc.render.resolution_y = round(RES_H * 0.75), RES_H
sc.render.resolution_percentage = 100


# Cette méthode permet de rendre la vue 3/4 courante dans controle/<nom>.png et de renvoyer la durée.
def rendu(nom):
    sc.render.filepath = str(OUT / f"{nom}.png")
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    dt = time.time() - t0
    print(f"RENDU {nom} {dt:.1f}s")
    return dt


# lame : biseau appliqué (géométrie finale), UV propres (projection intelligente, îles séparées)
bpy.context.view_layer.objects.active = lame
for o in sc.objects:
    o.select_set(o == lame)
for md in list(lame.modifiers):
    bpy.ops.object.modifier_apply(modifier=md.name)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(55), island_margin=0.006, area_weight=0.0)
bpy.ops.object.mode_set(mode="OBJECT")
if E("MIASMA_LISSE_CORNE", "1") == "1":
    import bmesh  # noqa: E402

    _b = bmesh.new()
    _b.from_mesh(lame.data)
    n_lisses = 0
    for f_ in _b.faces:
        n_ = f_.normal
        if 0.2 < abs(n_.y) < 0.995 and n_.z > 0.15:  # biseaux tournés vers le haut (corne, dessus de l'épaulement)
            f_.smooth = True
            n_lisses += 1
    for e_ in _b.edges:
        e_.smooth = not (len(e_.link_faces) == 2 and e_.calc_face_angle(0) > math.radians(12))
    _b.to_mesh(lame.data)
    _b.free()
    print("CORNE faces lissées", n_lisses)

# Cette méthode permet de calculer le masque des biseaux (faces inclinées de 12 à 60° sur la face de la lame), à
# partir de la normale objet (ombrage plat) : ni la face plane, ni les flancs.
def masque_biseau(nt):
    tc = nd(nt, "ShaderNodeTexCoord", -1400, -2600)
    sn = nd(nt, "ShaderNodeSeparateXYZ", -1250, -2600)
    lien(nt, tc.outputs["Normal"], sn.inputs["Vector"])
    ay = op(nt, "ABSOLUTE", sn.outputs["Y"], None, -1100, -2600)
    return op(nt, "MULTIPLY", seuil(nt, ay, 0.45, 0.6, -950, -2600),
              op(nt, "SUBTRACT", 1.0, seuil(nt, ay, 0.985, 0.995, -950, -2750), -800, -2700), -650, -2650), tc


# Cette méthode permet de créer un acier : M1 poli (gris clair, rayures fines dans le sens de la lame, biseaux miroir)
# ou M2 forgé noirci (face sombre satinée martelée, biseaux affûtés en acier clair brillant).
def matiere_acier(nom, forge=False, pommeau_=False):
    m = bpy.data.materials.new(nom)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    biseau, tc = masque_biseau(nt)
    if pommeau_:  # le pommeau n'a pas de biseaux : même acier que la face de la lame
        biseau = op(nt, "MULTIPLY", biseau, 0.0, -500, -2650)
    # rayures fines dans le sens de la lame (Z) : bruit très étiré en Z
    mp = nd(nt, "ShaderNodeMapping", -1250, -300)
    lien(nt, tc.outputs["Object"], mp.inputs["Vector"])
    mp.inputs["Scale"].default_value = (400.0, 400.0, 4.0)
    ray = nd(nt, "ShaderNodeTexNoise", -1100, -300)
    ray.inputs["Scale"].default_value, ray.inputs["Detail"].default_value = 1.0, 4.0
    lien(nt, mp.outputs["Vector"], ray.inputs["Vector"])
    bsdf = nd(nt, "ShaderNodeBsdfPrincipled", 400, 0)
    bsdf.inputs["Metallic"].default_value = 1.0
    if forge:
        face_c, face_r = (0.035, 0.034, 0.036), 0.42
        tran_c, tran_r = (0.80, 0.80, 0.82), 0.10
        # martelage : creux larges et doux (Voronoï), légers
        mart = nd(nt, "ShaderNodeTexVoronoi", -1100, -700)
        mart.inputs["Scale"].default_value = 22.0
        lien(nt, tc.outputs["Object"], mart.inputs["Vector"])
        relief = op(nt, "MULTIPLY", mart.outputs["Distance"], 1.0, -900, -700)
        var = nd(nt, "ShaderNodeTexNoise", -1100, 300)
        var.inputs["Scale"].default_value = 6.0
        lien(nt, tc.outputs["Object"], var.inputs["Vector"])
        face_col = melange(nt, op(nt, "MULTIPLY", var.outputs["Fac"], 0.5, -900, 300), face_c, (0.06, 0.055, 0.05),
                           -700, 300)
    else:
        face_c, face_r = (0.62, 0.62, 0.64), 0.28
        tran_c, tran_r = (0.80, 0.80, 0.82), 0.05
        relief = op(nt, "MULTIPLY", ray.outputs["Fac"], 0.4, -900, -700)
        face_col = melange(nt, 1.0, face_c, face_c, -700, 300)
    c = melange(nt, biseau, face_col, tran_c, 0, 200)
    lien(nt, c, bsdf.inputs["Base Color"])
    rug_face = op(nt, "ADD", face_r, op(nt, "MULTIPLY", op(nt, "SUBTRACT", ray.outputs["Fac"], 0.5, -800, -400),
                                         0.25, -650, -400), -500, -400)
    rug = nd(nt, "ShaderNodeMix", 150, -300, data_type="FLOAT")
    lien(nt, biseau, rug.inputs[0])
    lien(nt, rug_face, rug.inputs[2])
    rug.inputs[3].default_value = tran_r
    lien(nt, rug.outputs[0], bsdf.inputs["Roughness"])
    bump = nd(nt, "ShaderNodeBump", 250, -700)
    bump.inputs["Strength"].default_value = 0.25 if forge else 0.08
    bump.inputs["Distance"].default_value = 0.01 if forge else 0.002
    lien(nt, op(nt, "MULTIPLY", relief, op(nt, "SUBTRACT", 1.0, biseau, 0, -800), 100, -750), bump.inputs["Height"])
    lien(nt, bump.outputs["Normal"], bsdf.inputs["Normal"])
    sortie = nd(nt, "ShaderNodeOutputMaterial", 700, 0)
    lien(nt, bsdf.outputs["BSDF"], sortie.inputs["Surface"])
    return m


# ── lumière commune à toutes les variantes : soleils, deux grandes sources rectangulaires (reflets du métal et du
# verre) et environnement gris visible dans les reflets seulement (fond noir pour la caméra) ──
if E("MIASMA_LUMIERE_COMMUNE", "1") == "1":
    for nom_, pos, force in (("RefletDroite", cible + droite * 6 + haut_v * 5 - f * 6, 400.0),
                             ("RefletGauche", cible - droite * 7 + haut_v * 1 - f * 2, 150.0)):
        la = bpy.data.lights.new(nom_, "AREA")
        la.shape, la.size, la.size_y, la.energy = "RECTANGLE", 3.0, 8.0, force * float(E("MIASMA_REFLETS", "0.4"))
        lo_ = bpy.data.objects.new(nom_, la)
        sc.collection.objects.link(lo_)
        lo_.location = pos
        lo_.rotation_euler = (cible - pos).to_track_quat("-Z", "Y").to_euler()
    wn = sc.world.node_tree
    fond_ = next(n for n in wn.nodes if n.type == "BACKGROUND")
    sortie_w = next(n for n in wn.nodes if n.type == "OUTPUT_WORLD")
    lp = nd(wn, "ShaderNodeLightPath", -600, 300)
    ciel = nd(wn, "ShaderNodeBackground", -300, -200)
    grad = nd(wn, "ShaderNodeTexGradient", -900, -200)
    tcw = nd(wn, "ShaderNodeTexCoord", -1100, -200)
    lien(wn, tcw.outputs["Generated"], grad.inputs["Vector"])
    rampe = nd(wn, "ShaderNodeValToRGB", -700, -200)
    rampe.color_ramp.elements[0].color = (0.02, 0.02, 0.025, 1)
    rampe.color_ramp.elements[1].color = (0.35, 0.35, 0.38, 1)
    lien(wn, grad.outputs["Fac"], rampe.inputs["Fac"])
    lien(wn, rampe.outputs["Color"], ciel.inputs["Color"])
    mixw = nd(wn, "ShaderNodeMixShader", 0, 0)
    lien(wn, lp.outputs["Is Camera Ray"], mixw.inputs["Fac"])
    lien(wn, ciel.outputs["Background"], mixw.inputs[1])
    lien(wn, fond_.outputs["Background"], mixw.inputs[2])
    lien(wn, mixw.outputs["Shader"], sortie_w.inputs["Surface"])

fabrique = matiere_pierre_scan if E("MIASMA_PIERRE", "grenue") == "scan" else matiere_pierre_grenue
PIERRE = fabrique("PierreA")
if E("MIASMA_CASSE", "0") == "1":  # cassures de la lame (#694) : même pierre, non polie, gardée dans le fichier
    matiere_pierre_grenue("PierreCasse", casse=True).use_fake_user = True


# Cette méthode permet d'ajouter à la matière de la lame les micro-veines de la chair (étape 4, chair4_microveines.py)
# lorsque la chair posée en fournit : couleur bordeaux sombre et léger relief, sur le côté de l'œil (normale −Y, biseaux compris) seulement.
def ajouter_microveines(m, dos):
    import json

    f_ = dos / "microveines.png"
    if not f_.exists():
        return
    pl_ = json.loads((dos / "plan.json").read_text(encoding="utf-8"))
    oc_ = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
    nt = m.node_tree
    b_ = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    geo_ = nd(nt, "ShaderNodeNewGeometry", -400, -6000)
    sxyz = nd(nt, "ShaderNodeSeparateXYZ", -250, -6000)
    lien(nt, geo_.outputs["Position"], sxyz.inputs["Vector"])
    u_ = op(nt, "DIVIDE", op(nt, "SUBTRACT", sxyz.outputs["X"], oc_[0] + pl_["u_min"]), pl_["lu"])
    v_ = op(nt, "DIVIDE", op(nt, "SUBTRACT", sxyz.outputs["Z"], oc_[2] + pl_["v_min"]), pl_["lv"])
    cxyz = nd(nt, "ShaderNodeCombineXYZ", 0, -6000)
    lien(nt, u_, cxyz.inputs["X"])
    lien(nt, v_, cxyz.inputs["Y"])
    ti = nd(nt, "ShaderNodeTexImage", 150, -6000, extension="CLIP")
    ti.image = bpy.data.images.load(str(f_))
    ti.image.colorspace_settings.name = "Non-Color"
    lien(nt, cxyz.outputs["Vector"], ti.inputs["Vector"])
    sc_ = nd(nt, "ShaderNodeSeparateColor", 350, -6000)
    lien(nt, ti.outputs["Color"], sc_.inputs["Color"])
    nxyz = nd(nt, "ShaderNodeSeparateXYZ", -250, -6200)
    lien(nt, geo_.outputs["Normal"], nxyz.inputs["Vector"])
    face_ = op(nt, "LESS_THAN", nxyz.outputs["Y"], -0.2)  # côté de l'œil, biseaux compris
    fc = op(nt, "MULTIPLY", sc_.outputs[0], face_)
    fr = op(nt, "MULTIPLY", sc_.outputs[1], face_)
    src = b_.inputs["Base Color"].links[0].from_socket
    if os.environ.get("CHAIR_6") == "1":  # étape 6 : ombre de contact cuite au pied de la chair (canal B), vers le noir
        k_ct = op(nt, "MULTIPLY", op(nt, "MULTIPLY", sc_.outputs[2], face_), float(E("CHAIR6_CONTACT", "0.75")))
        src = melange(nt, k_ct, src, (0.006, 0.004, 0.004), 500, -6100)
    coul_ = tuple(float(x) for x in E("CHAIR_MV_COUL", "0.110,0.020,0.045" if os.environ.get("CHAIR_5") == "1" else "0.085,0.012,0.032").split(","))
    lien(nt, melange(nt, op(nt, "MULTIPLY", fc, float(E("CHAIR_MV_FORCE", "0.92"))), src, coul_, 600, -6000), b_.inputs["Base Color"])
    # relief : une bosse fine (la veine est posée sur la pierre), plus lisse (humide)
    nsrc = b_.inputs["Normal"].links[0].from_socket if b_.inputs["Normal"].links else None
    bp_ = nd(nt, "ShaderNodeBump", 600, -6200)
    bp_.inputs["Strength"].default_value = float(E("CHAIR_MV_RELIEF", "2.2" if os.environ.get("CHAIR_5") == "1" else "1.6"))
    bp_.inputs["Distance"].default_value = 0.002
    lien(nt, fr, bp_.inputs["Height"])
    if nsrc is not None:
        lien(nt, nsrc, bp_.inputs["Normal"])
    lien(nt, bp_.outputs["Normal"], b_.inputs["Normal"])
    rsrc = b_.inputs["Roughness"].links[0].from_socket
    lien(nt, op(nt, "SUBTRACT", rsrc, op(nt, "MULTIPLY", fc, 0.15), clamp=True), b_.inputs["Roughness"])
    print("MICRO veines ajoutées", f_)


if CHAIR:
    ajouter_microveines(PIERRE, Path(CHAIR).parent)
    # étape 6 : la chair fournit sa propre sclère (globe fixe : dégradé, vaisseaux, ombre de paupière cuits)
    # jonction (étape 1) : MIASMA_SCLERE impose une sclère d'une autre variante (chair G_E1 + œil de H_N)
    scl_ = Path(E("MIASMA_SCLERE", str(Path(CHAIR).parent / "oeil_sclere.png")))
    if scl_.exists() and "OeilSclere" in bpy.data.materials:
        for n_ in bpy.data.materials["OeilSclere"].node_tree.nodes:
            if n_.type == "TEX_IMAGE":
                n_.image = bpy.data.images.load(str(scl_))
                print("SCLERE remplacée", scl_)
affecte(pommeau, fabrique("PierreSombre", sombre=True))
if "A" in ETAPES:
    affecte(lame, PIERRE)
    rendu(E("MIASMA_NOM", "etape2_A_34"))
if "scene" in ETAPES:  # jonction (reprise 8) : la scène de la pierre A est seulement enregistrée, sans rendu
    affecte(lame, PIERRE)
if "B" in ETAPES:
    affecte(lame, matiere_obsidienne("ObsidienneB"))
    affecte(pommeau, matiere_obsidienne("ObsidienneB_pommeau"))
    rendu("etape2_B_34")
    affecte(pommeau, bpy.data.materials["PierreSombre"])
for cle_, forge_ in (("M1", False), ("M2", True)):
    if cle_ in ETAPES:
        mat_ = matiere_acier(f"Acier{cle_}", forge_)
        affecte(lame, mat_)
        affecte(pommeau, matiere_acier(f"Acier{cle_}_pommeau", forge_, pommeau_=True))
        rendu(f"etape2_{cle_}_34")
        affecte(pommeau, bpy.data.materials["PierreSombre"])
if "cuire" in ETAPES:
    affecte(lame, PIERRE)
    nt = PIERRE.node_tree
    sc.cycles.samples = 16
    imgs = {}
    t0 = time.time()
    for typ, nom, couleur in (("DIFFUSE", "couleur", True), ("ROUGHNESS", "rugosite", False),
                              ("NORMAL", "normales", False)):
        im = bpy.data.images.new(f"miasma_lame_{nom}", 1024, 1024, alpha=False)
        im.colorspace_settings.name = "sRGB" if couleur else "Non-Color"
        n_im = nd(nt, "ShaderNodeTexImage", 1300, 0)
        n_im.image = im
        nt.nodes.active = n_im
        kw = {"pass_filter": {"COLOR"}} if typ == "DIFFUSE" else {}
        bpy.ops.object.bake(type=typ, margin=8, use_clear=True, **kw)
        im.filepath_raw = str(TEX / f"miasma_lame_{nom}.png")
        im.file_format = "PNG"
        im.save()
        nt.nodes.remove(n_im)
        imgs[nom] = im
    print(f"CUISSON {time.time() - t0:.1f}s")
    # matière cuite seule : 3 cartes branchées sur un Principled
    mc = bpy.data.materials.new("PierreA_cuite")
    mc.use_nodes = True
    t2 = mc.node_tree
    b2 = next(n for n in t2.nodes if n.type == "BSDF_PRINCIPLED")
    uv = nd(t2, "ShaderNodeUVMap", -900, 0)
    for nom, prise in (("couleur", "Base Color"), ("rugosite", "Roughness")):
        ni = nd(t2, "ShaderNodeTexImage", -600, 300 if nom == "couleur" else 0)
        ni.image = imgs[nom]
        lien(t2, uv.outputs["UV"], ni.inputs["Vector"])
        lien(t2, ni.outputs["Color"], b2.inputs[prise])
    nn = nd(t2, "ShaderNodeTexImage", -600, -300)
    nn.image = imgs["normales"]
    lien(t2, uv.outputs["UV"], nn.inputs["Vector"])
    nm = nd(t2, "ShaderNodeNormalMap", -300, -300)
    lien(t2, nn.outputs["Color"], nm.inputs["Color"])
    lien(t2, nm.outputs["Normal"], b2.inputs["Normal"])
    b2.inputs["Specular IOR Level"].default_value = 0.35
    affecte(lame, mc)
    sc.cycles.samples = ECH
    rendu("etape2_A_cuit_34")
if "oeil" in ETAPES and oeil_iris:
    # gros plans de l'œil posé : vues (face, rasant à 30° du plan de la lame) × poses de la pupille (rotation de
    # OeilIris autour de son pivot, en degrés autour de ses axes locaux X et Y) ; lumières de la lame inchangées
    affecte(lame, PIERRE)
    bpy.context.view_layer.update()  # matrices monde à jour après le changement de parent
    globe_ = sc.objects["OeilGlobe"]
    c_ = globe_.matrix_world.translation.copy()
    n_ = (globe_.matrix_world.to_3x3() @ Vector((0, 0, 1))).normalized()
    print("OEIL centre", tuple(round(v, 3) for v in c_), "normale", tuple(round(v, 3) for v in n_))
    repos_ = oeil_iris.matrix_world.copy()
    sc.cycles.samples = int(E("MIASMA_OEIL_ECH", "96"))
    sc.render.resolution_x = sc.render.resolution_y = int(E("MIASMA_OEIL_RES", "800"))
    cam.data.type, cam.data.lens = "PERSP", float(E("MIASMA_OEIL_FOCALE", "300"))
    var_ = E("MIASMA_OEIL_NOM", "V1")
    vues_ = {"face": n_, "rasant": (n_ * math.sin(math.radians(30)) + Vector((-1, 0, 0)) * math.cos(math.radians(30))).normalized()}
    for vue_ in E("MIASMA_OEIL_VUES", "face,rasant").split(","):
        dec_ = Vector(tuple(float(x) for x in E("MIASMA_OEIL_DECAL", "0,0,0").split(",")))  # recentrage (vue d'ensemble)
        cam.location = c_ + dec_ + vues_[vue_] * float(E("MIASMA_OEIL_DIST", "12"))
        cam.rotation_euler = (c_ + dec_ - cam.location).to_track_quat("-Z", "Y").to_euler()
        for pose_ in E("MIASMA_OEIL_POSES", "centre:0:0").split(","):
            nom_p, ax_, ay_ = pose_.split(":")
            oeil_iris.matrix_world = repos_ @ Matrix.Rotation(math.radians(float(ax_)), 4, "X") @ Matrix.Rotation(
                math.radians(float(ay_)), 4, "Y")
            rendu(f"{E('MIASMA_OEIL_PREFIXE', 'oeil2')}_{var_}_{vue_}_{nom_p}")
    oeil_iris.matrix_world = repos_
# avec l'œil, le fichier de travail va à côté de l'œil : miasma_matiere.blend (sans œil) reste la sortie de référence
sortie_blend = Path(OEIL).parent / "miasma_matiere_oeil.blend" if OEIL else ICI / "miasma_matiere.blend"
if CHAIR:  # avec la chair, le fichier de travail va à côté d'elle
    sortie_blend = Path(CHAIR).parent / "miasma_matiere_chair.blend"
if E("MIASMA_SORTIE_BLEND"):  # jonction : fichier de travail à part, la chair figée n'est pas réécrite
    sortie_blend = Path(E("MIASMA_SORTIE_BLEND"))
    sortie_blend.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(sortie_blend))
print("FIN")
