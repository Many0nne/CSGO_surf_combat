# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo de l'étape S1 (#694) : l'attaque 1 finale (vue dynamique) sans secousse (0) et avec les secousses A, B, C, en
grille 2×2 synchronisée (1920×1080, chaque case en 960×540), ×1 trois fois puis ×0,25 autour de l'impact (images 13 à
31, 0,43 à 1,03 s). « DÉGÂTS » s'affiche à l'image du coup (19).

Usage : uv run videos_s1.py <images_recadrees> <sortie.mp4>
"""

import sys

from PIL import Image

from videos_a3 import FPS, W, H, encode, frames_of
from videos_a6 import label

DEGATS = 19
LENT = range(13, 32)
CASES = [("Secousse0", "0 : sans secousse (validée)"), ("SecousseA", "A : légère, 1,0° sur 0,12 s"),
         ("SecousseB", "B : 2,0° sur 0,16 s"), ("SecousseC", "C : forte, 3,5° sur 0,20 s")]


# Cette méthode permet de composer la grille des quatre variantes à l'image k (une piste finie reste sur sa dernière).
def grille(pistes, k, speed):
    im = Image.new("RGB", (2 * W, 2 * H))
    for j, (fr, title) in enumerate(pistes):
        kk = min(k, len(fr) - 1)
        im.paste(label(fr[kk], title, speed, kk, DEGATS), ((j % 2) * W, (j // 2) * H))
    return im


if __name__ == "__main__":
    folder, out = sys.argv[1], sys.argv[2]
    pistes = [(frames_of(folder, t), title) for t, title in CASES]
    n = max(len(fr) for fr, _ in pistes)
    seq = []
    for _ in range(3):
        seq += [grille(pistes, k, "x1") for k in range(n)]
        seq += [grille(pistes, n - 1, "x1")] * (FPS // 2)
    for k in LENT:
        seq += [grille(pistes, k, "x0.25")] * 4
    encode(seq, out)
