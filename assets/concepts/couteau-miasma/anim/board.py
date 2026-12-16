# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Planche de poses (aperçus Blender ou captures Studio 1280x720) : fond gris, réticule, ligne de mi-hauteur, légende.

Usage : uv run board.py <dossier> <sortie.jpg> <colonnes> <titre> <nom>[=légende] ...
La légende d'une vignette peut contenir « | » pour passer à la ligne. Les images <nom>.png sont prises dans <dossier>
(fond transparent : posées sur un gris moyen ; image opaque : prise telle quelle).
"""

import os
import sys

from PIL import Image, ImageDraw, ImageFont

FOLDER, OUT, COLS, TITLE = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
ITEMS = [a.split("=", 1) if "=" in a else (a, a) for a in sys.argv[5:]]
CW, CH = 640, 360
BIG = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 16)
SMALL = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 15)
BG = (150, 160, 170)


# Cette méthode permet de préparer une vignette (fond, réticule, mi-hauteur, légende) lorsqu'on compose une planche.
def cell(name, label):
    path = os.path.join(FOLDER, name + ".png")
    im = Image.open(path).convert("RGBA")
    back = Image.new("RGBA", im.size, BG + (255,))
    back.alpha_composite(im)
    im = back.convert("RGB").resize((CW, CH), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    d.line((0, CH / 2, CW, CH / 2), fill=(255, 255, 255), width=1)
    d.line((CW / 2 - 8, CH / 2, CW / 2 + 8, CH / 2), fill=(255, 0, 0), width=2)
    d.line((CW / 2, CH / 2 - 8, CW / 2, CH / 2 + 8), fill=(255, 0, 0), width=2)
    lines = label.split("|")
    d.rectangle((0, 0, CW, 4 + 17 * len(lines)), fill=(20, 20, 20))
    for i, line in enumerate(lines):
        d.text((6, 2 + 17 * i), line, fill="white", font=BIG if i == 0 else SMALL)
    return im


rows = (len(ITEMS) + COLS - 1) // COLS
sheet = Image.new("RGB", (COLS * CW, rows * CH + 40), (10, 10, 10))
ImageDraw.Draw(sheet).text((10, 8), TITLE, fill="white", font=BIG)
for i, (name, label) in enumerate(ITEMS):
    sheet.paste(cell(name, label), ((i % COLS) * CW, 40 + (i // COLS) * CH))
sheet.save(OUT, quality=90)
print("OK", OUT)
