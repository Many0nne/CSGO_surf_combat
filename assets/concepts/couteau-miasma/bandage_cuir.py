# Manche (#694), bandage, arrêt B : matière « cuir usé » de la bande (et du bas gardé, et de l'âme) : vieux cuir
# brun-gris sombre, mat et sec ; tranches et bouts plus sombres avec par endroits un liseré brun-rouge sur la coupe ;
# usure plus claire sur les arêtes du dessus et les plis ; grain fin, craquelures légères dans les plis de tension ;
# taches sombres vers le bas (contact de la chair). Tout se cuit en cartes (couleur, normales, rugosité) : coordonnées
# objet, attributs de maillage (« tranche », « pli ») et nœud Bevel, rien qui dépende de la vue.
#   blender -b --factory-startup --python bandage_cuir.py -- <dossier> B   → bandage/B/miasma_jonction.blend (en place)
import sys
from pathlib import Path

import bpy

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, VAR = Path(ARGS[0]), ARGS[1]
F = ICI / "bandage" / VAR / "miasma_jonction.blend"
bpy.ops.wm.open_mainfile(filepath=str(F))
sc = bpy.context.scene


# Cette méthode permet d'ajouter un nœud de shader par son type à une position donnée, avec des propriétés.
def nd(nt, typ, x=0, y=0, **props):
    n = nt.nodes.new(typ)
    n.location = (x, y)
    for k, v in props.items():
        setattr(n, k, v)
    return n


# Cette méthode permet de créer un nœud mathématique (opération, entrées a, b) et de renvoyer sa sortie.
def op(nt, operation, a, b=None, x=0, y=0):
    n = nd(nt, "ShaderNodeMath", x, y, operation=operation, use_clamp=True)
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            nt.links.new(v, n.inputs[i])
    return n.outputs[0]


# Cette méthode permet de remapper une valeur entre deux seuils (lissé ; lo > hi inverse le sens).
def seuil(nt, v, lo, hi, x=0, y=0):
    n = nd(nt, "ShaderNodeMapRange", x, y, interpolation_type="SMOOTHSTEP")
    nt.links.new(v, n.inputs["Value"])
    n.inputs["From Min"].default_value, n.inputs["From Max"].default_value = lo, hi
    return n.outputs["Result"]


# Cette méthode permet de mélanger deux couleurs (prises ou valeurs RGB) selon un facteur, en mode donné.
def mel(nt, fac, a, b, mode="MIX", x=0, y=0):
    n = nd(nt, "ShaderNodeMix", x, y, data_type="RGBA", blend_type=mode, clamp_result=True)
    ins = [i for i in n.inputs if i.type == "RGBA"]
    for prise, v in ((n.inputs["Factor"], fac), (ins[0], a), (ins[1], b)):
        if isinstance(v, (int, float)):
            prise.default_value = v
        elif isinstance(v, tuple):
            prise.default_value = (*v, 1.0)
        else:
            nt.links.new(v, prise)
    return next(o for o in n.outputs if o.type == "RGBA")


# Cette méthode permet de créer un bruit sur les coordonnées objet (échelle, détail) et de renvoyer sa valeur.
def bruit(nt, tc, echelle, detail, x=0, y=0, rugo=0.55):
    n = nd(nt, "ShaderNodeTexNoise", x, y)
    n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = echelle, detail
    n.inputs["Roughness"].default_value = rugo
    nt.links.new(tc.outputs["Object"], n.inputs["Vector"])
    return n.outputs["Fac"]


