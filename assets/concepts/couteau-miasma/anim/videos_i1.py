# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg", "numpy"]
# ///
"""Vidéos de l'étape I1 (#694, Inspect de MIASMA) à partir des rendus Studio recadrés (crop_studio.py) :
- par variante : ×1 deux fois (pause d'une demi-seconde), puis ×0,25 ; lettre incrustée, repères des murmures et du
  sursaut, temps ;
- A | B | C synchronisés, ×1 deux fois ;
- la variante préférée sonorisée : murmures (fichier audio candidat) calés sur les repères, gain croissant ;
- couverture du réticule mesurée sur le rendu à fond uni (disque de 4 % de la hauteur d'écran autour du centre).

Usage :
  uv run videos_i1.py videos <images> <rapport.json> <sortie>
  uv run videos_i1.py son <images> <rapport.json> <variante> <murmure.mp3> <sortie.mp4> [gains_db=-6,-3,0] [avance_s=0]
  uv run videos_i1.py reticule <images_fond_uni> <rapport.json>   (ajoute « couverture_reticule » au rapport)
"""

import glob
import json
import os
import subprocess
import sys

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
SMALL = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 18)
LETTRE = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 64)
FPS = 30
W, H = 960, 540
REPERE_S = 0.6  # durée d'affichage d'un repère « MURMURE n » ou « SURSAUT »


# Cette méthode permet de charger les images d'une piste à la taille voulue.
def images(dossier, piste, w=W, h=H):
    fichiers = sorted(glob.glob(os.path.join(dossier, piste + "_[0-9][0-9][0-9][0-9].png")))
    assert fichiers, "aucune image pour " + piste
    return [Image.open(f).convert("RGB").resize((w, h), Image.LANCZOS) for f in fichiers]


# Cette méthode permet d'incruster sur une image la lettre, le titre, la vitesse, le temps, le réticule et les repères
# (murmures, sursaut) actifs à cet instant.
def etiqueter(im, lettre, titre, vitesse, i, info, petit=False):
    im = im.copy()
    d = ImageDraw.Draw(im)
    w, h = im.size
    t = i / FPS
    d.rectangle((0, 0, w, 30), fill=(20, 20, 20))
    d.text((8, 4), titre if not petit else titre[:38], fill="white", font=SMALL if petit else FONT)
    d.text((w - 190, 6), f"{vitesse}  {t:4.2f} s  im. {i:03d}", fill=(200, 200, 200), font=SMALL)
    d.text((14, h - 80), lettre, fill=(255, 255, 255), font=LETTRE, stroke_width=3, stroke_fill=(0, 0, 0))
    d.line((w / 2 - 9, h / 2, w / 2 + 9, h / 2), fill=(255, 40, 40), width=2)
    d.line((w / 2, h / 2 - 9, w / 2, h / 2 + 9), fill=(255, 40, 40), width=2)
    marque = None
    for k, tm in enumerate(info["murmures_s"]):
        if tm <= t < tm + REPERE_S:
            marque = (f"MURMURE {k + 1}", (90, 40, 140))
    if info["sursaut_s"] <= t < info["sursaut_s"] + REPERE_S:
        marque = ("SURSAUT", (170, 20, 20))
    if marque:
        f = SMALL if petit else FONT
        tw = d.textlength(marque[0], font=f)
        d.rectangle((w / 2 - tw / 2 - 12, h - 44, w / 2 + tw / 2 + 12, h - 12), fill=marque[1])
        d.text((w / 2 - tw / 2, h - 41), marque[0], fill="white", font=f)
    return im


# Cette méthode permet d'encoder une suite d'images en mp4 (H.264, 30 i/s), avec une piste audio optionnelle.
def encoder(seq, sortie, audio=None):
    cmd = [FFMPEG, "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{seq[0].width}x{seq[0].height}",
           "-r", str(FPS), "-i", "-"]
    if audio:
        cmd += ["-i", audio, "-c:a", "aac", "-b:a", "160k", "-shortest"]
    cmd += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", "-movflags", "+faststart", sortie]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for im in seq:
        p.stdin.write(im.tobytes())
    p.stdin.close()
    p.wait()
    print("OK", len(seq), "images ->", sortie)


