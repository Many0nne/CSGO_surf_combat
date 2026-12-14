# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy", "imageio-ffmpeg"]
# ///
"""Vidéo côte à côte de la preuve d'identité (#694, branchement E1) : à gauche le rendu validé (A), à droite le rig qui
joue la KeyframeSequence exportée (B), même image, même caméra ; ×1 deux fois, puis ×0,25. Sous l'image : instant,
écarts mesurés dans Studio (mesures.jsonl) et différence de pixels entre A et B.

Les captures (fenêtre Studio entière) sont recadrées sur le viewport en 16:9 centré et retournées de 180° (caméra de
rendu retournée, comme crop_studio.py).

Usage : uv run assets/miasma_viewmodel/preuve/video.py <captures> <x0,y0,x1,y1 du viewport> <sortie> <Piste> [...]
Écrit <sortie>/Preuve_<Piste>.mp4 et <sortie>/preuve.json (écarts max par piste).
"""

import glob
import json
import os
import subprocess
import sys

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont

FPS = 30
W, H = 960, 540
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 20)
SMALL = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 17)
CLES = ("pointe", "arme", "pupille", "soudure", "bras_pos", "bras_ang", "vue")


# Cette méthode permet de recadrer une capture de la fenêtre Studio sur le viewport 16:9 et de la remettre à l'endroit.
def recadrer(chemin, box):
    x0, y0, x1, y1 = box
    h = y1 - y0
    w = round(h * 16 / 9)
    cx = (x0 + x1) / 2
    im = Image.open(chemin).convert("RGB").crop((round(cx - w / 2), y0, round(cx - w / 2) + w, y1))
    return im.rotate(180).resize((W, H), Image.LANCZOS)


# Cette méthode permet de lire les mesures de Studio d'une piste (dernière mesure par image).
def mesures(captures, piste):
    out = {}
    for ligne in open(os.path.join(captures, "mesures.jsonl"), encoding="utf-8"):
        m = json.loads(ligne)
        if m["piste"] == piste:
            out[m["image"]] = m
    return out


# Cette méthode permet de composer une image de la vidéo (A | B, titres, mesures).
def composer(a, b, piste, k, n, vitesse, m, diff):
    im = Image.new("RGB", (2 * W, H + 64), (20, 20, 20))
    im.paste(a, (0, 0))
    im.paste(b, (W, 0))
    d = ImageDraw.Draw(im)
    d.text((10, 8), "A : rendu validé (poses.json)", fill="white", font=FONT, stroke_width=2, stroke_fill="black")
    d.text((W + 10, 8), "B : viewmodel exporté + KeyframeSequence", fill="white", font=FONT, stroke_width=2,
           stroke_fill="black")
    d.text((10, H + 6), f"{piste}  image {k}/{n - 1}  t = {k / FPS:.2f} s  {vitesse}", fill="white", font=FONT)
    if m:
        d.text((10, H + 36), f"écart B-A : pointe {m['pointe']:.4f} stud | arme {m['arme']:.3f}° | pupille "
                             f"{m['pupille']:.3f}° | lame soudée {m['soudure']:.4f} stud | avant-bras {m['bras_pos']:.4f} stud, {m['bras_ang']:.3f}° | "
                             f"vue {m['vue']:.4f}° | pixels différents {100 * diff:.2f} %", fill=(200, 220, 255),
               font=SMALL)
    return im


# Cette méthode permet d'encoder une suite d'images en mp4 (H.264) par ffmpeg.
def encoder(images, out):
    p = subprocess.Popen([imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-nostdin", "-loglevel", "error", "-f", "rawvideo",
                          "-pix_fmt", "rgb24", "-s", f"{2 * W}x{H + 64}", "-r", str(FPS), "-i", "-",
                          "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "20", out], stdin=subprocess.PIPE)
    for im in images:
        p.stdin.write(im.tobytes())
    p.stdin.close()
    p.wait()


if __name__ == "__main__":
    captures, box, out = sys.argv[1], tuple(map(int, sys.argv[2].split(","))), sys.argv[3]
    os.makedirs(out, exist_ok=True)
    bilan_path = os.path.join(out, "preuve.json")
    bilan = json.load(open(bilan_path, encoding="utf-8")) if os.path.exists(bilan_path) else {}
    for piste in sys.argv[4:]:
        ms = mesures(captures, piste)
        n = len(glob.glob(os.path.join(captures, f"{piste}_A_*.png")))
        paires, diffs = [], []
        for k in range(n):
            a = recadrer(os.path.join(captures, f"{piste}_A_{k:04d}.png"), box)
            b = recadrer(os.path.join(captures, f"{piste}_B_{k:04d}.png"), box)
            ecart = np.abs(np.asarray(a, int) - np.asarray(b, int)).sum(axis=2)
            diffs.append(float((ecart > 60).mean()))
            paires.append((a, b))
        images = []
        for _ in range(2):
            images += [composer(a, b, piste, k, n, "x1", ms.get(k), diffs[k]) for k, (a, b) in enumerate(paires)]
            images += [images[-1]] * (FPS // 2)
        for k, (a, b) in enumerate(paires):
            images += [composer(a, b, piste, k, n, "x0.25", ms.get(k), diffs[k])] * 4
        encoder(images, os.path.join(out, f"Preuve_{piste}.mp4"))
        bilan[piste] = {"images": n, **{c: round(max((m[c] for m in ms.values()), default=0), 5) for c in CLES},
                        "pixels_differents_max": round(max(diffs, default=0), 4),
                        "image_pixels_max": int(np.argmax(diffs)) if diffs else None}
        print(piste, bilan[piste])
    json.dump(bilan, open(bilan_path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
