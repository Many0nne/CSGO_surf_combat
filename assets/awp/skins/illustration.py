"""Illustration d'un skin de l'AWP peinte hors du projet (modèle d'image) sur le gabarit de `gabarit.py` (#492).

Le recalage sur le gabarit (échelle et décalage par axe, couleurs prolongées au-delà du bord) est commun aux armes
(`tools/skins/art_fit.py`) ; ce module lit ensuite l'image recalée en coordonnées de la photo de profil.
"""

import os
import sys

import numpy as np
from scipy import ndimage

from common import mt, mt_px, mt_py
from gabarit import mapping, silhouette

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))), "tools", "skins"))
import art_fit  # noqa: E402

W, H = 2520, 1080  # taille du gabarit de référence
# Écarts entre deux texels des flancs, en px du gabarit, depuis le redépliage #624 : 1,0 sur le flanc gauche de la
# crosse (440 texels par unité ; 1,9 à 226 avant), 1,65 sur le flanc droit (265). L'image est filtrée à chacun, et
# chaque texel lit celle dont l'écart est le plus proche du sien (densité cuite, `m.den`).
TEXELS = (1.0, 1.65)
GABARIT_PX = mapping(W, H)[0] / mt.PX_S  # px du gabarit par unité (~436)



def load(path, deform=False):
	"""Cette méthode permet de charger une illustration, de la recaler sur le gabarit (déformée en douceur si deform,
	cf. `art_fit.refine`) et de prolonger ses couleurs hors de son bord ; renvoie l'image (H x W x 3, 0 à 1) et le
	recouvrement obtenu."""
	return art_fit.load(path, np.asarray(silhouette(W, H)) < 128, deform)


def sample(rgb, m):
	"""Cette méthode permet de lire l'illustration recalée sur les texels d'un matériau, par leur position de profil
	(le flanc droit la reçoit en miroir, comme les autres toiles)."""
	scale, ox, oy = mapping(W, H)
	u = mt_px(m.p[:, 0]) * scale + ox
	v = mt_py(m.p[:, 2]) * scale + oy
	return np.stack([ndimage.map_coordinates(rgb[..., c], [v, u], order=1, mode="nearest") for c in range(3)], axis=1)


def source(name):
	"""Cette méthode permet d'obtenir le chemin de l'illustration source d'un skin (`art/<skin>.png`)."""
	return os.path.join(os.path.dirname(os.path.abspath(__file__)), "art", f"{name}.png")


def prefilter(img, texel):
	"""Cette méthode permet de lisser une image du gabarit à la taille d'un texel (px du gabarit) avant de la lire,
	pour qu'une réduction donne des bords doux au lieu d'escaliers."""
	return ndimage.gaussian_filter(img, (texel * 0.5, texel * 0.5, 0))


def sample_filtered(images, m):
	"""Cette méthode permet de lire sur chaque texel l'image filtrée (une par écart de TEXELS) la plus proche de son
	propre écart de texel, tiré de la densité cuite (premier filtrage si la cuisson n'en a pas)."""
	if m.den is None:
		return sample(images[0], m)
	gap = GABARIT_PX / m.den
	pick = np.argmin(np.abs(gap[:, None] - np.array(TEXELS)[None, :]), axis=1)
	out = sample(images[0], m)
	for i in range(1, len(images)):
		sel = pick == i
		if sel.any():
			out[sel] = sample(images[i], m)[sel]
	return out


def filtered(img):
	"""Cette méthode permet d'obtenir l'image du gabarit filtrée à chaque écart de TEXELS (une par densité de flanc)."""
	return [prefilter(img, t) for t in TEXELS]
