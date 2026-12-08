# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Assemble une planche d'images légendées (références ou rendus) sur une grille.

Usage : uv run compose_board.py <sortie.jpg> <colonnes> <largeur_case> <image>=<légende> [...]
"""

import sys

from PIL import Image, ImageDraw, ImageFont


def compose(out, cols, cell_w, items):
	"""Cette méthode permet de coller les images (mises à la largeur cell_w, hauteur commune) en grille avec leur légende."""
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 18)
	ims = []
	for spec in items:
		path, label = spec.split("=", 1)
		im = Image.open(path)
		if im.mode == "RGBA":  # rendu à fond transparent : posé sur un gris neutre
			bg = Image.new("RGBA", im.size, (58, 60, 64, 255))
			im = Image.alpha_composite(bg, im)
		im = im.convert("RGB")
		box_h = round(cell_w * 0.75)  # case 4:3, image ajustée sans déformation
		k = min(cell_w / im.width, box_h / im.height)
		ims.append((im.resize((round(im.width * k), round(im.height * k))), label))
	cell_h = round(cell_w * 0.75) + 30
	rows = (len(ims) + cols - 1) // cols
	board = Image.new("RGB", (cols * cell_w, rows * cell_h), (24, 24, 26))
	d = ImageDraw.Draw(board)
	for i, (im, label) in enumerate(ims):
		x, y = (i % cols) * cell_w, (i // cols) * cell_h
		board.paste(im, (x, y + 30))
		d.text((x + 6, y + 5), f"{i + 1}. {label}", fill=(255, 220, 60), font=font)
	board.save(out, quality=90)
	print(out)


compose(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4:])
