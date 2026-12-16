# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "imageio-ffmpeg", "scipy"]
# ///
"""Aperçu filaire de l'Inspect I1 (#694), sans Studio : contour de la lame, œil et pupille, avant-bras en boîtes, au FOV
du jeu (90°, 16:9), pour juger trajectoires et cadrage avant de réserver Studio. Pas un livrable.

Usage (dossier anim) : uv run apercu_i1.py <poses.json> <sortie.mp4> [Piste ...]
"""

import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
from videos_a3 import FONT, encode  # noqa: E402

W, H = 640, 360
# contour approximatif de la lame (repère de l'arme), fil (-X) puis dos (+X), relevé sur LameBords.fbx
FIL = [(-5.76, 0.2), (-4.5, -0.45), (-4.0, -0.53), (-3.5, -0.62), (-3.0, -0.71), (-2.5, -0.83), (-2.0, -0.91),
       (-1.5, -1.0), (-1.0, -1.08), (-0.5, -1.2), (0.0, -1.25), (0.3, -0.5)]
DOS = [(0.3, 0.6), (0.0, 1.4), (-0.5, 1.41), (-1.2, 1.34), (-2.0, 1.12), (-2.5, 0.99), (-3.0, 0.87), (-3.5, 0.66),
       (-4.0, 0.41), (-4.5, 0.25)]
MANCHE = [(0.3, -0.2), (1.9, -0.2), (1.9, 0.2), (0.3, 0.2)]


# Cette méthode permet de projeter un point caméra en pixels de l'aperçu.
def px(p):
    u, v, _ = pl.project(p)
    return (u * W, v * H)


# Cette méthode permet de dessiner une image de l'aperçu à partir d'une pose sérialisée.
def dessiner(pose):
    M = np.array(pose["M"])
    im = Image.new("RGB", (W, H), (150, 160, 170))
    d = ImageDraw.Draw(im)
    contour = [(x, y, 0.0) for y, x in FIL] + [(x, y, 0.0) for y, x in DOS]
    pts = [pl.apply(M, p) for p in contour]
    if all(-p[2] > 0.1 for p in pts):
        d.polygon([px(p) for p in pts], fill=(95, 95, 100), outline=(40, 40, 40))
    pts = [pl.apply(M, (x, y, 0.0)) for y, x in MANCHE]
    d.polygon([px(p) for p in pts], fill=(70, 50, 40))
    eye = pl.apply(M, pl.REP["OeilCentre"])
    r = 0.37 * np.linalg.norm(M[:3, 0]) / -eye[2] * H / 2
    c = px(eye)
    d.ellipse((c[0] - r, c[1] - r, c[0] + r, c[1] + r), fill=(200, 60, 50))
    R = M[:3, :3] / np.linalg.norm(M[:3, 0])
    P = np.array(pose["pupil"])
    g = R @ P @ pl.IRIS_MODEL
    pc = px(eye + g * 0.3)
    d.ellipse((pc[0] - r * 0.35, pc[1] - r * 0.35, pc[0] + r * 0.35, pc[1] + r * 0.35), fill=(20, 20, 20))
    for side, a in pose["arms"].items():
        # avant-bras : sections successives (disques) du poignet vers le coude, coupées au plan proche
        Mlow = np.array(a["lower"])
        hl = a["lower_len"] / 2
        col = (204, 142, 105) if side == "Right" else (186, 120, 92)
        for k in range(60, -1, -1):
            p = pl.apply(Mlow, [0, -hl + 2 * hl * k / 60, 0])
            if -p[2] < 0.25:
                continue
            rr = 0.45 / -p[2] * H / 2
            c = px(p)
            d.ellipse((c[0] - rr, c[1] - rr, c[0] + rr, c[1] + rr), fill=col)
    d.line((W / 2 - 6, H / 2, W / 2 + 6, H / 2), fill=(255, 0, 0))
    d.line((W / 2, H / 2 - 6, W / 2, H / 2 + 6), fill=(255, 0, 0))
    return im


if __name__ == "__main__":
    poses = json.load(open(sys.argv[1], encoding="utf-8"))
    pistes = sys.argv[3:] or sorted({p["meta"]["track"] for p in poses})
    par = {t: [p for p in poses if p["meta"]["track"] == t] for t in pistes}
    n = max(len(v) for v in par.values())
    seq = []
    for k in range(n):
        im = Image.new("RGB", (W * len(pistes), H + 24), (20, 20, 20))
        for j, t in enumerate(pistes):
            fr = par[t][min(k, len(par[t]) - 1)]
            im.paste(dessiner(fr), (j * W, 24))
            ImageDraw.Draw(im).text((j * W + 6, 2), f"{t}  {k / 30:.2f} s", fill="white", font=FONT)
        seq.append(im)
    encode(seq + [seq[-1]] * 15 + [s for s in seq for _ in range(3)], sys.argv[2])
