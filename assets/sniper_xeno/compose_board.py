# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Assemble les vues de render_board.py en une planche titrée (#658).

uv run assets/sniper_xeno/compose_board.py <sortie.jpg> <titre> <vue.png>[=légende] ...

Deux vues par ligne, chacune réduite à 960 px de large ; la légende par défaut est le nom du fichier.
"""

import os
import sys

from PIL import Image, ImageDraw

CELL_W = 960
PAD = 12
HEADER = 44


# Cette méthode permet d'assembler les vues en grille de deux colonnes avec titre et légendes lorsqu'on lance le script.
def main():
	if len(sys.argv) < 4:
		print(__doc__)
		sys.exit(1)
	out, title, specs = sys.argv[1], sys.argv[2], sys.argv[3:]
	cells = []
	for spec in specs:
		path, _, label = spec.partition("=")
		img = Image.open(path).convert("RGB")
		img = img.resize((CELL_W, round(img.height * CELL_W / img.width)))
		cells.append((img, label or os.path.splitext(os.path.basename(path))[0]))
	rows = [cells[i : i + 2] for i in range(0, len(cells), 2)]
	heights = [max(c[0].height for c in row) + 30 for row in rows]
	sheet = Image.new("RGB", (2 * CELL_W + 3 * PAD, HEADER + sum(heights) + PAD * (len(rows) + 1)), (30, 32, 36))
	draw = ImageDraw.Draw(sheet)
	draw.text((PAD, 14), title, fill=(235, 235, 235))
	y = HEADER + PAD
	for row, h in zip(rows, heights):
		for k, (img, label) in enumerate(row):
			x = PAD + k * (CELL_W + PAD)
			sheet.paste(img, (x, y + 30))
			draw.text((x, y + 8), label, fill=(200, 200, 200))
		y += h + PAD
	sheet.save(out, quality=92)
	print(out)


if __name__ == "__main__":
	main()
