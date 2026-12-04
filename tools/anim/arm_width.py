# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Largeur apparente d'un avant-bras de viewmodel, rapportée à la largeur de l'écran (#664).

Usage : uv run tools/anim/arm_width.py <image> <ax,ay> <bx,by> [tolérance] [annotée.png]

- L'image est une image 16:9 entière (capture du jeu recadrée en 16:9, ou image extraite d'une vidéo).
- A et B sont deux points sur l'axe de l'avant-bras, en pixels de l'image : A près du bord de l'écran, B au poignet.
- À 35 %, 50 % et 65 % de AB, on parcourt la perpendiculaire à l'axe tant que la couleur reste proche (distance RGB <
  tolérance, défaut 45) de celle relevée sur l'axe ; la largeur est la longueur de ce segment. On rend la médiane des
  trois coupes, en pixels et en fraction de la largeur de l'image.
"""

import math
import sys

from PIL import Image, ImageDraw


# Cette méthode permet de lire un point "x,y" de la ligne de commande.
def parse_point(text: str) -> tuple[float, float]:
    x, y = text.split(",")
    return float(x), float(y)


# Cette méthode permet de relever la couleur moyenne autour d'un point de l'axe, pour ignorer un pixel isolé (bruit,
# compression de la vidéo).
def mean_color(img: Image.Image, x: float, y: float) -> tuple[float, float, float]:
    acc = [0.0, 0.0, 0.0]
    n = 0
    for dx in range(-2, 3):
        for dy in range(-2, 3):
            px = img.getpixel((int(x) + dx, int(y) + dy))
            for i in range(3):
                acc[i] += px[i]
            n += 1
    return acc[0] / n, acc[1] / n, acc[2] / n


# Cette méthode permet de mesurer la longueur du segment de même couleur qui traverse l'axe en (x, y), perpendiculairement
# à la direction (ux, uy) ; renvoie la largeur et ses deux extrémités.
def cut_width(img, x, y, ux, uy, tol):
    ref = mean_color(img, x, y)
    nx, ny = -uy, ux
    ends = []
    for sign in (1, -1):
        step = 0.0
        while True:
            px, py = x + sign * (step + 0.5) * nx, y + sign * (step + 0.5) * ny
            if not (0 <= px < img.width and 0 <= py < img.height):
                break
            c = img.getpixel((int(px), int(py)))
            if math.dist(c[:3], ref) >= tol:
                break
            step += 0.5
        ends.append((x + sign * step * nx, y + sign * step * ny))
    return math.dist(ends[0], ends[1]), ends


# Cette méthode permet de mesurer l'avant-bras et d'écrire l'image annotée lorsque le script est lancé.
def main():
    if len(sys.argv) < 4:
        print(__doc__)
        sys.exit(1)
    img = Image.open(sys.argv[1]).convert("RGB")
    ax, ay = parse_point(sys.argv[2])
    bx, by = parse_point(sys.argv[3])
    tol = float(sys.argv[4]) if len(sys.argv) > 4 else 45.0
    out = sys.argv[5] if len(sys.argv) > 5 else None
    ratio = img.width / img.height
    if abs(ratio - 16 / 9) > 0.01:
        print(f"attention : image {img.width}x{img.height}, pas en 16:9 ({ratio:.3f})")
    length = math.dist((ax, ay), (bx, by))
    ux, uy = (bx - ax) / length, (by - ay) / length
    widths, cuts = [], []
    for t in (0.35, 0.5, 0.65):
        x, y = ax + t * (bx - ax), ay + t * (by - ay)
        w, ends = cut_width(img, x, y, ux, uy, tol)
        widths.append(w)
        cuts.append(ends)
        print(f"coupe {int(t * 100)} % : {w:.1f} px")
    widths.sort()
    median = widths[1]
    print(f"largeur = {median:.1f} px sur {img.width} px = {median / img.width:.3f} de la largeur de l'écran")
    if out:
        draw = ImageDraw.Draw(img)
        draw.line([(ax, ay), (bx, by)], fill=(0, 255, 0), width=2)
        for a, b in cuts:
            draw.line([a, b], fill=(255, 0, 255), width=3)
        img.save(out)


if __name__ == "__main__":
    main()
