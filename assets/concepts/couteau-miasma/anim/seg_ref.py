# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "imageio-ffmpeg"]
# ///
"""Découpe d'une démonstration d'animations à caméra fixe (#694, A7, référence 05) : écart de chaque image au repos
(image de référence donnée), à 10 i/s en 160×90 gris ; un segment = une suite d'images loin du repos, séparée par un
retour au repos. Écrit la liste des segments (début, fin, durée) en JSON et l'affiche.

Usage : uv run seg_ref.py <video> <t_repos> <sortie.json> [seuil] [debut] [fin]
"""

import json
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

FF = imageio_ffmpeg.get_ffmpeg_exe()
W, H, FPS = 160, 90, 10


# Cette méthode permet de lire la vidéo en images grises réduites (10 i/s) lorsqu'on cherche les segments.
def frames(video, t0=0.0, t1=None):
    cmd = [FF, "-v", "error", "-ss", str(t0), "-i", video]
    if t1:
        cmd += ["-t", str(t1 - t0)]
    cmd += ["-vf", f"fps={FPS},scale={W}:{H},format=gray", "-f", "rawvideo", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, H, W).astype(np.float32)


# Cette méthode permet de regrouper les images loin du repos en segments (trous de moins de 0,3 s comblés).
def segments(dist, seuil, t0):
    on = dist > seuil
    out, start, gap = [], None, 0
    for i, v in enumerate(on):
        if v:
            if start is None:
                start = i
            gap = 0
        elif start is not None:
            gap += 1
            if gap > 3:
                end = i - gap
                if end - start >= 3:
                    out.append((t0 + start / FPS, t0 + (end + 1) / FPS))
                start, gap = None, 0
    return out


if __name__ == "__main__":
    video, t_rest, out = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    seuil = float(sys.argv[4]) if len(sys.argv) > 4 else 12.0
    t0 = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
    t1 = float(sys.argv[6]) if len(sys.argv) > 6 else None
    rest = frames(video, t_rest, t_rest + 0.1)[0]
    fr = frames(video, t0, t1)
    # écart mesuré sur la zone des mains au repos
    zone = (slice(50, 90), slice(96, 136))  # mains au repos (bas droit) : immobiles au repos, le feuillage y bouge peu
    dist = np.array([np.abs(f[zone] - rest[zone]).mean() for f in fr])
    segs = segments(dist, seuil, t0)
    json.dump({"segments": segs, "dist": dist.round(1).tolist()}, open(out, "w"))
    for i, (a, b) in enumerate(segs):
        print(f"{i + 1:2d}  {a:6.1f} -> {b:6.1f}  ({b - a:4.1f} s)")
