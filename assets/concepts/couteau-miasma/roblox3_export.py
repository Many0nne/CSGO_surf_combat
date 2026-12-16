# Préparation Roblox (#694), étape 3 : paquet d'export de MIASMA (rien n'est publié).
#   prepare : depuis roblox/miasma_roblox_cuit.blend, une scène qui ne contient que les MeshParts : pièces détachées de
#             leur parent, transformations appliquées, origine au centre de la boîte (OeilIris et OeilCornee : au centre de
#             la sphère, leur pivot de rotation), Bande + BandeAme jointes ; cartes copiées sous le nom des pièces ;
#             miasma.json (pièces, repères, débattement, échelle) → roblox/export/miasma_export.blend, *.png, miasma.json
#   Les FBX se font ensuite pièce par pièce avec tools/export_mesh_fbx.py (rotation de 180° autour de Z du dépôt) :
#     blender -b roblox/export/miasma_export.blend --factory-startup --python tools/export_mesh_fbx.py -- <Piece>.fbx --only <Piece>
#   blender -b --factory-startup --python roblox3_export.py -- <dossier> prepare
import json
import shutil
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI = Path(ARGS[0])
R = ICI / "roblox"
E = R / "export"
E.mkdir(exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
for lc in bpy.context.view_layer.layer_collection.children:
    lc.exclude = False
PIECES = ["LameFace", "LameDos", "LameBords", "Chair", "VeinesManche", "Bande", "Pommeau", "OeilGlobe", "OeilIris", "OeilCornee"]
REPERES = {n: list(bpy.data.objects[n].matrix_world.translation) for n in ("PriseBasse", "PriseHaute", "Pointe", "OeilCentre")}
PIVOT_OEIL = bpy.data.objects["OeilIris"].matrix_world.translation.copy()  # centre de la sphère (enfoncée de 0,08 sous OeilCentre)
REPERES["PivotOeil"] = list(PIVOT_OEIL)
roblox = lambda v: [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]  # noqa: E731  (Blender (x, y, z) → Roblox (x, z, -y))

# ── bande + âme : une seule MeshPart ──
bande, ame = bpy.data.objects["Bande"], bpy.data.objects["BandeAme"]
for o in bpy.context.view_layer.objects:
    o.select_set(False)
bande.select_set(True)
ame.select_set(True)
bpy.context.view_layer.objects.active = bande
bpy.ops.object.join()

# ── tout le reste hors de la scène d'export ──
garder = {bpy.data.objects[n] for n in PIECES}
for o in list(bpy.data.objects):
    if o not in garder:
        bpy.data.objects.remove(o, do_unlink=True)

info = {"echelle": {}, "pieces": {}, "reperes": {}, "notes": []}
for nom in PIECES:
    ob = bpy.data.objects[nom]
    mw = ob.matrix_world.copy()
    ob.parent = None
    ob.data.transform(mw)  # transformations appliquées au maillage
    ob.matrix_world = Matrix.Identity(4)
    me = ob.data
    co = np.array([tuple(v.co) for v in me.vertices])
    mn, mx = co.min(0), co.max(0)
    centre = Vector(((mn + mx) / 2).tolist())
    pivot = PIVOT_OEIL.copy() if nom in ("OeilIris", "OeilCornee") else centre
    me.transform(Matrix.Translation(-pivot))
    ob.location = pivot
    # cartes
    cartes = {}
    for s in ("Couleur", "Normales", "Rugosite"):
        src = R / "cartes" / f"{nom}_{s}.png"
        if src.exists():
            shutil.copy(src, E / f"{nom}_{s}.png")
            cartes[s] = f"{nom}_{s}.png"
    if nom in ("OeilGlobe", "OeilIris"):  # cartes validées de l'œil (sclère H_N, iris), sans reflet peint
        img = next(n.image for m in me.materials for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image)
        shutil.copy(bpy.path.abspath(img.filepath, library=img.library), E / f"{nom}_Couleur.png")
        cartes["Couleur"] = f"{nom}_Couleur.png"
    taille = mx - mn
    info["pieces"][nom] = {
        "triangles": sum(len(p.vertices) - 2 for p in me.polygons),
        "taille_studs_roblox": [round(float(taille[0]), 4), round(float(taille[2]), 4), round(float(taille[1]), 4)],
        "origine_blender": [round(float(c), 4) for c in pivot],
        "origine_roblox": roblox(pivot),
        "centre_boite_roblox": roblox(centre),
        "pivot_offset_roblox": roblox(pivot - centre),  # Roblox recentre la MeshPart sur sa boîte : PivotOffset à poser
        "cartes": cartes,
    }
    print("PIECE", nom, json.dumps(info["pieces"][nom]))

P = info["pieces"]
P["Bande"]["proprietes"] = {"DoubleSided": True,
                            "raison": "feuille de cuir : dessous de rabats et croisements visibles par l'envers (≈ 400 "
                                      "échantillons entre Z 0,75 et 1,0)"}
P["OeilGlobe"]["proprietes"] = {"Roughness": 0.18, "raison": "sclère : rugosité constante de la matière haute, pas de carte"}
P["OeilIris"]["proprietes"] = {"Roughness": 0.45, "AlphaMode": "Transparency",
                               "raison": "le bord de l'iris est découpé par l'alpha de sa carte",
                               "pivot": "rotation autour de l'origine (centre de la sphère) ; OeilCornee tourne avec lui"}
P["OeilCornee"]["proprietes"] = {
    "a_comparer_en_jeu": {"A": {"Material": "Glass", "Transparency": 0.6, "Reflectance": 0.4},
                          "B": "pièce supprimée (aucun reflet)"},
    "raison": "transparente et brillante dans Blender ; pas de carte. Elle tourne avec l'iris (même pivot)"}
for n in ("LameFace", "LameDos", "LameBords", "Chair", "VeinesManche", "Bande", "Pommeau"):
    P[n].setdefault("proprietes", {})["SurfaceAppearance"] = "ColorMap, NormalMap, RoughnessMap ; pas de MetalnessMap (aucun métal)"
for n, v in REPERES.items():
    info["reperes"][n] = {"blender": [round(c, 4) for c in v], "roblox": roblox(v)}
pose = json.loads((ICI / "chair" / "J10" / "pose_roblox.json").read_text(encoding="utf-8"))
info["debattement_pupille_deg"] = {"par_direction": pose["debattement_deg"], "retenu": pose["debattement_retenu"],
                                   "note": "angle de l'iris (et de la cornée) autour du centre de la sphère avant contact "
                                           "avec la chair, depuis la pose exportée"}
zs = [v for n in PIECES for v in (P[n]["origine_blender"][2] - P[n]["taille_studs_roblox"][1] / 2,
                                  P[n]["origine_blender"][2] + P[n]["taille_studs_roblox"][1] / 2)]
info["echelle"] = {"longueur_studs": round(max(zs) - min(zs), 3), "unite": "1 unité Blender = 1 stud",
                   "axes": "Roblox (x, y, z) = Blender (x, z, -y) une fois le FBX importé (rotation de 180° de "
                           "tools/export_mesh_fbx.py)"}
info["triangles_total"] = sum(P[n]["triangles"] for n in PIECES)
info["notes"] = ["Repère de l'arme : origine Blender (0, 0, 0) = haut de la lame au milieu du manche ; la pointe vers -Z "
                 "Blender (-Y Roblox), la face de l'œil vers -Y Blender (+Z Roblox).",
                 "Positions des pièces (origine_roblox) relatives à ce repère : les poser telles quelles dans un Model.",
                 "Specular IOR Level du cuir (0,3) et de la pierre : pas d'équivalent Roblox."]
(E / "miasma.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(E / "miasma_export.blend"))
print("TOTAL", info["triangles_total"], "LONGUEUR", info["echelle"]["longueur_studs"])
