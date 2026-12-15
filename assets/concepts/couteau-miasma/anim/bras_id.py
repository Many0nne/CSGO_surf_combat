# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow"]
# ///
"""Largeur réelle des bras à l'écran, image par image (#694, A10), depuis les images d'identification de
blender_poses.py (bras droit en vert, bras gauche en bleu, arme en jaune, œil en rouge) : part d'écran de chaque bras,
largeur apparente (épaisseur perpendiculaire à l'axe principal des pixels du bras, en fraction de la largeur d'écran),
part d'écran de l'arme et part de l'arme masquée n'est pas mesurable ici (les bras sont devant).

Usage : uv run bras_id.py <dossier_images> <Piste> [sortie.json]
"""

import glob
import json
import os
import sys

import numpy as np
from PIL import Image


# Cette méthode permet de mesurer l'épaisseur d'un nuage de pixels perpendiculairement à son axe principal (≈ largeur
# d'une bande : √12 × écart type selon l'axe mineur), en fraction de la largeur de l'image.
def epaisseur(mask):
    ys, xs = np.nonzero(mask)
    if len(xs) < 30:
        return 0.0
    pts = np.column_stack([xs, ys]).astype(float)
    pts -= pts.mean(axis=0)
    ev = np.linalg.eigvalsh(np.cov(pts.T))
    return float(np.sqrt(12 * max(ev[0], 0.0)) / mask.shape[1])


# Cette méthode permet de mesurer une image d'identification : parts d'écran et épaisseur de chaque bras.
def mesurer(path):
    a = np.asarray(Image.open(path).convert("RGBA")).astype(int)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    vis = al > 128
    droit = vis & (g > 150) & (r < 100) & (b < 100)
    gauche = vis & (b > 150) & (r < 100) & (g < 100)
    arme = vis & (r > 150) & ((g > 150) & (b < 100) | (g < 100) & (b < 100))
    n = mask_n = vis.size
    return {"bras_droit": round(droit.sum() / n, 3), "bras_gauche": round(gauche.sum() / n, 3),
            "epaisseur_droit": round(epaisseur(droit), 3), "epaisseur_gauche": round(epaisseur(gauche), 3),
            "arme": round(arme.sum() / mask_n, 3)}


if __name__ == "__main__":
    folder, track = sys.argv[1], sys.argv[2]
    files = sorted(glob.glob(os.path.join(folder, f"{track}_[0-9][0-9][0-9][0-9]_id.png")))
    res = {os.path.basename(f)[len(track) + 1:len(track) + 5]: mesurer(f) for f in files}
    if len(sys.argv) > 3:
        json.dump(res, open(sys.argv[3], "w"), indent=1)
    for k, v in res.items():
        print(k, v)
