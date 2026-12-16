# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Planches par piste (A2) : une vignette par pose, légende = n°, temps, rôle, part d'écran, œil, source.

Usage : uv run boards_a2.py <dossier_rendus> <poses.json> <mesures.json> <dossier_sortie> [suffixe]
Les images <nom>.png du dossier de rendus sont des aperçus Blender (fond transparent) ou des captures Studio recadrées.
"""

import json
import os
import subprocess
import sys

IMG, POSES, MES, OUT = sys.argv[1:5]
SUFFIX = sys.argv[5] if len(sys.argv) > 5 else ""
HERE = os.path.dirname(os.path.abspath(__file__))
poses = json.load(open(POSES, encoding="utf-8"))
mes = json.load(open(MES, encoding="utf-8"))
os.makedirs(OUT, exist_ok=True)


# Cette méthode permet d'écrire la légende d'une pose (temps, rôle, couverture, œil, source) lorsqu'on compose une planche.
def legend(p, i):
    m, meta = mes[p["name"]], p["meta"]
    eye = f"œil ({m['oeil_uv'][0]:.2f} ; {m['oeil_uv'][1]:.2f})" if m.get("oeil_uv") else "œil caché"
    defects = "|⚠ " + " ; ".join(p["checks"]["defects"]) if p["checks"]["defects"] else ""
    return (
        f"{meta['track']} {i} · t = {meta['t']:.3f} s · {meta['label']}"
        f"|écran {100 * m['couverture']:.0f} % (arme {100 * m['arme']:.0f}, bras {100 * m['bras']:.0f}) · "
        f"moitié haute {100 * m['moitie_haute']:.0f} % · réticule {100 * m['reticule']:.0f} % · {eye}"
        f"|esprit : {meta['source']}{defects}"
    )


tracks = {}
for p in poses:
    tracks.setdefault(p["meta"]["track"], []).append(p)
for track, items in tracks.items():
    args = [f"{p['name']}={legend(p, i + 1)}" for i, p in enumerate(items)]
    out = os.path.join(OUT, f"A2_{track}{SUFFIX}.jpg")
    cols = 3 if len(items) <= 6 else 4
    subprocess.run(
        ["uv", "run", "-q", os.path.join(HERE, "board.py"), IMG, out, str(cols), f"MIASMA · {track}"] + args, check=True
    )
