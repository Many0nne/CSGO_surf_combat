# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Planche de contrôle A10 (#694) : images d'une plage de la piste, avant (ligne du haut) et après (ligne du bas), sur
fond gris, numérotées. Usage : uv run planche_a10.py <dossier_avant> <dossier_apres> <Piste> <i0> <i1> <sortie.png>"""
import os
import sys

from PIL import Image, ImageDraw


# Cette méthode permet de charger une image de rendu sur fond gris, réduite, numérotée, lorsqu'on compose la planche.
def vignette(path, i, s=0.3):
    im = Image.open(path).convert("RGBA")
    bg = Image.new("RGBA", im.size, (90, 90, 90, 255))
    bg.alpha_composite(im)
    out = bg.convert("RGB").resize((int(im.width * s), int(im.height * s)))
    ImageDraw.Draw(out).text((6, 4), str(i), fill=(255, 255, 0))
    return out


if __name__ == "__main__":
    avant, apres, piste, i0, i1, sortie = sys.argv[1:7]
    idx = range(int(i0), int(i1) + 1)
    lignes = [[vignette(os.path.join(d, f"{piste}_{i:04d}.png"), i) for i in idx] for d in (avant, apres)]
    w, h = lignes[0][0].size
    planche = Image.new("RGB", (w * len(idx), h * 2), (0, 0, 0))
    for r, ligne in enumerate(lignes):
        for c, im in enumerate(ligne):
            planche.paste(im, (c * w, r * h))
    planche.save(sortie)
