# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg", "numpy", "matplotlib", "requests"]
# ///
"""Livrables de l'étape B3 (#694, Inspect de MIASMA), à partir des rendus Studio recadrés (crop_studio.py) ; reprend
les fonctions de `videos_i1.py` (incrustations Pillow, encodage, sonorisation, couverture du réticule) :
- Inspect_B3.mp4 : ×1 deux fois, puis ×0,25, repères MURMURE et SURSAUT ;
- Inspect_B2_B3.mp4 : B2 et B3 synchronisées, ×1 deux fois ;
- courbe_oeil.png : position (u, v) et taille de l'œil image par image, B2 et B3 superposées, et trajectoire à l'écran.

- B4 : B3 sonorisée avec chaque candidat de murmure (Inspect_B3_<id>.mp4), mêmes repères et gains qu'en B3
  (−6 / −3 / 0 dB) ; chaque occurrence part de l'attaque du son (début mesuré par murmures_profil.py), dure au plus
  3 s (fondu de 0,3 s) et est ramenée au niveau RMS de la référence 9126213744, pour comparer à l'oreille.

Usage :
  uv run videos_i3.py videos <images_B3> <images_B2> <rapport_B3.json> <rapport_B2.json> <sortie>
  uv run videos_i3.py courbe <rapport_B3.json> <rapport_B2.json> <sortie.png>
  uv run videos_i3.py sons <images_B3> <rapport_B3.json> <candidats.json> <dossier_mp3> <référence.mp3> <sortie>
"""

import json
import os
import subprocess
import sys

import numpy as np

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from PIL import Image  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import videos_i1 as v1  # noqa: E402


