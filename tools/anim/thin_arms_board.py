# /// script
# dependencies = ["pillow"]
# ///
"""Compose la planche avant / après des bras fins (#680) à partir des captures Studio de thin_arms_studio_render.luau.

Usage : uv run tools/anim/thin_arms_board.py <index.json> <captures> <x0,y0,x1,y1> <planche.png> [titre] [largeur_case]
  <index.json>  : <shots>.index.json écrit par thin_arms_shots.py (lignes = poses, colonnes = avant + variantes)
  <x0,y0,x1,y1> : viewport de Studio dans la capture (pixels) ; recadré au centre en 16:9 (FOV vertical inchangé)
"""

import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

index = json.load(open(sys.argv[1], encoding="utf-8"))
captures = sys.argv[2]
x0, y0, x1, y1 = (int(v) for v in sys.argv[3].split(","))
out = sys.argv[4]
title = sys.argv[5] if len(sys.argv) > 5 else index["viewmodel"]
cell_w = int(sys.argv[6]) if len(sys.argv) > 6 else 480
cell_h = cell_w * 9 // 16

# recadrage 16:9 centré dans le viewport
vw, vh = x1 - x0, y1 - y0
if vw / vh > 16 / 9:
	cw = vh * 16 // 9
	crop = (x0 + (vw - cw) // 2, y0, x0 + (vw - cw) // 2 + cw, y1)
else:
	ch = vw * 9 // 16
	crop = (x0, y0 + (vh - ch) // 2, x1, y0 + (vh - ch) // 2 + ch)

try:
	font = ImageFont.truetype("arial.ttf", 18)
	big = ImageFont.truetype("arialbd.ttf", 26)
except OSError:
	font = big = ImageFont.load_default()

cols = index["columns"]
rows = index["rows"]
label_w, head_h, title_h = 150, 32, 44
board = Image.new("RGB", (label_w + cell_w * len(cols), title_h + head_h + cell_h * len(rows)), (24, 24, 28))
draw = ImageDraw.Draw(board)
draw.text((10, 8), title, font=big, fill=(240, 240, 240))
for c, name in enumerate(cols):
	draw.text((label_w + c * cell_w + 8, title_h + 6), name, font=font, fill=(255, 210, 120))
for r, row in enumerate(rows):
	y = title_h + head_h + r * cell_h
	draw.text((8, y + cell_h // 2 - 20), f"{row['anim']}\n{row['t']:.2f} s", font=font, fill=(230, 230, 230))
	for c, shot in enumerate(row["shots"]):
		path = os.path.join(captures, shot + ".png")
		if not os.path.isfile(path):
			draw.text((label_w + c * cell_w + 8, y + 8), "absente", font=font, fill=(255, 80, 80))
			continue
		img = Image.open(path).convert("RGB").crop(crop).resize((cell_w, cell_h), Image.LANCZOS)
		board.paste(img, (label_w + c * cell_w, y))
		draw.rectangle((label_w + c * cell_w, y, label_w + (c + 1) * cell_w - 1, y + cell_h - 1), outline=(24, 24, 28), width=2)
board.save(out)
print(out, board.size, "recadrage", crop)
