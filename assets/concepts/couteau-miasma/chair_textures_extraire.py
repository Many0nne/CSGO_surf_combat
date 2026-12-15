# Chair, étape 1 reprise 3 (#694) : extraction des cartes d'une matière BlenderKit téléchargée, sans exécuter de script.
#   blender -b --factory-startup --disable-autoexec <fichier.blend> --python chair_textures_extraire.py -- <dossier>
# Écrit dans <dossier>/cartes/ chaque image utilisée par la matière (octets d'origine), renommée selon la prise du Principled
# qu'elle alimente (couleur, normales, rugosite, relief, autre_<nom>), et cartes.json (graphe résumé).
import json
import os
import sys

import bpy

DOS = sys.argv[sys.argv.index("--") + 1]
OUT = os.path.join(DOS, "cartes")
os.makedirs(OUT, exist_ok=True)


# Cette méthode permet de remonter les liens depuis une image jusqu'à la première prise de Principled qu'elle alimente.
def prise(nt, noeud, vus=None):
    vus = vus or set()
    if noeud.name in vus:
        return None
    vus.add(noeud.name)
    for s in noeud.outputs:
        for l in s.links:
            n2 = l.to_node
            if n2.type == "BSDF_PRINCIPLED":
                return l.to_socket.name
            if n2.type == "NORMAL_MAP":
                return "Normal"
            if n2.type == "BUMP":
                return "Height"
            if n2.type == "DISPLACEMENT" or n2.type == "OUTPUT_MATERIAL":
                return "Displacement"
            r = prise(nt, n2, vus)
            if r:
                return r
    return None


NOMS = {"Base Color": "couleur", "Normal": "normales", "Roughness": "rugosite", "Height": "relief", "Displacement": "relief",
        "Specular IOR Level": "speculaire", "Subsurface Weight": "sss", "Metallic": "metal"}
res = {"materiaux": []}
for m in bpy.data.materials:
    if not m.use_nodes:
        continue
    nt = m.node_tree
    dm = {"nom": m.name, "images": [], "noeuds": sorted({n.type for n in nt.nodes})}
    for n in nt.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            p = prise(nt, n) or "autre"
            nom = NOMS.get(p, "autre_" + p.replace(" ", "_"))
            im = n.image
            # image empaquetée : octets d'origine écrits tels quels (extension d'après leur signature)
            data = im.packed_file.data if im.packed_file else open(bpy.path.abspath(im.filepath), "rb").read()
            ext = ".png" if data[:4] == b"\x89PNG" else (".jpg" if data[:2] == b"\xff\xd8" else ".bin")
            chemin = os.path.join(OUT, f"{nom}{ext}")
            k = 2
            while os.path.exists(chemin):
                chemin = os.path.join(OUT, f"{nom}_{k}{ext}")
                k += 1
            open(chemin, "wb").write(data)
            dm["images"].append({"image": im.name, "prise": p, "fichier": os.path.basename(chemin), "taille": list(im.size),
                                 "espace": im.colorspace_settings.name})
    res["materiaux"].append(dm)
json.dump(res, open(os.path.join(DOS, "cartes.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("CARTES", json.dumps(res, ensure_ascii=False))
