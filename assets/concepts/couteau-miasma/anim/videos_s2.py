# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape S2 (#694) : coup lourd, trois voies (L1, L2, L3), rendu Studio recadré (crop_studio.py), 30 i/s.

- Une vidéo par voie, à côté de la référence 08 (caméra fixe, à gauche) calée sur l'impact : l'instant où la lame de la
  référence passe sur le centre de l'écran (47,40 s) tombe sur l'image des dégâts de la voie ; ×1 deux fois, puis ×0,25.
- Une comparaison synchronisée sur le clic : grille 2×2 (L1, L2, L3, et la référence calée sur l'impact de L1) ; ×1
  trois fois, puis ×0,25.
« DÉGÂTS » s'affiche à l'image des dégâts de chaque voie (contrôle_s2).

Usage : uv run videos_s2.py <images_recadrees> <controle.json> <reference.mp4> <dossier_sortie> [s2b]
(S2 bis : L1 et L2 corrigées seulement, grille à trois cases.)
"""

import json
import os
import sys

from PIL import Image, ImageDraw

from videos_a3 import FONT, FPS, W, H, encode, frames_of, ref_frame
from videos_a6 import label

T_IMPACT_REF = 47.40  # la lame de la référence 08 passe sur le centre de l'écran
TITRES = {"L1": "L1 : épaule droite, diagonale", "L2": "L2 : au-dessus de la tête, verticale",
          "L3": "L3 : épaule droite, armé haut, suspension longue"}
TITRES_S2B = {"L1": "L1 corrigée : diagonale", "L2": "L2 corrigée : verticale"}  # S2 bis (5e argument « s2b »)


# Cette méthode permet de lire les images de la référence calées sur l'impact d'une voie (une par image de la voie).
def reference(video, n, degats):
    out = []
    for i in range(n):
        im = ref_frame(video, T_IMPACT_REF + (i - degats) / FPS)
        d = ImageDraw.Draw(im)
        d.rectangle((0, 0, W, 34), fill=(120, 20, 20))
        d.text((8, 5), f"Référence 08 (caméra fixe), calée sur l'impact  {T_IMPACT_REF + (i - degats) / FPS:.2f} s",
               fill="white", font=FONT)
        out.append(im)
    return out


# Cette méthode permet de faire la vidéo d'une voie à côté de la référence : ×1 deux fois (avec une pause), puis ×0,25.
def video_voie(frames, ref, titre, degats, out):
    # Cette méthode permet de composer la paire référence | voie d'une image.
    def paire(i, speed):
        im = Image.new("RGB", (2 * W, H))
        im.paste(ref[i], (0, 0))
        im.paste(label(frames[i], titre, speed, i, degats), (W, 0))
        return im

    seq = []
    for _ in range(2):
        seq += [paire(i, "x1") for i in range(len(frames))]
        seq += [paire(len(frames) - 1, "x1")] * (FPS // 2)
    for i in range(len(frames)):
        seq += [paire(i, "x0.25")] * 4
    encode(seq, out)


# Cette méthode permet de faire la comparaison synchronisée sur le clic (grille 2×2, la référence en bas à droite) ;
# une piste plus courte reste sur sa dernière image.
def video_comparaison(pistes, ref, out):
    n = max(len(fr) for fr, _, _ in pistes)

    # Cette méthode permet de composer la grille d'un instant.
    def grille(k, speed):
        im = Image.new("RGB", (2 * W, 2 * H))
        for j, (fr, titre, deg) in enumerate(pistes):
            kk = min(k, len(fr) - 1)
            im.paste(label(fr[kk], titre, speed, kk, deg), ((j % 2) * W, (j // 2) * H))
        j = len(pistes)  # la référence prend la case qui suit les voies
        im.paste(ref[min(k, len(ref) - 1)], ((j % 2) * W, (j // 2) * H))
        return im

    seq = []
    for _ in range(3):
        seq += [grille(k, "x1") for k in range(n)]
        seq += [grille(n - 1, "x1")] * (FPS // 2)
    for k in range(n):
        seq += [grille(k, "x0.25")] * 4
    encode(seq, out)


if __name__ == "__main__":
    folder, ctl, video, out_dir = sys.argv[1], json.load(open(sys.argv[2], encoding="utf-8")), sys.argv[3], sys.argv[4]
    os.makedirs(out_dir, exist_ok=True)
    titres = TITRES_S2B if len(sys.argv) > 5 and sys.argv[5] == "s2b" else TITRES
    pistes = []
    for v in titres:
        if v not in ctl:
            continue
        fr, deg = frames_of(folder, "Lourd" + v), ctl[v]["image_degats"]
        titre = f"{titres[v]} (dégâts {deg / FPS:.2f} s)"
        pistes.append((fr, titre, deg))
        video_voie(fr, reference(video, len(fr), deg), titre, deg, os.path.join(out_dir, f"CoupLourd_{v}_ref08.mp4"))
    n = max(len(fr) for fr, _, _ in pistes)
    nom = "CoupLourd_" + "_".join(v for v in titres if v in ctl) + ".mp4"
    video_comparaison(pistes, reference(video, n, pistes[0][2]), os.path.join(out_dir, nom))
