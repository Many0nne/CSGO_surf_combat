"""MIRE (#827) : fausse illustration quadrillée et fléchée, pour prouver que le dessin tombe au bon endroit avant de faire
peindre quoi que ce soit. Jamais publiée ni cataloguée.

`draw(kn)` dessine la mire sur la toile : cases de 100 px repérées (A1 en haut à gauche), un contour rouge à 20 px à
l'intérieur du bord, la bande dépliée en orange vif avec les mêmes traits prolongés, une flèche vers la pointe et une
vers le haut. `distort` la rend comme un modèle d'image : plus petite, décalée, étirée. `paint` recale et pose le tout.
"""

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import illustration
from common import H, W

FONT = "C:/Windows/Fonts/bahnschrift.ttf"
CELL = 100
SMALL = (1493, 640)  # taille rendue par Gemini pour un gabarit de 2520 x 1080 (cf. MOSAÏQUE)


def draw(kn):
	"""Cette méthode permet de dessiner la mire exacte sur la toile (PIL, blanc hors du couteau)."""
	yy, xx = np.mgrid[0:H, 0:W]
	i, j = xx // CELL, yy // CELL
	pal = np.array([(70, 150, 235), (245, 215, 80), (90, 195, 120), (215, 120, 200)], np.uint8)
	img = pal[(i % 2) + 2 * (j % 2)]
	img[kn.band] = (240, 120, 40)
	img[kn.sil & (kn.dist > 18) & (kn.dist < 24)] = (200, 20, 20)
	img[(xx % CELL < 4) | (yy % CELL < 4)] = (20, 20, 20)
	im = Image.fromarray(img)
	d = ImageDraw.Draw(im)
	f = ImageFont.truetype(FONT, 46)
	for r in range(H // CELL + 1):
		for c in range(W // CELL + 1):
			d.text((c * CELL + 52, r * CELL + 52), f"{chr(65 + r)}{c + 1}", fill=(10, 10, 10), font=f, anchor="mm")
	d.line((700, 760, 2050, 640), fill=(255, 255, 255), width=16)
	d.polygon([(2110, 635), (2040, 600), (2046, 680)], fill=(255, 255, 255))
	d.line((1480, 860, 1480, 610), fill=(255, 255, 255), width=16)
	d.polygon([(1480, 550), (1440, 620), (1520, 620)], fill=(255, 255, 255))
	out = np.asarray(im).copy()
	out[~kn.full] = 255
	return Image.fromarray(out)


def distort(im):
	"""Cette méthode permet de dégrader la mire comme le fait un modèle d'image : réduite, étirée de 1,5 % et décalée."""
	w, h = SMALL
	small = im.resize((int(w * 0.97), int(h * 0.955)), Image.LANCZOS)
	page = Image.new("RGB", SMALL, (255, 255, 255))
	page.paste(small, (31, 9))
	return page


def paint(kn, path):
	"""Cette méthode permet de recaler la mire (fichier) et de la poser telle quelle, mate, sur les deux séries de cartes."""
	rgb, score = illustration.load(kn, path)
	print(f"[mire] recouvrement {score:.3f}")
	exact = np.asarray(draw(kn), np.float64) / 255
	for c in kn.cards.values():
		c.paint(c.m.cov, kn.sample(c, rgb), 0.6, 0.0, detail=0.0, ao=0.3)
	return rgb, exact
