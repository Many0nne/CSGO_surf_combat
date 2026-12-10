# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Planche agrandie d'images de la réf. avec grille normalisée (0..1), pour relever des points.
usage : uv run assets/karambit_viewmodel/zoom_ref.py <ref_dir> <sortie.jpg> <x0,y0,x1,y1 normalisés> <échelle> <colonnes> <pas de grille> <images...>"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

ref, out = sys.argv[1], sys.argv[2]
x0, y0, x1, y1 = [float(v) for v in sys.argv[3].split(",")]
scale, cols, step = float(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6])
frames = [int(v) for v in sys.argv[7:]]
W, H = 1280, 720
font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 15)
big = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 26)
tiles = []
for i in frames:
	im = Image.open(os.path.join(ref, f"ref_{i:04d}.png")).convert("RGB")
	box = (round(x0 * W), round(y0 * H), round(x1 * W), round(y1 * H))
	t = im.crop(box)
	t = t.resize((round(t.width * scale), round(t.height * scale)), Image.LANCZOS)
	d = ImageDraw.Draw(t)
	k = 0
	v = round(x0 / step) * step
	while v <= x1 + 1e-9:
		if v >= x0:
			x = (v - x0) * W * scale
			major = abs(round(v / (step * 2)) * step * 2 - v) < 1e-6
			d.line([(x, 0), (x, t.height)], fill=(255, 255, 0) if major else (150, 150, 150), width=1)
			if major:
				d.text((x + 2, 2), f"{v:.2f}".lstrip("0"), fill=(255, 255, 0), font=font)
		v += step
	v = round(y0 / step) * step
	while v <= y1 + 1e-9:
		if v >= y0:
			y = (v - y0) * H * scale
			major = abs(round(v / (step * 2)) * step * 2 - v) < 1e-6
			d.line([(0, y), (t.width, y)], fill=(255, 255, 0) if major else (150, 150, 150), width=1)
			if major:
				d.text((2, y + 2), f"{v:.2f}".lstrip("0"), fill=(255, 255, 0), font=font)
		v += step
	d.rectangle([t.width - 60, t.height - 34, t.width, t.height], fill=(0, 0, 0))
	d.text((t.width - 54, t.height - 32), str(i), fill=(255, 120, 120), font=big)
	tiles.append(t)
tw, th = tiles[0].size
rows = (len(tiles) + cols - 1) // cols
b = Image.new("RGB", (tw * cols, th * rows))
for j, t in enumerate(tiles):
	b.paste(t, ((j % cols) * tw, (j // cols) * th))
b.save(out, quality=88)
print(out, b.size)
