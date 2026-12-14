# /// script
# requires-python = ">=3.10"
# dependencies = ["soundcard", "numpy"]
# ///
"""Enregistre le son de la sortie par défaut du poste (boucle WASAPI) pendant une durée donnée, pour la vidéo en jeu de
l'Inspect de MIASMA (#694, E2) : Studio joue le playtest, ce script capte ce qu'on entend. Écrit un WAV 48 kHz stéréo
et l'instant (horloge du poste) du début de l'enregistrement, pour le recaler sur les images.

Usage : uv run assets/miasma_viewmodel/preuve/son.py <sortie.wav> <durée_s>
"""

import json
import sys
import time
import wave

import numpy as np
import soundcard as sc

RATE = 48000

if __name__ == "__main__":
    out, duree = sys.argv[1], float(sys.argv[2])
    speaker = sc.default_speaker()
    mic = sc.get_microphone(speaker.name, include_loopback=True)
    with mic.recorder(samplerate=RATE, channels=2) as rec:
        t0 = time.time()
        data = rec.record(numframes=int(RATE * duree))
    pcm = (np.clip(data, -1, 1) * 32767).astype("<i2")
    with wave.open(out, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())
    json.dump({"debut": t0, "duree": duree, "sortie": speaker.name, "crete": float(np.abs(data).max())},
              open(out + ".json", "w"), indent=1)
    print("son", out, "crête", round(float(np.abs(data).max()), 4))
