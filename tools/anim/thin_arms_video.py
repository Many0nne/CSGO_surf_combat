# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Vidéo avant / après des bras fins (#680) : pour chaque piste, colonnes côte à côte (actuel, puis chaque variante),
à vitesse réelle puis au ralenti ×4, titrée, toutes les pistes bout à bout dans une seule vidéo.

Usage : uv run tools/anim/thin_arms_video.py <x0,y0,x1,y1> <sortie.mp4> "<index.json>|<captures>" [...]
  <index.json> : <shots>.index.json de thin_arms_shots.py rendu avec « @* » (toutes les images à 30 i/s)
  <x0,y0,x1,y1>: viewport de Studio dans les captures ; recadré au centre en 16:9 (FOV vertical inchangé)
"""

import json
import os
import subprocess
import sys
import tempfile

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
FPS = 30
WIDTH, HEIGHT = 1920, 1080
SLOW = 4  # ralenti ×0,25
HOLD = 12  # images figées à la fin de chaque passage (0,4 s)

x0, y0, x1, y1 = (int(v) for v in sys.argv[1].split(","))
out = sys.argv[2]
sources = [a.split("|") for a in sys.argv[3:]]

vw, vh = x1 - x0, y1 - y0
cw = vh * 16 // 9
crop = (x0 + (vw - cw) // 2, y0, x0 + (vw - cw) // 2 + cw, y1)

try:
	font = ImageFont.truetype("arial.ttf", 22)
	big = ImageFont.truetype("arialbd.ttf", 30)
except OSError:
	font = big = ImageFont.load_default()


def compose(row_shots, columns, captures, title, speed, t, key=None):
	"""Cette méthode permet de composer une image de la vidéo, toujours en 1920 × 1080 : deux ou trois colonnes côte à
	côte, ou une grille 2 × 2 au-delà (titre, vitesse, numéro de clé et instant, nom de chaque colonne)."""
	n = len(columns)
	head, label = 56, 34
	if n <= 3:
		cell_w = WIDTH // max(n, 2)
		grid = [(c, 0) for c in range(n)]
	else:
		cell_w = (HEIGHT - head - 2 * label) * 16 // 9 // 2
		grid = [(c % 2, c // 2) for c in range(n)]
	cell_h = cell_w * 9 // 16
	ncols = max(g[0] for g in grid) + 1
	nrows = max(g[1] for g in grid) + 1
	x_off = (WIDTH - cell_w * ncols) // 2
	y_off = head + (HEIGHT - head - nrows * (cell_h + label)) // 2
	img = Image.new("RGB", (WIDTH, HEIGHT), (20, 20, 24))
	d = ImageDraw.Draw(img)
	d.text((12, 10), title, font=big, fill=(240, 240, 240))
	stamp = f"{speed}   " + (f"image {key}   " if key is not None else "") + f"t = {t:.3f} s"
	d.text((WIDTH - 12 - d.textlength(stamp, font=big), 12), stamp, font=big, fill=(255, 210, 120))
	for (gx, gy), shot, name in zip(grid, row_shots, columns):
		x, y = x_off + gx * cell_w, y_off + gy * (cell_h + label)
		path = os.path.join(captures, shot + ".png")
		if os.path.isfile(path):
			cell = Image.open(path).convert("RGB").crop(crop).resize((cell_w, cell_h), Image.LANCZOS)
			img.paste(cell, (x, y))
		d.rectangle((x, y, x + cell_w - 1, y + cell_h - 1), outline=(20, 20, 24), width=3)
		d.text((x + 10, y + cell_h + 4), name, font=font, fill=(255, 210, 120))
	return img


tmp = tempfile.mkdtemp(prefix="thin_arms_video_")
count = 0
for index_path, captures in sources:
	index = json.load(open(index_path, encoding="utf-8"))
	vm = index["viewmodel"]
	columns = index["columns"]
	anims = []
	for row in index["rows"]:
		if not anims or anims[-1][0] != row["anim"]:
			anims.append((row["anim"], []))
		anims[-1][1].append(row)
	for anim, rows in anims:
		cols = rows[0].get("columns", columns)
		title = f"{vm} - {anim} : " + " | ".join(cols)
		for speed, repeat in (("x1", 1), ("x0,25", SLOW)):
			frames = [
				compose(r["shots"], r.get("columns", columns), captures, title, speed, r["t"], r.get("i"))
				for r in rows
			]
			for k, img in enumerate(frames):
				reps = repeat + (HOLD if k == len(frames) - 1 else 0)
				for _ in range(reps):
					img.save(os.path.join(tmp, f"f{count:06d}.png"))
					count += 1
		print(vm, anim, len(rows), "images")

subprocess.run(
	[FFMPEG, "-y", "-loglevel", "error", "-framerate", str(FPS), "-i", os.path.join(tmp, "f%06d.png"),
	 "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", out],
	check=True,
)
print(out, count, "images")