# Cette méthode permet de faire la vidéo de B3 et la vidéo B2 | B3 synchronisée lorsque les rendus sont recadrés.
def videos(dos3, dos2, rap3, rap2, sortie):
    os.makedirs(sortie, exist_ok=True)
    i3, i2 = rap3["B3"]["resume"], rap2["B2"]["resume"]
    fr3 = v1.images(dos3, "InspectB3")
    v1.encoder(v1.sequence(fr3, "B3", f"{i3['titre']}  ({i3['duree_s']:.2f} s)", i3), os.path.join(sortie, "Inspect_B3.mp4"))
    p3, p2 = v1.images(dos3, "InspectB3"), v1.images(dos2, "InspectB2")
    n = max(len(p3), len(p2))
    seq = []
    for _ in range(2):
        for k in list(range(n)) + [n - 1] * (v1.FPS // 2):
            im = Image.new("RGB", (2 * v1.W, v1.H))
            for j, (nom, fr, info) in enumerate((("B2", p2, i2), ("B3", p3, i3))):
                kk = min(k, len(fr) - 1)
                im.paste(v1.etiqueter(fr[kk], nom, info["titre"], "x1", kk, info), (v1.W * j, 0))
            seq.append(im)
    v1.encoder(seq, os.path.join(sortie, "Inspect_B2_B3.mp4"))


# Cette méthode permet de tracer la courbe de l'œil (u, v, taille) de B2 et B3 image par image, avec les repères des
# murmures et du sursaut, et la trajectoire de l'œil à l'écran jusqu'au sursaut.
def courbe(rap3, rap2, sortie):
    fig, ax = plt.subplots(2, 2, figsize=(14, 8))
    styles = {"B2": dict(color="#999999", lw=1.6, ls="--"), "B3": dict(color="#b0306a", lw=2.2)}
    for nom, rap in (("B2", rap2), ("B3", rap3)):
        mes, info = rap[nom]["par_image"], rap[nom]["resume"]
        t = [m["t"] for m in mes]
        u = [m["oeil_uv"][0] for m in mes]
        v = [m["oeil_uv"][1] for m in mes]
        taille = [m["oeil_pct_hauteur"] for m in mes]
        ax[0][0].plot(t, u, label=nom, **styles[nom])
        ax[0][1].plot(t, v, label=nom, **styles[nom])
        ax[1][0].plot(t, taille, label=nom, **styles[nom])
        i_s = int(round(info["sursaut_s"] * v1.FPS))
        ax[1][1].plot([x * 16 / 9 for x in u[: i_s + 1]], v[: i_s + 1], marker=".", ms=3, label=nom, **styles[nom])
        for tm in info["murmures_s"]:
            mu = min(int(round(tm * v1.FPS)), len(u) - 1)
            ax[1][1].plot(u[mu] * 16 / 9, v[mu], "o", color=styles[nom]["color"], ms=6)
    info = rap3["B3"]["resume"]
    titres = [("œil : u (0 gauche, 0,5 centre, 1 droite)", 0.5), ("œil : v (0 haut, 0,5 centre, 1 bas)", 0.5),
              ("œil : taille (% de la hauteur d'écran)", None)]
    for a, (titre, centre) in zip([ax[0][0], ax[0][1], ax[1][0]], titres):
        for k, tm in enumerate(info["murmures_s"]):
            a.axvline(tm, color="#6a3d9a", alpha=0.5, lw=1)
            a.text(tm, 1.0, f"M{k + 1}", transform=a.get_xaxis_transform(), ha="center", va="bottom", fontsize=9)
        a.axvline(info["sursaut_s"], color="#b22222", alpha=0.6, lw=1)
        a.text(info["sursaut_s"], 1.0, "SURSAUT", transform=a.get_xaxis_transform(), ha="center", va="bottom", fontsize=9)
        if centre is not None:
            a.axhline(centre, color="black", alpha=0.25, lw=0.8)
        a.set_title(titre, fontsize=10, pad=14)
        a.set_xlabel("temps (s)")
        a.grid(alpha=0.25)
        a.legend(fontsize=9)
    b = ax[1][1]
    b.set_xlim(0, 16 / 9)
    b.set_ylim(1, 0)
    b.set_aspect("equal")
    b.plot(0.5 * 16 / 9, 0.5, "+", color="red", ms=14, mew=2)
    b.set_title("trajectoire de l'œil à l'écran, de R2 au sursaut (points : murmures)", fontsize=10)
    b.legend(fontsize=9)
    b.grid(alpha=0.25)
    fig.tight_layout()
    fig.savefig(sortie, dpi=110)
    print("OK", sortie)


DUREE_MAX = 3.0  # durée d'une occurrence (celle de 9126213744)


# Cette méthode permet de mesurer le niveau RMS (dBFS) d'un son entre `debut` et `debut + DUREE_MAX` lorsqu'on aligne
# les niveaux des candidats sur la référence.
def rms_segment(chemin, debut):
    from murmures_telecharger import pcm

    x = pcm(chemin)[int(debut * 22050):int((debut + DUREE_MAX) * 22050)]
    return 20 * np.log10(np.sqrt((x**2).mean()) + 1e-9)


# Cette méthode permet de construire la piste audio d'une passe : trois occurrences du son (attaque sur chaque repère),
# coupées à DUREE_MAX avec un fondu, gains croissants plus la correction de niveau.
def piste(murmure, debut, temps, gains, duree, sortie):
    entrees, filtres = [], []
    for k, (tm, g) in enumerate(zip(temps, gains)):
        entrees += ["-i", murmure]
        ms = int(round(tm * 1000))
        filtres.append(f"[{k}:a]atrim=start={debut:.3f}:duration={DUREE_MAX},asetpts=PTS-STARTPTS,"
                       f"afade=t=out:st={DUREE_MAX - 0.3}:d=0.3,aformat=channel_layouts=stereo,volume={g:.2f}dB,"
                       f"adelay={ms}|{ms}[m{k}]")
    mix = "".join(f"[m{k}]" for k in range(len(temps)))
    # durée fixée en sortie (-t) : « apad,atrim » dans le graphe coupait la piste trop tôt quand les entrées sont rognées
    filtres.append(f"{mix}amix=inputs={len(temps)}:normalize=0:duration=longest,apad[out]")
    subprocess.run([v1.FFMPEG, "-nostdin", "-v", "error", "-y", *entrees, "-filter_complex", ";".join(filtres), "-map",
                    "[out]", "-t", f"{duree:.3f}", "-ar", "44100", sortie], check=True)


# Cette méthode permet de faire B3 sonorisée avec chaque candidat (×1 deux fois), niveau aligné sur la référence.
def sons(dossier, rap, candidats, dos_mp3, reference, sortie):
    info = rap["B3"]["resume"]
    fr = v1.images(dossier, "InspectB3")
    ref = rms_segment(reference, 0.3)
    for c in candidats:
        mp3 = os.path.join(dos_mp3, f"{c['id']}.mp3")
        debut = max(c["profil"]["debut_s"] - 0.05, 0.0)
        corr = ref - rms_segment(mp3, debut)
        titre = f"{info['titre']}  (son : {c['id']})"
        passe = [v1.etiqueter(f, "B3", titre, "x1", i, info) for i, f in enumerate(fr)]
        passe += [v1.etiqueter(fr[-1], "B3", titre, "x1", len(fr) - 1, info)] * v1.FPS
        wav = os.path.join(sortie, f"_{c['id']}.wav")
        piste(mp3, debut, info["murmures_s"], [g + corr for g in (-6, -3, 0)], len(passe) / v1.FPS, wav)
        wav2 = wav[:-4] + "_2.wav"
        subprocess.run([v1.FFMPEG, "-nostdin", "-v", "error", "-y", "-i", wav, "-i", wav, "-filter_complex",
                        "[0:a][1:a]concat=n=2:v=0:a=1", wav2], check=True)
        v1.encoder(passe + passe, os.path.join(sortie, f"Inspect_B3_{c['id']}.mp4"), wav2)
        os.remove(wav)
        os.remove(wav2)
        print(c["id"], f"début {debut:.2f} s, correction {corr:+.1f} dB")


if __name__ == "__main__":
    if sys.argv[1] == "sons":
        sons(sys.argv[2], json.load(open(sys.argv[3], encoding="utf-8")), json.load(open(sys.argv[4], encoding="utf-8")),
             sys.argv[5], sys.argv[6], sys.argv[7])
        sys.exit(0)
    if sys.argv[1] == "videos":
        videos(sys.argv[2], sys.argv[3], json.load(open(sys.argv[4], encoding="utf-8")),
               json.load(open(sys.argv[5], encoding="utf-8")), sys.argv[6])
    elif sys.argv[1] == "courbe":
        courbe(json.load(open(sys.argv[2], encoding="utf-8")), json.load(open(sys.argv[3], encoding="utf-8")), sys.argv[4])
