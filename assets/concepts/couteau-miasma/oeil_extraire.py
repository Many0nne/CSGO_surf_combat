# Cette méthode permet d'écrire les images empaquetées d'un .blend candidat et les entrées des groupes de nœuds
# (réglages d'un iris procédural) lorsqu'on évalue la facilité de retouche ; ne lance aucun script du fichier.
# blender -b --factory-startup --disable-autoexec <fichier.blend> --python oeil_extraire.py -- <dossier_sortie>
import os
import sys

import bpy

out = sys.argv[sys.argv.index("--") + 1]
os.makedirs(out, exist_ok=True)
for im in list(bpy.data.images):  # liste figée : la copie ajoute des images
    if im.packed_file and im.size[0] > 0:
        nom = "".join(c if c.isalnum() or c in "-" else "_" for c in im.name)
        chemin = os.path.join(out, nom + ".png")
        copie = im.copy()
        copie.filepath_raw = chemin
        copie.file_format = "PNG"
        copie.save()
        print("IMG", chemin, tuple(im.size))
for m in bpy.data.materials:
    if not m.node_tree:
        continue
    for n in m.node_tree.nodes:
        if n.type == "GROUP" and n.node_tree:
            print("GROUPE", m.name, n.node_tree.name)
            for s in n.inputs:
                v = getattr(s, "default_value", None)
                try:
                    v = tuple(round(x, 3) for x in v)
                except TypeError:
                    v = round(v, 3) if isinstance(v, float) else v
                print("   ", s.name, "=", v, "(lié)" if s.is_linked else "")
