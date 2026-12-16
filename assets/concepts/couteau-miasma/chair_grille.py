# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Chair, étape 1 reprise 2 (#694) : recadrages quadrillés de l'image redressée, pour tracer les cordons à la main.
#   uv run chair_grille.py x0 y0 x1 y1 k sortie [traces.json]
# Grille tous les 10 px (coordonnées de l'image redressée), étiquetée tous les 20 px ; avec traces.json, les courbes
# déjà tracées sont posées dessus (numéro au départ).
import json
import sys

from PIL import Image, ImageDraw, ImageFont

x0, y0, x1, y1, k = (int(v) for v in sys.argv[1:6])
sortie = sys.argv[6]
im = Image.open("controle/reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
d = ImageDraw.Draw(im, "RGBA")
try:
    f = ImageFont.truetype("arial.ttf", 14)
except OSError:
    f = ImageFont.load_default()
for x in range((x0 // 10 + 1) * 10, x1, 10):
    X = (x - x0) * k
    d.line([X, 0, X, im.height], fill=(0, 255, 255, 70 if x % 20 else 130), width=1)
    if x % 20 == 0:
        d.text((X + 2, 2), str(x), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
for y in range((y0 // 10 + 1) * 10, y1, 10):
    Y = (y - y0) * k
    d.line([0, Y, im.width, Y], fill=(0, 255, 255, 70 if y % 20 else 130), width=1)
    if y % 20 == 0:
        d.text((2, Y + 2), str(y), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
if len(sys.argv) > 7:
    for i, c in enumerate(json.load(open(sys.argv[7], encoding="utf-8"))["cordons"]):
        pts = [((x - x0) * k, (y - y0) * k) for x, y in c["pts"]]
        d.line(pts, fill=(255, 60, 255, 230), width=3)
        d.text(pts[0], str(i), fill=(255, 255, 255), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
im.save(sortie)
print(sortie, im.size)