# Cette méthode permet de construire la matière cuir usé (couleur, rugosité, relief) décrite en tête du fichier.
def cuir_use():
    m = bpy.data.materials.new("CuirUse")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tc = nd(nt, "ShaderNodeTexCoord", -2200, 0)
    a_tr = nd(nt, "ShaderNodeAttribute", -2200, 400, attribute_name="tranche").outputs["Fac"]
    a_pli = nd(nt, "ShaderNodeAttribute", -2200, 600, attribute_name="pli").outputs["Fac"]
    a_bord = nd(nt, "ShaderNodeAttribute", -2200, 800, attribute_name="bord").outputs["Fac"]
    sep = nd(nt, "ShaderNodeSeparateXYZ", -2000, 200)
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    # grain fin : pores (Voronoi) et peau (bruit fin)
    vo = nd(nt, "ShaderNodeTexVoronoi", -1900, -100)
    vo.inputs["Scale"].default_value = 240.0
    nt.links.new(tc.outputs["Object"], vo.inputs["Vector"])
    pores = seuil(nt, vo.outputs["Distance"], 0.05, 0.45, -1700, -100)
    peau = bruit(nt, tc, 90.0, 6.0, -1900, -300)
    grain = op(nt, "ADD", op(nt, "MULTIPLY", pores, 0.6), op(nt, "MULTIPLY", peau, 0.4))
    # plat : brun-gris moyen, un peu chaud, marbré de plaques plus claires / plus sombres
    marb = seuil(nt, bruit(nt, tc, 6.0, 3.0, -1900, 100), 0.38, 0.66, -1700, 100)
    col = mel(nt, marb, (0.058, 0.040, 0.030), (0.094, 0.068, 0.052), x=-1500, y=100)
    col = mel(nt, op(nt, "MULTIPLY", op(nt, "SUBTRACT", 1.0, grain), 0.30), col, (0.036, 0.027, 0.022), x=-1300, y=100)
    ronge = seuil(nt, bruit(nt, tc, 28.0, 4.0, -1700, -700), 0.42, 0.6, -1500, -700)
    # usure claire des crêtes de pli
    usure = op(nt, "MULTIPLY", op(nt, "MULTIPLY", seuil(nt, a_pli, 0.25, 0.8), 0.8), ronge)
    col = mel(nt, op(nt, "MULTIPLY", usure, 0.7), col, (0.12, 0.095, 0.078), x=-1100, y=100)
    # liseré d'usure clair le long des bords (rang « bord » à 0,004 du bord), usé par plaques : largeur 0,004 à 0,012
    # (seuil variable sur le dégradé de l'attribut), interrompu sur ~25 % de la longueur, plus marqué là où c'est exposé
    # (attribut « expo » : face, croisements)
    a_expo = nd(nt, "ShaderNodeAttribute", -2200, 1000, attribute_name="expo").outputs["Fac"]
    n_larg = bruit(nt, tc, 12.0, 2.0, -1900, 900)
    seuil_l = op(nt, "ADD", 0.895, op(nt, "MULTIPLY", seuil(nt, n_larg, 0.35, 0.65), 0.095))
    lis_b = op(nt, "MULTIPLY", op(nt, "SUBTRACT", a_bord, seuil_l), 50.0)  # 0 → 1 sur 0,02 au-dessus du seuil
    coupe = seuil(nt, bruit(nt, tc, 7.0, 2.0, -1900, 1100), 0.40, 0.46, -1700, 1100)  # interruptions
    lis_b = op(nt, "MULTIPLY", op(nt, "MULTIPLY", lis_b, coupe), op(nt, "SUBTRACT", 1.0, a_tr))
    lis_b = op(nt, "MULTIPLY", lis_b, op(nt, "ADD", 0.35, op(nt, "MULTIPLY", a_expo, 0.65)))
    lis_b = op(nt, "MULTIPLY", lis_b, op(nt, "ADD", 0.8, op(nt, "MULTIPLY", ronge, 0.2)))
    col = mel(nt, lis_b, col, (2.2, 2.1, 2.0), mode="MULTIPLY", x=-1000, y=100)
    # craquelures légères dans les plis de tension (Voronoi, distance au bord)
    vc = nd(nt, "ShaderNodeTexVoronoi", -1900, -900, feature="DISTANCE_TO_EDGE")
    vc.inputs["Scale"].default_value = 75.0
    nt.links.new(tc.outputs["Object"], vc.inputs["Vector"])
    fente = op(nt, "SUBTRACT", 1.0, seuil(nt, vc.outputs["Distance"], 0.0, 0.05, -1700, -900))
    craq = op(nt, "MULTIPLY", fente, op(nt, "MULTIPLY", seuil(nt, a_pli, 0.2, 0.7), ronge))
    col = mel(nt, op(nt, "MULTIPLY", craq, 0.8), col, (0.016, 0.012, 0.010), x=-900, y=100)
    # taches sombres vers le bas (là où la chair touche), un peu rougies
    bas = seuil(nt, sep.outputs["Z"], 0.80, 0.40, -1700, 300)
    tache = op(nt, "MULTIPLY", bas, seuil(nt, bruit(nt, tc, 5.0, 4.0, -1900, 300), 0.45, 0.62))
    col = mel(nt, op(nt, "MULTIPLY", tache, 0.7), col, (0.030, 0.014, 0.012), x=-700, y=100)
    # tranches et bouts : brun-rouge sombre (pas noir), plus rouge par endroits sur la coupe
    lis = seuil(nt, bruit(nt, tc, 16.0, 3.0, -1900, 500), 0.46, 0.56, -1700, 500)
    c_tr = mel(nt, lis, (0.034, 0.013, 0.009), (0.075, 0.022, 0.014), x=-900, y=400)
    col = mel(nt, a_tr, col, c_tr, x=-500, y=100)
    # ombre de contact sous chaque recouvrement (occlusion locale, cuisable)
    ao = nd(nt, "ShaderNodeAmbientOcclusion", -700, -200, samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 0.035
    fac_ao = op(nt, "ADD", 0.15, op(nt, "MULTIPLY", ao.outputs["AO"], 0.85))
    col = mel(nt, 1.0, col, fac_ao, mode="MULTIPLY", x=-300, y=100)
    nt.links.new(col, bsdf.inputs["Base Color"])
    # rugosité : mat et sec ; usure un peu plus lisse, coupe plus sèche
    rug = op(nt, "ADD", 0.80, op(nt, "MULTIPLY", grain, 0.06))
    rug = op(nt, "SUBTRACT", rug, op(nt, "MULTIPLY", op(nt, "MAXIMUM", usure, lis_b), 0.14))
    rug = op(nt, "ADD", rug, op(nt, "MULTIPLY", a_tr, 0.08))
    nt.links.new(rug, bsdf.inputs["Roughness"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.3
    # relief : grain et craquelures (creux)
    haut = op(nt, "SUBTRACT", op(nt, "MULTIPLY", grain, 0.5), op(nt, "MULTIPLY", craq, 0.8))
    bp = nd(nt, "ShaderNodeBump", -300, -300)
    bp.inputs["Strength"].default_value = 0.35
    bp.inputs["Distance"].default_value = 0.0015
    nt.links.new(haut, bp.inputs["Height"])
    nt.links.new(bp.outputs["Normal"], bsdf.inputs["Normal"])
    return m


CUIR = cuir_use()
for nom in ("Bande", "Poignee"):
    ob = sc.objects[nom]
    ob.data.materials.clear()
    ob.data.materials.append(CUIR)
    for p in ob.data.polygons:
        p.material_index = 0
bpy.ops.wm.save_as_mainfile(filepath=str(F))
print("CUIR", F)
