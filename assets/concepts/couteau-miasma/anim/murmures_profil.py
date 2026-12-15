# /// script
# requires-python = ">=3.10"
# dependencies = ["imageio-ffmpeg", "numpy", "requests"]
# ///
"""Profil des murmures candidats (#694, I1) : centre spectral (grave / aigu), nombre de bouffées (attaques au-dessus du
bruit de fond), part de souffle (énergie au-dessus de 4 kHz), début et fin du son. Aide à décrire et à caler, ne
remplace pas l'écoute.

Usage : uv run murmures_profil.py <dossier> → profil.json (et ajout dans candidats.json)
"""

import json
import os
import sys

import numpy as np

from murmures_telecharger import pcm

SR = 22050


# Cette méthode permet de mesurer le profil d'un son (mono, 22 050 Hz).
def profil(x):
    n = 1024
    trames = [x[i:i + n] * np.hanning(n) for i in range(0, len(x) - n, n // 2)]
    S = np.abs(np.fft.rfft(np.array(trames), axis=1))
    f = np.fft.rfftfreq(n, 1 / SR)
    e = S.sum(axis=1)
    centre = float((S * f).sum() / S.sum())
    souffle = float(S[:, f > 4000].sum() / S.sum())
    env = np.sqrt((np.array(trames) ** 2).mean(axis=1))
    seuil = 0.25 * env.max()
    att = [i for i in range(1, len(env)) if env[i] > seuil >= env[i - 1]]
    actif = np.where(env > 0.1 * env.max())[0]
    dt = n / 2 / SR
    return {"centre_spectral_hz": round(centre), "part_souffle_4k": round(souffle, 2), "bouffees": len(att),
            "attaques_s": [round(a * dt, 2) for a in att], "debut_s": round(float(actif[0] * dt), 2),
            "fin_s": round(float(actif[-1] * dt), 2), "energie_max_s": round(float(np.argmax(e) * dt), 2)}


if __name__ == "__main__":
    d = sys.argv[1]
    cands = json.load(open(os.path.join(d, "candidats.json"), encoding="utf-8"))
    for c in cands:
        c["profil"] = profil(pcm(os.path.join(d, c["fichier"])))
        print(c["id"], c["titre"][:40], c["profil"])
    json.dump(cands, open(os.path.join(d, "candidats.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
