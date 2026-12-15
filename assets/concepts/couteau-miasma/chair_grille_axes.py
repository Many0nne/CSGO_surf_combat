# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Chair, étape 1 reprise 2 (#694) : recadrage quadrillé de l'image redressée avec les axes du relevé (squelette, guide
# de lecture seulement) en trait fin, pour poser les cordons à la main sur leur crête.
#   uv run chair_grille_axes.py x0 y0 x1 y1 k sortie
import json
import sys

from PIL import Image, ImageDraw, ImageFont

x0, y0, x1, y1, k = (int(v) for v in sys.argv[1:6])
im = Image.open("controle/reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
d = ImageDraw.Draw(im, "RGBA")
f = ImageFont.truetype("arial.ttf", 13)
for x in range((x0 // 10 + 1) * 10, x1, 10):
    X = (x - x0) * k
    d.line([X, 0, X, im.height], fill=(0, 255, 255, 60 if x % 20 else 120))
    if x % 20 == 0:
        d.text((X + 2, 2), str(x), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
for y in range((y0 // 10 + 1) * 10, y1, 10):
    Y = (y - y0) * k
    d.line([0, Y, im.width, Y], fill=(0, 255, 255, 60 if y % 20 else 120))
    if y % 20 == 0:
        d.text((2, Y + 2), str(y), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
for a in json.load(open("controle/chair0_releve.json", encoding="utf-8"))["axes"]:
    d.line([((x - x0) * k, (y - y0) * k) for x, y in a["pts"]], fill=(80, 255, 80, 200), width=2)
im.save(sys.argv[6])
print(sys.argv[6], im.size)
