# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéos de l'étape A3 (#694) à partir des images Studio recadrées en 16:9 (crop_studio.py), 30 i/s.

Chaque vidéo d'une piste : passage à vitesse réelle (×1, répété), puis ralenti ×0,25, titre et numéro d'image incrustés
(Pillow : drawtext de ffmpeg plante sur ce poste faute de fontconfig). Avec une référence, Chivalry à gauche (« esprit,
pas modèle »), rendu à droite, alignés au départ du geste.

Usage :
  uv run videos_a3.py piste <images> <Piste> <sortie.mp4> <titre> [ref.mp4 debut_ref duree_ref]
  uv run videos_a3.py suite <images> <sortie.mp4> <titre> <Piste:de:a> ...   (images de..a incluses, bout à bout ; Piste:de:a:4 = ralenti x0,25)
"""

import glob
import io
import os
import subprocess
import sys

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
SMALL = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 18)
FPS = 30
W, H = 960, 540


# Cette méthode permet de charger les images d'une piste (Piste_0000.png…) à la taille de la vidéo.
def frames_of(folder, track):
    files = sorted(glob.glob(os.path.join(folder, track + "_[0-9][0-9][0-9][0-9].png")))
    assert files, "aucune image pour " + track
    return [Image.open(f).convert("RGB").resize((W, H), Image.LANCZOS) for f in files]


# Cette méthode permet d'extraire l'image de la référence à l'instant t, à la taille de la vidéo.
def ref_frame(video, t):
    cmd = [FFMPEG, "-v", "error", "-ss", f"{t:.4f}", "-i", video, "-frames:v", "1", "-vf", f"scale={W}:{H}"]
    cmd += ["-f", "image2pipe", "-c:v", "png", "-"]
    return Image.open(io.BytesIO(subprocess.run(cmd, capture_output=True, check=True).stdout)).convert("RGB")


# Cette méthode permet d'incruster le titre, la vitesse et le numéro d'image sur une image (ou une paire côte à côte).
def label(im, title, speed, index, ref_title=None):
    im = im.copy()
    d = ImageDraw.Draw(im)
    x0 = im.width - W
    d.rectangle((x0, 0, x0 + 560, 30), fill=(20, 90, 180))
    d.text((x0 + 6, 3), f"{title}  {speed}  image {index:03d}", fill="white", font=FONT)
    d.line((x0 + W / 2 - 9, H / 2, x0 + W / 2 + 9, H / 2), fill=(255, 40, 40), width=2)
    d.line((x0 + W / 2, H / 2 - 9, x0 + W / 2, H / 2 + 9), fill=(255, 40, 40), width=2)
    if ref_title:
        d.rectangle((0, 0, 560, 30), fill=(150, 20, 20))
        d.text((6, 3), ref_title, fill="white", font=FONT)
    return im


# Cette méthode permet d'encoder une suite d'images PIL en mp4 (H.264, 30 i/s) lorsqu'une vidéo est composée.
def encode(images, out):
    first = images[0]
    cmd = [FFMPEG, "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{first.width}x{first.height}",
           "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", "-movflags", "+faststart", out]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for im in images:
        p.stdin.write(im.tobytes())
    p.stdin.close()
    p.wait()
    print("OK", len(images), "images ->", out)


# Cette méthode permet de faire la vidéo d'une piste : 2 passages ×1 (avec un temps de pause), puis ×0,25.
def track_video(folder, track, out, title, ref=None):
    frames = frames_of(folder, track)
    seq = []
    if ref:
        video, start, dur = ref[0], float(ref[1]), float(ref[2])
        refs = [ref_frame(video, start + min(i / FPS, dur)) for i in range(len(frames))]
        rt = "Chivalry : esprit du geste, pas modèle"

        # Cette méthode permet de mettre la référence à gauche du rendu.
        def pair(i):
            im = Image.new("RGB", (2 * W, H))
            im.paste(refs[i], (0, 0))
            im.paste(frames[i], (W, 0))
            return im
    else:
        rt = None

        # Cette méthode permet de garder l'image seule quand il n'y a pas de référence.
        def pair(i):
            return frames[i]
    for _ in range(2):
        seq += [label(pair(i), title, "x1", i, rt) for i in range(len(frames))]
        seq += [label(pair(len(frames) - 1), title, "x1", len(frames) - 1, rt)] * (FPS // 2)
    for i in range(len(frames)):
        seq += [label(pair(i), title, "x0.25", i, rt)] * 4
    encode(seq, out)


# Cette méthode permet de mettre bout à bout des morceaux de pistes (enchaînement tel que le joueur le verra), à ×1.
def suite_video(folder, out, title, parts):
    seq = []
    for part in parts:
        fields = part.split(":")
        track, a, b = fields[:3]
        repeat = int(fields[3]) if len(fields) > 3 else 1  # 4 = ralenti x0,25
        frames = frames_of(folder, track)
        for i in range(int(a), int(b) + 1):
            im = label(frames[min(i, len(frames) - 1)], f"{title} : {track}", "x1" if repeat == 1 else "x0.25", i)
            seq += [im] * repeat
    encode(seq, out)


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "piste":
        folder, track, out, title = sys.argv[2:6]
        ref = sys.argv[6:9] if len(sys.argv) > 8 else None
        track_video(folder, track, out, title, ref)
    else:
        folder, out, title = sys.argv[2:5]
        suite_video(folder, out, title, sys.argv[5:])
