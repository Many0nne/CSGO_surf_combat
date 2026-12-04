# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Aperçu rapide d'une pose de viewmodel en blocs, sans Studio (#664).

Usage : uv run tools/anim/preview_pose.py <rig.json> <poses.json> <pose> <sortie.png> [fond.png]

Dessine chaque pièce (boîte de la taille de rig.json["parts"], CFrame de poses.json[pose]["parts"], espace caméra)
au FOV du jeu (90° vertical) dans une image 1280x720, sur un fond uni ou sur une image 16:9 donnée. Les cylindres sont
dessinés en boîtes : l'aperçu sert à régler cadrage et épaisseur, le rendu juste se fait dans Studio.
"""

import json
import sys

from PIL import Image, ImageDraw

W, H = 1280, 720
ASPECT = W / H
NEAR = 0.05
LIGHT = (0.3, 0.8, 0.5)
SKIN = (204, 142, 105)
GUN = (62, 64, 68)


# Cette méthode permet d'appliquer une CFrame Roblox (12 composantes) à un point local.
def apply(cf, p):
    x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf
    return (
        x + r00 * p[0] + r01 * p[1] + r02 * p[2],
        y + r10 * p[0] + r11 * p[1] + r12 * p[2],
        z + r20 * p[0] + r21 * p[1] + r22 * p[2],
    )


# Cette méthode permet de projeter un point de l'espace caméra en pixels (FOV 90° vertical, 16:9).
def project(p):
    depth = -p[2]
    return (W / 2 * (1 + p[0] / (depth * ASPECT)), H / 2 * (1 - p[1] / depth))


def main():
    if len(sys.argv) < 5:
        print(__doc__)
        sys.exit(1)
    rig = json.load(open(sys.argv[1], encoding="utf-8"))
    poses = json.load(open(sys.argv[2], encoding="utf-8"))
    parts = poses[sys.argv[3]]["parts"]
    img = Image.open(sys.argv[5]).convert("RGB").resize((W, H)) if len(sys.argv) > 5 else Image.new("RGB", (W, H), (150, 160, 170))
    draw = ImageDraw.Draw(img)
    faces = []
    for name, cf in parts.items():
        sx, sy, sz = (v / 2 for v in rig["parts"][name])
        corners = [apply(cf, (a * sx, b * sy, c * sz)) for a in (-1, 1) for b in (-1, 1) for c in (-1, 1)]
        base = SKIN if ("Arm" in name or "Hand" in name) else GUN
        # faces : indices des coins (a, b, c) -> a*4 + b*2 + c, et normale locale
        for axis in range(3):
            for sign in (-1, 1):
                idx = [i for i in range(8) if ((i >> (2 - axis)) & 1) == (1 if sign > 0 else 0)]
                quad = [corners[idx[0]], corners[idx[1]], corners[idx[3]], corners[idx[2]]]
                if any(-q[2] < NEAR for q in quad):
                    continue
                n_local = [0, 0, 0]
                n_local[axis] = sign
                n = apply([0, 0, 0] + cf[3:], n_local)
                center = [sum(q[k] for q in quad) / 4 for k in range(3)]
                if sum(n[k] * center[k] for k in range(3)) >= 0:
                    continue
                shade = 0.55 + 0.45 * max(0.0, sum(n[k] * LIGHT[k] for k in range(3)))
                color = tuple(int(c * shade) for c in base)
                faces.append((-center[2], [project(q) for q in quad], color))
    for _, poly, color in sorted(faces, key=lambda f: -f[0]):
        draw.polygon(poly, fill=color)
    img.save(sys.argv[4])


if __name__ == "__main__":
    main()
