# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape A10 (#694) : attaque 1 finale (tenue R2, vitesse V1, bras corrigé) en vue dynamique et en vue
fixe, chacune seule (×1 deux fois puis ×0,25), puis les deux côte à côte synchronisées sur le clic (×1 trois fois puis
×0,25). « DÉGÂTS » s'affiche à l'image du coup (0,63 s, image 19, la même pour les deux vues : c'est un instant de jeu).

Usage : uv run videos_a10.py <images_recadrees> <dossier_sortie> <image_degats>
"""

import os
import sys

from PIL import Image

from videos_a3 import FPS, W, H, encode, frames_of
from videos_a6 import label

PISTES = [("FinaleDyn", "Attaque 1 finale : vue dynamique"), ("FinaleFixe", "Attaque 1 finale : vue fixe")]


# Cette méthode permet de faire la vidéo d'une piste seule : ×1 deux fois (avec une pause), puis ×0,25.
def video_seule(frames, title, degats, out):
    seq = []
    for _ in range(2):
        seq += [label(f, title, "x1", i, degats) for i, f in enumerate(frames)]
        seq += [label(frames[-1], title, "x1", len(frames) - 1, degats)] * (FPS // 2)
    for i, f in enumerate(frames):
        seq += [label(f, title, "x0.25", i, degats)] * 4
    encode(seq, out)


# Cette méthode permet de mettre les deux vues côte à côte, synchronisées sur le clic (×1 trois fois, puis ×0,25) ;
# une piste plus courte reste sur sa dernière image.
def video_comparaison(pistes, degats, out):
    n = max(len(fr) for fr, _ in pistes)

    # Cette méthode permet de composer les deux vues d'un instant.
    def paire(k, speed):
        im = Image.new("RGB", (2 * W, H))
        for j, (fr, title) in enumerate(pistes):
            kk = min(k, len(fr) - 1)
            im.paste(label(fr[kk], title, speed, kk, degats), (j * W, 0))
        return im

    seq = []
    for _ in range(3):
        seq += [paire(k, "x1") for k in range(n)]
        seq += [paire(n - 1, "x1")] * (FPS // 2)
    for k in range(n):
        seq += [paire(k, "x0.25")] * 4
    encode(seq, out)


if __name__ == "__main__":
    folder, out_dir, degats = sys.argv[1], sys.argv[2], int(sys.argv[3])
    os.makedirs(out_dir, exist_ok=True)
    pistes = [(frames_of(folder, t), title) for t, title in PISTES]
    video_seule(*pistes[0], degats, os.path.join(out_dir, "Attaque1_finale_dynamique.mp4"))
    video_seule(*pistes[1], degats, os.path.join(out_dir, "Attaque1_finale_fixe.mp4"))
    video_comparaison(pistes, degats, os.path.join(out_dir, "Attaque1_finale_comparaison.mp4"))
