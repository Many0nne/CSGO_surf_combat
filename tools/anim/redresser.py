# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Remet à l'endroit les captures d'une scène retournée de 180° (chain_render.luau) et masque la notification Rojo.

Usage : uv run tools/anim/redresser.py <dossier> [--recadre x0,y0,x1,y1] [--coin 0.30,0.12] [--fond 205,205,208]

Chaque PNG du dossier est recadré sur le viewport (--recadre, pixels de la fenêtre ; sans l'option, image entière),
tourné de 180°, puis le rectangle haut gauche (fraction largeur, hauteur du recadrage) où tombe la notification est
recouvert de la couleur du fond. Les fichiers sont réécrits sur place : ne lancer qu'une fois par dossier (une seconde
passe les retournerait de nouveau).
"""

import argparse
import os

from PIL import Image


# Cette fonction permet de recadrer, remettre une capture à l'endroit et recouvrir le coin haut gauche, lorsque la scène
# a été rendue retournée.
def redresser(image, coin, fond, recadre=None):
	if recadre:
		image = image.crop(recadre)
	image = image.rotate(180)
	width, height = image.size
	box = (0, 0, int(width * coin[0]), int(height * coin[1]))
	image.paste(fond, box)
	return image


if __name__ == "__main__":
	parser = argparse.ArgumentParser()
	parser.add_argument("dossier")
	parser.add_argument("--recadre", default=None)
	parser.add_argument("--coin", default="0.30,0.12")
	parser.add_argument("--fond", default="205,205,208")
	args = parser.parse_args()
	recadre = tuple(int(v) for v in args.recadre.split(",")) if args.recadre else None
	coin = tuple(float(v) for v in args.coin.split(","))
	fond = tuple(int(v) for v in args.fond.split(","))
	count = 0
	for name in sorted(os.listdir(args.dossier)):
		if name.lower().endswith(".png"):
			path = os.path.join(args.dossier, name)
			with Image.open(path) as img:
				out = redresser(img.convert("RGB"), coin, fond, recadre)
			out.save(path)
			count += 1
	print(f"{count} images redressées")
