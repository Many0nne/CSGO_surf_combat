# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Gabarits complets de l'AWP (#631) : tout ce qu'un skin illustré habille, pour qu'un modèle d'image peigne un seul
dessin cohérent au lieu d'un flanc que le code prolonge (essai de vagues répétées sur IREZUMI, rejeté : « kaléidoscope »).

`uv run assets/awp/skins/gabarit_complet.py <dossier>` écrit, sur la toile du gabarit (2520 x 1080) :
- `gabarit_complet.png` : le flanc (noir) entouré d'une bande grise de RING px, le dessus, le dessous, les bouts et
  l'intérieur des trous du châssis dépliés à plat contre le bord qui les borde (une demi-épaisseur : le milieu du dessus
  est au bord extérieur de la bande, l'autre moitié est le reflet du flanc droit) ;
- `gabarit_accessoires.png` : la lunette déroulée (bande SCOPE_BOX, le dessus du tube au milieu de sa hauteur, le
  dessous en haut et en bas) et le flanc du chargeur (MAG_BOX).
Les positions servent aussi à relire l'image dans `irezumi.py` (`chassis_uv`, `scope_uv`, `mag_uv`).
"""

import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import mt  # noqa: E402
from gabarit import mapping, silhouette  # noqa: E402

W, H = 2520, 1080
SCALE, OX, OY = mapping(W, H)
GAB_PER_UNIT = SCALE / mt.PX_S  # px du gabarit par unité (~436)
HALF = 0.165  # demi-épaisseur du châssis (unités, mesurée sur les flancs de la cuisson)
RING = int(round(HALF * GAB_PER_UNIT))  # largeur de la bande dépliée (~72 px)
SCOPE_PX = (1868, 2946)  # étendue de la lunette en px photo (x)
SCOPE_R = 0.138  # rayon médian du tube (unités) : hauteur de la bande déroulée
SCOPE_BOX = (100, 120, 100 + int((SCOPE_PX[1] - SCOPE_PX[0]) * SCALE), 120 + int(2 * np.pi * SCOPE_R * GAB_PER_UNIT))
MAG_PX = (2418, 2670, 460, 645)  # flanc du chargeur en px photo (x0, x1, y0, y1)
MAG_BOX = (300, 640, 300 + int((MAG_PX[1] - MAG_PX[0]) * SCALE), 640 + int((MAG_PX[3] - MAG_PX[2]) * SCALE))


def chassis_mask():
	"""Cette méthode permet d'obtenir le flanc (vrai) et la bande dépliée autour de lui et dans ses trous (vrai)."""
	side = np.asarray(silhouette(W, H)) < 128
	ring = ~side & (ndimage.distance_transform_edt(~side) <= RING)
	return side, ring


def mag_mask():
	"""Cette méthode permet d'obtenir le flanc du chargeur sur la toile des accessoires (sa boîte de profil)."""
	m = np.zeros((H, W), bool)
	x0, y0, x1, y1 = MAG_BOX
	m[y0:y1, x0:x1] = True
	return m


def accessories_mask():
	"""Cette méthode permet d'obtenir la bande de la lunette et le flanc du chargeur (vrai) sur la toile des accessoires."""
	m = mag_mask()
	x0, y0, x1, y1 = SCOPE_BOX
	m[y0:y1, x0:x1] = True
	return m


def main():
	"""Cette méthode permet d'écrire les deux gabarits complets dans le dossier demandé."""
	out = sys.argv[1]
	os.makedirs(out, exist_ok=True)
	side, ring = chassis_mask()
	img = np.full((H, W), 255, np.uint8)
	img[ring] = 150
	img[side] = 0
	Image.fromarray(img).save(os.path.join(out, "gabarit_complet.png"))
	acc = np.where(accessories_mask(), 0, 255).astype(np.uint8)
	Image.fromarray(acc).save(os.path.join(out, "gabarit_accessoires.png"))
	print(f"[gabarit_complet] bande {RING} px, lunette {SCOPE_BOX}, chargeur {MAG_BOX} -> {out}")


if __name__ == "__main__":
	main()
