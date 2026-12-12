# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape A8 (#694) : l'attaque 1 corrigée en vue dynamique et en vue fixe (×1 deux fois puis ×0,25, titre,
« DÉGÂTS »), puis la comparaison côte à côte synchronisée (×1 trois fois puis ×0,25).

Usage : uv run videos_a8.py <images> <dossier_sortie> <mesures.json>
"""

import json
import os
import sys

from PIL import Image

from videos_a3 import FPS, W, H, encode, frames_of
from videos_a6 import label

VERSIONS = [("Attaque1Dyn", "Attaque 1 : vue dynamique", "Attaque1_vue_dynamique.mp4"),
            ("Attaque1Fixe", "Attaque 1 : vue fixe", "Attaque1_vue_fixe.mp4")]


# Cette méthode permet de composer une version : deux passages ×1 avec pause, puis ×0,25.
def sequence(frames, title, degats):
    seq = []
    for _ in range(2):
        seq += [label(f, title, "x1", i, degats) for i, f in enumerate(frames)]
        seq += [label(frames[-1], title, "x1", len(frames) - 1, degats)] * (FPS // 2)
    for i, f in enumerate(frames):
        seq += [label(f, title, "x0.25", i, degats)] * 4
    return seq


# Cette méthode permet de mettre les deux versions côte à côte, image par image (×1 trois fois, puis ×0,25).
def comparaison(all_frames, mes, out):
    n = min(len(f) for f in all_frames.values())

    # Cette méthode permet de composer la paire d'images d'un instant.
    def paire(k, speed):
        im = Image.new("RGB", (2 * W, H))
        for j, (track, title, _) in enumerate(VERSIONS):
            im.paste(label(all_frames[track][k], title, speed, k, mes[track]["image_degats"]), (j * W, 0))
        return im

    seq = []
    for rep in range(3):
        seq += [paire(k, "x1") for k in range(n)]
        seq += [paire(n - 1, "x1")] * (FPS // 2)
    for k in range(n):
        seq += [paire(k, "x0.25")] * 4
    encode(seq, out)


if __name__ == "__main__":
    folder, out_dir, mes = sys.argv[1], sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8"))
    all_frames = {track: frames_of(folder, track) for track, _, _ in VERSIONS}
    for track, title, fname in VERSIONS:
        encode(sequence(all_frames[track], title, mes[track]["image_degats"]), os.path.join(out_dir, fname))
    comparaison(all_frames, mes, os.path.join(out_dir, "Attaque1_comparaison.mp4"))
