# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape A9 (#694) : les tenues R0 à R3 (respiration, puis les quatre côte à côte), les vitesses V0 à V2
côte à côte synchronisées sur le clic, et la combinaison recommandée seule.

Usage : uv run videos_a9.py <images> <dossier_sortie> <mesures.json> <vitesse_recommandee>
"""

import json
import os
import sys

from PIL import Image

from videos_a3 import FPS, W, H, encode, frames_of
from videos_a6 import label

TENUES = [("TenueR0", "R0 : tenue actuelle"), ("TenueR1", "R1 : roulis 20°"), ("TenueR2", "R2 : roulis 35°"),
          ("TenueR3", "R3 : roulis 50°")]


# Cette méthode permet de faire la vidéo des tenues : chacune deux cycles de respiration, puis la grille 2×2 fixe.
def video_tenues(folder, out):
    seq, firsts = [], []
    for track, title in TENUES:
        fr = frames_of(folder, track)
        firsts.append(label(fr[0], title, "", 0, -9))
        for _ in range(2):
            seq += [label(f, title, "", i, -9) for i, f in enumerate(fr)]
    grid = Image.new("RGB", (2 * W, 2 * H))
    for j, im in enumerate(firsts):
        grid.paste(im, ((j % 2) * W, (j // 2) * H))
    grid = grid.resize((W, H))
    seq += [grid] * (3 * FPS)
    encode(seq, out)


# Cette méthode permet de mettre les vitesses côte à côte, synchronisées sur le clic (×1 trois fois, puis ×0,25).
def video_vitesses(folder, out, mes, tenue):
    noms = ["V0", "V1", "V2"]
    frames = {v: frames_of(folder, "Attaque" + v) for v in noms}
    n = max(len(f) for f in frames.values())
    w, h = W * 2 // 3, H * 2 // 3

    # Cette méthode permet de composer les trois vues d'un instant (une piste finie reste sur sa dernière image).
    def triple(k, speed):
        im = Image.new("RGB", (3 * w, h))
        for j, v in enumerate(noms):
            fr = frames[v]
            kk = min(k, len(fr) - 1)
            m = mes["vitesses"][v]
            title = f"{v} {tenue} : dégâts {m['t_degats']:.2f} s"
            im.paste(label(fr[kk], title, speed, kk, m["image_degats"]).resize((w, h)), (j * w, 0))
        return im

    seq = []
    for _ in range(3):
        seq += [triple(k, "x1") for k in range(n)]
        seq += [triple(n - 1, "x1")] * (FPS // 2)
    for k in range(n):
        seq += [triple(k, "x0.25")] * 4
    encode(seq, out)


# Cette méthode permet de faire la vidéo de la combinaison recommandée : ×1 deux fois, puis ×0,25.
def video_reco(folder, out, mes, v, tenue):
    fr = frames_of(folder, "Attaque" + v)
    d = mes["vitesses"][v]["image_degats"]
    title = f"Attaque 1 recommandée : tenue {tenue}, vitesse {v}"
    seq = []
    for _ in range(2):
        seq += [label(f, title, "x1", i, d) for i, f in enumerate(fr)]
        seq += [label(fr[-1], title, "x1", len(fr) - 1, d)] * (FPS // 2)
    for i, f in enumerate(fr):
        seq += [label(f, title, "x0.25", i, d)] * 4
    encode(seq, out)


if __name__ == "__main__":
    folder, out_dir = sys.argv[1], sys.argv[2]
    mes, v_reco = json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4]
    tenue = mes["tenue_recommandee"]
    video_tenues(folder, os.path.join(out_dir, "Tenue_R1_R2_R3.mp4"))
    video_vitesses(folder, os.path.join(out_dir, "Attaque1_vitesses.mp4"), mes, tenue)
    video_reco(folder, os.path.join(out_dir, "Attaque1_recommandee.mp4"), mes, v_reco, tenue)
