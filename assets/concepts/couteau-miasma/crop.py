# /// script
# dependencies = ["pillow"]
# ///
# Cette méthode permet d'agrandir une zone de l'image (x0 y0 x1 y1 facteur) lorsqu'on vérifie un contour à l'œil.
import sys
from pathlib import Path

from PIL import Image

src, x0, y0, x1, y1, k, out = sys.argv[1], *map(int, sys.argv[2:7]), sys.argv[7]
im = Image.open(src).convert("RGB").crop((x0, y0, x1, y1))
im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
im.save(Path(out))
print(out, im.size)
