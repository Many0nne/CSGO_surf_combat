"""Illustration d'un skin du karambit peinte hors du projet (modèle d'image) sur `gabarit_masque.png` (#827).

L'image doit couvrir le noir ET la bande grise de la lame et de l'anneau. Recalage commun aux armes (`tools/skins/art_fit.py`),
puis lecture par chaque texel à sa place sur la toile (`common.Knife`) : à l'endroit sur la face A (repos), en
miroir et à l'endroit aussi sur la face B (Inspect).
"""

import os

import numpy as np
from PIL import Image
from scipy import ndimage

import art_fit  # tools/skins, mis dans le chemin par common


RIM = 12  # px de toile : marge où un blanc est du papier laissé par le modèle d'image, pas du dessin
FRINGE = 4  # px de toile rognés au bord du dessin avant de le prolonger


def source(name):
	"""Cette méthode permet d'obtenir le chemin de l'illustration source d'un skin (`art/<skin>.png`)."""
	return os.path.join(os.path.dirname(os.path.abspath(__file__)), "art", f"{name}.png")


def load(kn, path, deform=False):
	"""Cette méthode permet de charger une illustration et de la recaler sur la lame, l'anneau et leur bande (déformée en douceur si
	deform, cf. `art_fit.refine`) ; renvoie l'image de toile (H x W x 3, 0 à 1) et le recouvrement obtenu."""
	img = Image.open(path).convert("RGB")
	params, score = art_fit.fit(img, kn.full)
	rgb = np.asarray(art_fit.warp(img, params, kn.full.shape[::-1]), np.float64) / 255
	if deform:
		rgb = art_fit.refine(rgb, kn.full)
		score = art_fit.overlap(rgb, kn.full)
	# prolonge les couleurs hors du dessin, comme art_fit.extend, mais garde les blancs peints à plus de RIM px du bord :
	# pris pour du fond, ils étaient bouchés par la couleur voisine
	ink = art_fit.art_mask(rgb * 255) | (ndimage.distance_transform_edt(kn.full) >= RIM)
	# FRINGE : le bord du dessin, mêlé de blanc par la mise à l'échelle, ferait un liseré clair une fois prolongé
	ink = ndimage.binary_erosion(ink, iterations=FRINGE, border_value=1)
	_, (iy, ix) = ndimage.distance_transform_edt(~ink, return_indices=True)
	return rgb[iy, ix], score
