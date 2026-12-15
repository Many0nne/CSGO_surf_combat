# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy", "imageio-ffmpeg"]
# ///
"""Vidéo en jeu d'une action de MIASMA (#694, E2) à côté du rendu validé : à gauche l'enregistrement du playtest
(tools/anim/record_window.py, 30 i/s, viewport recadré en 16:9), à droite le rendu validé de la même piste (captures A
de preuve.luau), calés sur le début du geste ; son du jeu (preuve/son.py) recalé par `décalage` (s, son = image +
décalage). ×1, puis ×0,5 sans son.

Usage : uv run assets/miasma_viewmodel/preuve/video_jeu.py <images_jeu> <viewport x0,y0,x1,y1> <son.wav> <décalage>
        <captures_preuve> <Piste> <image_debut> <sortie.mp4> [titre]
<image_debut> : première image en jeu du geste (index dans <images_jeu>/Jeu_####.png).
"""

import glob
import os
import subprocess
import sys
import tempfile
import wave

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont

FPS = 30
W, H = 960, 540
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
PREVIEW_BOX = (13, 255, 1624, 940)  # viewport des captures de preuve.luau (fenêtre Studio entière)
AVANT, APRES = 0.5, 0.8  # s montrées avant le geste et après la fin de la piste


# Cette méthode permet de recadrer une image sur le viewport en 16:9 centré, éventuellement retournée de 180°.
def recadrer(chemin, box, retourner=False):
    x0, y0, x1, y1 = box
    h = y1 - y0
    w = round(h * 16 / 9)
    cx = (x0 + x1) / 2
    im = Image.open(chemin).convert("RGB").crop((round(cx - w / 2), y0, round(cx - w / 2) + w, y1))
    if retourner:
        im = im.rotate(180)
    return im.resize((W, H), Image.LANCZOS)


# Cette méthode permet d'écrire un extrait du son (début, durée en s) en WAV lorsqu'on monte la piste audio.
def extrait(son, debut, duree, sortie):
    w = wave.open(son)
    r, c = w.getframerate(), w.getnchannels()
    data = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, c)
    a = max(0, int(debut * r))
    seg = data[a:a + int(duree * r)]
    if len(seg) < int(duree * r):
        seg = np.vstack([seg, np.zeros((int(duree * r) - len(seg), c), "<i2")])
    with wave.open(sortie, "wb") as o:
        o.setnchannels(c)
        o.setsampwidth(2)
        o.setframerate(r)
        o.writeframes(seg.tobytes())


if __name__ == "__main__":
    jeu, box, son, decalage, preuve, piste, debut, sortie = sys.argv[1:9]
    titre = sys.argv[9] if len(sys.argv) > 9 else piste
    box, decalage, debut = tuple(map(int, box.split(","))), float(decalage), int(debut)
    valides = sorted(glob.glob(os.path.join(preuve, f"{piste}_A_*.png")))
    n_piste = len(valides)
    avant, apres = round(AVANT * FPS), round(APRES * FPS)
    n = avant + n_piste + apres
    jeu_imgs = sorted(glob.glob(os.path.join(jeu, "Jeu_*.png")))
    images = []
    for k in range(n):
        i_jeu = min(debut - avant + k, len(jeu_imgs) - 1)
        i_val = min(max(k - avant, 0), n_piste - 1)
        a = recadrer(jeu_imgs[i_jeu], box)
        b = recadrer(valides[i_val], PREVIEW_BOX, retourner=True)
        im = Image.new("RGB", (2 * W, H + 40), (20, 20, 20))
        im.paste(a, (0, 0))
        im.paste(b, (W, 0))
        d = ImageDraw.Draw(im)
        d.text((10, 8), "EN JEU (playtest)", fill="white", font=FONT, stroke_width=2, stroke_fill="black")
        d.text((W + 10, 8), "RENDU VALIDÉ", fill="white", font=FONT, stroke_width=2, stroke_fill="black")
        d.text((10, H + 8), f"{titre}   t = {(k - avant) / FPS:+.2f} s", fill="white", font=FONT)
        images.append(im)
    tmp = tempfile.mkdtemp()
    for k, im in enumerate(images):
        im.save(os.path.join(tmp, f"f{k:04d}.png"))
    for k, im in enumerate(images):  # ralenti ×0,5 : chaque image deux fois
        im.save(os.path.join(tmp, f"g{2 * k:04d}.png"))
        im.save(os.path.join(tmp, f"g{2 * k + 1:04d}.png"))
    duree = n / FPS
    extrait(son, (debut - avant) / FPS + decalage, duree, os.path.join(tmp, "son.wav"))
    ff = imageio_ffmpeg.get_ffmpeg_exe()
    p1, p2 = os.path.join(tmp, "x1.mp4"), os.path.join(tmp, "x05.mp4")
    subprocess.run([ff, "-nostdin", "-loglevel", "error", "-y", "-framerate", str(FPS), "-i", os.path.join(tmp, "f%04d.png"),
                    "-i", os.path.join(tmp, "son.wav"), "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", "-c:a", "aac",
                    "-shortest", p1], check=True)
    subprocess.run([ff, "-nostdin", "-loglevel", "error", "-y", "-framerate", str(FPS), "-i", os.path.join(tmp, "g%04d.png"),
                    "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20",
                    "-c:a", "aac", "-shortest", p2], check=True)
    liste = os.path.join(tmp, "liste.txt")
    open(liste, "w").write(f"file '{p1}'\nfile '{p2}'\n")
    subprocess.run([ff, "-nostdin", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", liste, "-c", "copy",
                    sortie], check=True)
    print(sortie, n, "images")
