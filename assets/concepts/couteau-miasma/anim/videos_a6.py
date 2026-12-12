# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape A6 (#694) : une vidéo par voie du clic gauche simulé, puis la comparaison, à partir des images
Studio recadrées (crop_studio.py), 30 i/s.

Chaque voie : deux passages ×1 (avec une pause), puis ×0,25 ; la lettre et le nom de la voie restent incrustés en haut
tout du long, « DÉGÂTS » s'affiche à l'image où la lame passe devant le joueur. La comparaison met les quatre pistes en
grille 2×2, synchronisées sur le clic, à ×1.

Usage : uv run videos_a6.py <images> <dossier_sortie> <mesures.json>
"""

import json
import os
import sys

from PIL import Image, ImageDraw

from videos_a3 import FONT, FPS, SMALL, W, H, encode, frames_of

VOIES = {
    "A": [("VueTourneA1", "A1 : la vue tourne avec le buste (8°)"), ("VueTourneA2", "A2 : la vue tourne avec le buste (15°)")],
    "B": [("VueFixeMainsBasses", "B : vue fixe, mains basses")],
    "C": [("BrasTendusVueFixe", "C : bras tendus, vue fixe (ce qui bloque)")],
}
FICHIERS = {"A": "A_la_vue_tourne.mp4", "B": "B_vue_fixe_mains_basses.mp4", "C": "C_bras_tendus_vue_fixe.mp4"}


# Cette méthode permet d'incruster la voie, la vitesse, l'image et l'instant des dégâts sur une image.
def label(im, title, speed, index, degats):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, W, 34), fill=(20, 20, 20))
    d.text((8, 5), title, fill="white", font=FONT)
    d.text((W - 190, 8), f"{speed}  image {index:02d}", fill=(200, 200, 200), font=SMALL)
    d.line((W / 2 - 9, H / 2, W / 2 + 9, H / 2), fill=(255, 40, 40), width=2)
    d.line((W / 2, H / 2 - 9, W / 2, H / 2 + 9), fill=(255, 40, 40), width=2)
    if abs(index - degats) <= 1:
        d.rectangle((W / 2 - 70, H - 44, W / 2 + 70, H - 12), fill=(170, 20, 20))
        d.text((W / 2 - 50, H - 41), "DÉGÂTS", fill="white", font=FONT)
    return im


# Cette méthode permet de composer la suite d'images d'une piste : deux passages ×1 avec pause, puis ×0,25.
def sequence(folder, track, title, degats):
    frames = frames_of(folder, track)
    seq = []
    for _ in range(2):
        seq += [label(f, title, "x1", i, degats) for i, f in enumerate(frames)]
        seq += [label(frames[-1], title, "x1", len(frames) - 1, degats)] * (FPS // 2)
    for i, f in enumerate(frames):
        seq += [label(f, title, "x0.25", i, degats)] * 4
    return seq


# Cette méthode permet de faire la grille 2×2 des quatre pistes, synchronisées image par image, à ×1 (trois passages).
def comparaison(folder, out, mesures):
    tracks = [t for v in VOIES.values() for t in v]
    frames = {t: frames_of(folder, t) for t, _ in tracks}
    n = min(len(f) for f in frames.values())
    seq = []
    for rep in range(3):
        for i in range(n + (FPS // 2 if rep < 2 else 0)):
            k = min(i, n - 1)
            grid = Image.new("RGB", (2 * W, 2 * H))
            for j, (t, title) in enumerate(tracks):
                grid.paste(label(frames[t][k], title, "x1", k, mesures[t]["image_degats"]), ((j % 2) * W, (j // 2) * H))
            seq.append(grid)
    encode(seq, out)


if __name__ == "__main__":
    folder, out_dir, mes = sys.argv[1], sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8"))
    os.makedirs(out_dir, exist_ok=True)
    for key, tracks in VOIES.items():
        seq = []
        for track, title in tracks:
            seq += sequence(folder, track, title, mes[track]["image_degats"])
        encode(seq, os.path.join(out_dir, FICHIERS[key]))
    comparaison(folder, os.path.join(out_dir, "comparaison.mp4"), mes)