# Cette méthode permet de composer la séquence d'une variante : ×1 deux fois avec pause, puis ×0,25.
def sequence(fr, lettre, titre, info):
    seq = []
    for _ in range(2):
        seq += [etiqueter(f, lettre, titre, "x1", i, info) for i, f in enumerate(fr)]
        seq += [etiqueter(fr[-1], lettre, titre, "x1", len(fr) - 1, info)] * (FPS // 2)
    for i, f in enumerate(fr):
        seq += [etiqueter(f, lettre, titre, "x0.25", i, info)] * 4
    return seq


# Cette méthode permet de faire les vidéos par variante et la vidéo A | B | C synchronisée.
def videos(dossier, rapport, sortie):
    os.makedirs(sortie, exist_ok=True)
    pistes = {}
    for v, r in rapport.items():
        info = r["resume"]
        fr = images(dossier, "Inspect" + v)
        titre = f"{info['titre']}  ({info['duree_s']:.2f} s)"
        encoder(sequence(fr, v, titre, info), os.path.join(sortie, f"Inspect_{v}.mp4"))
        pistes[v] = (images(dossier, "Inspect" + v, 640, 360), info)
    n = max(len(f) for f, _ in pistes.values())
    seq = []
    for _ in range(2):
        for k in list(range(n)) + [n - 1] * (FPS // 2):
            im = Image.new("RGB", (640 * len(pistes), 360))
            for j, (v, (fr, info)) in enumerate(pistes.items()):
                kk = min(k, len(fr) - 1)
                im.paste(etiqueter(fr[kk], v, info["titre"], "x1", kk, info, petit=True), (640 * j, 0))
            seq.append(im)
    encoder(seq, os.path.join(sortie, "Inspect_A_B_C.mp4"))


# Cette méthode permet de construire la piste audio d'une passe (murmures calés, gains croissants) en wav.
def piste_son(murmure, temps, gains, duree, sortie):
    entrees, filtres = [], []
    for k, (tm, g) in enumerate(zip(temps, gains)):
        entrees += ["-i", murmure]
        ms = int(round(tm * 1000))
        filtres.append(f"[{k}:a]aformat=channel_layouts=stereo,volume={g}dB,adelay={ms}|{ms}[m{k}]")
    mix = "".join(f"[m{k}]" for k in range(len(temps)))
    filtres.append(f"{mix}amix=inputs={len(temps)}:normalize=0,apad,atrim=0:{duree:.3f}[out]")
    subprocess.run([FFMPEG, "-v", "error", "-y", *entrees, "-filter_complex", ";".join(filtres), "-map", "[out]",
                    "-ar", "44100", sortie], check=True)


# Cette méthode permet de faire la vidéo sonorisée d'une variante : ×1 deux fois, murmures calés sur chaque passe.
def son(dossier, rapport, v, murmure, sortie, gains, avance=0.0):
    info = rapport[v]["resume"]
    fr = images(dossier, "Inspect" + v)
    titre = f"{info['titre']}  (son : {os.path.splitext(os.path.basename(murmure))[0]})"
    passe = [etiqueter(f, v, titre, "x1", i, info) for i, f in enumerate(fr)]
    passe += [etiqueter(fr[-1], v, titre, "x1", len(fr) - 1, info)] * FPS
    duree = len(passe) / FPS
    wav = sortie[:-4] + "_passe.wav"
    # le son démarre `avance` s plus tôt : son attaque (début de la voix dans le fichier) tombe sur le repère
    piste_son(murmure, [max(0.0, t - avance) for t in info["murmures_s"]], gains, duree, wav)
    wav2 = sortie[:-4] + "_son.wav"
    subprocess.run([FFMPEG, "-v", "error", "-y", "-i", wav, "-i", wav, "-filter_complex", "[0:a][1:a]concat=n=2:v=0:a=1",
                    wav2], check=True)
    encoder(passe + passe, sortie, wav2)
    os.remove(wav)
    os.remove(wav2)


# Cette méthode permet de mesurer, image par image, la part du disque du réticule (rayon 4 % de la hauteur) couverte
# par l'arme ou les bras sur le rendu à fond uni.
def reticule(dossier, chemin_rapport):
    rapport = json.load(open(chemin_rapport, encoding="utf-8"))
    for v, r in rapport.items():
        vals = []
        for p in sorted(glob.glob(os.path.join(dossier, f"Inspect{v}_[0-9][0-9][0-9][0-9].png"))):
            a = np.asarray(Image.open(p).convert("RGB")).astype(float)
            h, w, _ = a.shape
            fond = np.median(a[:30].reshape(-1, 3), axis=0)
            yy, xx = np.mgrid[:h, :w]
            disque = (xx - w / 2) ** 2 + (yy - h / 2) ** 2 <= (0.04 * h) ** 2
            couvert = np.abs(a - fond).sum(axis=2) > 60
            vals.append(round(float(couvert[disque].mean()), 3))
            haut = couvert[: h // 2].mean()
            r["par_image"][len(vals) - 1]["couverture_moitie_haute"] = round(float(haut), 3)
            r["par_image"][len(vals) - 1]["couverture_reticule"] = vals[-1]
        i_s = int(round(r["resume"]["sursaut_s"] * FPS))
        r["resume"]["couverture_reticule_max"] = max(vals)
        r["resume"]["couverture_reticule_max_avant_sursaut"] = max(vals[:i_s])
        r["resume"]["couverture_moitie_haute_max"] = max(m.get("couverture_moitie_haute", 0) for m in r["par_image"])
        print(v, "réticule max", max(vals), "avant sursaut", max(vals[:i_s]), "moitié haute max",
              r["resume"]["couverture_moitie_haute_max"])
    json.dump(rapport, open(chemin_rapport, "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "videos":
        videos(sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4])
    elif mode == "son":
        g = [float(x) for x in (sys.argv[7] if len(sys.argv) > 7 else "-6,-3,0").split(",")]
        av = float(sys.argv[8]) if len(sys.argv) > 8 else 0.0
        son(sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4], sys.argv[5], sys.argv[6], g, av)
    elif mode == "reticule":
        reticule(sys.argv[2], sys.argv[3])
