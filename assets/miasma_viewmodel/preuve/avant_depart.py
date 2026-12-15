# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Rééchantillonne à 30 i/s les captures brutes de `tools/anim/record_window.py` (<dossier>/raw/, instants dans
raw/times.txt, comptés depuis le départ détecté) en gardant `avant` secondes avant le départ (#694, E2b). Le départ est
la première capture qui diffère nettement de la première : une sortie d'arme qui entre par un coin de l'écran passe
sous le seuil à ses premières images, que l'enregistrement coupait.

Usage : uv run avant_depart.py <dossier> <Nom> <avant_s>  → <dossier>/<Nom>_0000.png… (image 0 = départ - avant)
"""

import os
import shutil
import sys

FPS = 30


if __name__ == "__main__":
    dossier, nom, avant = sys.argv[1], sys.argv[2], float(sys.argv[3])
    raw = os.path.join(dossier, "raw")
    caps = []
    for ligne in open(os.path.join(raw, "times.txt")):
        i, t = ligne.split()
        caps.append((float(t), os.path.join(raw, f"{i}.png")))
    k = 0
    while True:
        cible = -avant + k / FPS
        if cible > caps[-1][0]:
            break
        _, chemin = min(caps, key=lambda c: abs(c[0] - cible))
        shutil.copyfile(chemin, os.path.join(dossier, f"{nom}_{k:04d}.png"))
        k += 1
    print(f"{k} images à {FPS} i/s, départ à l'image {round(avant * FPS)}")
