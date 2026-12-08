# /// script
# dependencies = ["pillow"]
# ///
# Cette méthode permet d'agrandir une zone (x0 y0 x1 y1 facteur) avec une grille cotée tous les 10 px d'origine
# lorsqu'on relève des points à l'œil en coordonnées de l'image source.
import sys

from PIL import Image, ImageDraw

src, x0, y0, x1, y1, k, out = sys.argv[1], *map(int, sys.argv[2:7]), sys.argv[7]
im = Image.open(src).convert("RGB").crop((x0, y0, x1, y1))
im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
d = ImageDraw.Draw(im)
for x in range((x0 // 10 + 1) * 10, x1, 10):
    c = (0, 255, 255) if x % 50 == 0 else (0, 110, 110)
    d.line([((x - x0) * k, 0), ((x - x0) * k, im.height)], fill=c, width=1)
    if x % 50 == 0:
        d.text(((x - x0) * k + 2, 2), str(x), fill=(255, 255, 0))
for y in range((y0 // 10 + 1) * 10, y1, 10):
    c = (0, 255, 255) if y % 50 == 0 else (0, 110, 110)
    d.line([(0, (y - y0) * k), (im.width, (y - y0) * k)], fill=c, width=1)
    if y % 50 == 0:
        d.text((2, (y - y0) * k + 2), str(y), fill=(255, 255, 0))
im.save(out)
print(out, im.size)
