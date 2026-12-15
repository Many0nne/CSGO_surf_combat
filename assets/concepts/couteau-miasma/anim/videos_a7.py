# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo de l'attaque 1 (#694, A7) : la référence 05 à gauche, synchronisée sur le début de la levée, le rendu Studio à
droite ; deux passages ×1 (avec une pause), puis ×0,25 ; « DÉGÂTS » à l'image du coup.

Usage : uv run videos_a7.py <images> <sortie.mp4> <reference.mp4> <t_ref_levee> <image_levee> <image_degats>
"""

import sys

from PIL import Image, ImageDraw

from videos_a3 import FONT, FPS, SMALL, W, H, encode, frames_of, ref_frame

TITRE = "MIASMA : attaque 1 (vue dynamique)"
TITRE_REF = "référence : trajectoire et tenue ; le poids est le nôtre"


# Cette méthode permet d'incruster les titres, la vitesse, l'image et l'instant des dégâts sur une paire d'images.
def label(ref, ours, speed, index, degats):
    im = Image.new("RGB", (2 * W, H))
    im.paste(ref, (0, 0))
    im.paste(ours, (W, 0))
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, W, 34), fill=(120, 20, 20))
    d.text((8, 5), TITRE_REF, fill="white", font=FONT)
    d.rectangle((W, 0, 2 * W, 34), fill=(20, 20, 20))
    d.text((W + 8, 5), TITRE, fill="white", font=FONT)
    d.text((2 * W - 190, 8), f"{speed}  image {index:02d}", fill=(200, 200, 200), font=SMALL)
    d.line((W + W / 2 - 9, H / 2, W + W / 2 + 9, H / 2), fill=(255, 40, 40), width=2)
    d.line((W + W / 2, H / 2 - 9, W + W / 2, H / 2 + 9), fill=(255, 40, 40), width=2)
    if abs(index - degats) <= 1:
        d.rectangle((W + W / 2 - 70, H - 44, W + W / 2 + 70, H - 12), fill=(170, 20, 20))
        d.text((W + W / 2 - 50, H - 41), "DÉGÂTS", fill="white", font=FONT)
    return im


if __name__ == "__main__":
    folder, out, ref = sys.argv[1], sys.argv[2], sys.argv[3]
    t_ref, i_levee, degats = float(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
    frames = frames_of(folder, "Attaque1")
    refs = [ref_frame(ref, t_ref + (i - i_levee) / FPS) for i in range(len(frames))]
    seq = []
    for _ in range(2):
        seq += [label(refs[i], f, "x1", i, degats) for i, f in enumerate(frames)]
        seq += [label(refs[-1], frames[-1], "x1", len(frames) - 1, degats)] * (FPS // 2)
    for i, f in enumerate(frames):
        seq += [label(refs[i], f, "x0.25", i, degats)] * 4
    encode(seq, out)
