# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo en jeu d'un seul tenant de MIASMA (#694, Idle et Equip E2) : images de `tools/anim/record_window.py` (30 i/s),
viewport recadré en 16:9, titre et chronomètre incrustés avec Pillow (`drawtext` de ffmpeg plante sur ce poste), et
légendes datées (début, fin, texte) lues dans un fichier JSON.

Usage : uv run video_enjeu.py <images> <Nom> <viewport x0,y0,x1,y1> <legendes.json> <sortie.mp4> <titre> [fin_image]
<legendes.json> : [[début_s, fin_s, "texte"], …], instants comptés depuis la première image enregistrée. La première
image (avant le départ détecté) est tenue TENUE_DEBUT s, pour voir l'état de départ ; le chronomètre suit
l'enregistrement.
"""

import glob
import json
import os
import subprocess
import sys

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

FPS = 30
W, H = 1280, 720
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 26)
PETIT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
TENUE_DEBUT = 0.5


# Cette méthode permet d'écrire un texte lisible sur n'importe quel fond (contour noir) lorsqu'on incruste une légende.
def texte(d, xy, s, font, anchor="la"):
    d.text(xy, s, font=font, fill=(255, 255, 255), stroke_width=3, stroke_fill=(0, 0, 0), anchor=anchor)


if __name__ == "__main__":
    src, nom, box, legendes, sortie, titre = sys.argv[1:7]
    x0, y0, x1, y1 = [int(v) for v in box.split(",")]
    h = y1 - y0
    w = round(h * 16 / 9)
    cx = (x0 + x1) / 2
    crop = (round(cx - w / 2), y0, round(cx - w / 2) + w, y1)
    leg = json.load(open(legendes, encoding="utf-8"))
    images = sorted(glob.glob(os.path.join(src, f"{nom}_*.png")))
    if len(sys.argv) > 7:
        images = images[: int(sys.argv[7]) + 1]
    images = [images[0]] * round(TENUE_DEBUT * FPS) + images
    ff =subprocess.Popen([imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-nostdin", "-loglevel", "error", "-f", "rawvideo",
                           "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-c:v", "libx264",
                           "-pix_fmt", "yuv420p", "-crf", "18", sortie], stdin=subprocess.PIPE)
    for i, p in enumerate(images):
        t = max(i / FPS - TENUE_DEBUT, 0.0)
        im = Image.open(p).convert("RGB").crop(crop).resize((W, H), Image.LANCZOS)
        d = ImageDraw.Draw(im)
        texte(d, (16, 12), titre, FONT)
        texte(d, (W - 16, 12), f"{t:5.1f} s", FONT, anchor="ra")
        for a, b, s in leg:
            if a <= t < b:
                texte(d, (W // 2, H - 40), s, PETIT, anchor="ma")
        ff.stdin.write(im.tobytes())
    ff.stdin.close()
    ff.wait()
    print(f"{len(images)} images, {len(images) / FPS:.1f} s -> {sortie}")
