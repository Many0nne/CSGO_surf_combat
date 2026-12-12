# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Grilles de poses clés : pour chaque piste, une ligne par pose, image de référence et rendu Studio au même cadrage.

Usage : uv run assets/karambit_viewmodel/compose_poses.py <video> <index.json> <captures> <sortie_dossier> [x0,y0,x1,y1]
index.json : écrit par build_poses.py ({piste: [[id, temps_video], ...]}). Captures : <piste>_<id>.png (fenêtre Studio
entière, capture_server.py) ; x0,y0,x1,y1 = viewport dans la capture, recadré au centre en 16:9.
"""

import io
import os
import json
import subprocess
import sys

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont

video, index_path, captures, out_dir = sys.argv[1:5]
vp = [int(v) for v in sys.argv[5].split(",")] if len(sys.argv) > 5 else None
FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
FONT = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
W, H = 640, 360


def frame_at(t):
	"""Cette méthode permet d'extraire l'image de la vidéo à l'instant t."""
	cmd = [FFMPEG, "-v", "error", "-ss", f"{t:.4f}", "-i", video, "-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "-"]
	return Image.open(io.BytesIO(subprocess.run(cmd, capture_output=True, check=True).stdout)).convert("RGB").resize((W, H))


def render_of(path):
	"""Cette méthode permet de recadrer une capture Studio sur le viewport, au centre en 16:9."""
	im = Image.open(path).convert("RGB")
	x0, y0, x1, y1 = vp if vp else (0, 0, im.width, im.height)
	h = y1 - y0
	w = round(h * 16 / 9)
	cx = (x0 + x1) // 2
	return im.crop((cx - w // 2, y0, cx - w // 2 + w, y1)).resize((W, H))


def grid(lines):
	"""Cette méthode permet d'ajouter une grille au dixième sur une image 640x360 (même repère que la référence)."""
	d = ImageDraw.Draw(lines)
	for i in range(1, 10):
		d.line([(i * W / 10, 0), (i * W / 10, H)], fill=(255, 255, 255), width=1)
		d.line([(0, i * H / 10), (W, i * H / 10)], fill=(255, 255, 255), width=1)
	return lines


index = json.load(open(index_path, encoding="utf-8"))
for track, poses in index.items():
	board = Image.new("RGB", (2 * W, len(poses) * (H + 34)), (24, 24, 26))
	d = ImageDraw.Draw(board)
	for row, (pid, t) in enumerate(poses):
		y = row * (H + 34)
		board.paste(grid(frame_at(t)), (0, y + 34))
		path = f"{captures}/{track}_{pid}.png"
		if not os.path.exists(path):
			path = path[:-4] + ".jpg"
		if os.path.exists(path):
			board.paste(grid(render_of(path)), (W, y + 34))
		else:
			d.text((W + 40, y + 180), "hors cadre (poing sorti de l'écran)", fill=(200, 200, 200), font=FONT)
		d.text((8, y + 5), f"{pid}  réf. {t:.2f} s", fill=(255, 220, 60), font=FONT)
		d.text((W + 8, y + 5), f"{pid}  rendu en jeu (FOV 90, 16:9)", fill=(120, 220, 255), font=FONT)
	board.save(f"{out_dir}/poses_{track}.jpg", quality=88)
	print(f"{out_dir}/poses_{track}.jpg")
