# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy"]
# ///
"""Cartes du karambit CGTrader (#695, C2a) prêtes à envoyer : 1024², 8 bits, noms attendus par publish_skin.py.

Usage : uv run assets/karambit_knife/cgtrader_maps.py <dossier_tex_source> <dossier_sortie>
Sources (2048², UDIM 1001) : BaseColor RGBA, Metallic et Roughness en 16 bits, Normal RGB ; la carte Height n'a pas
d'équivalent dans SurfaceAppearance et n'est pas reprise. Valeurs inchangées (matières « tel quel »), seules la taille et
la profondeur changent. Sorties : Karambit_CG_Color / _Metal / _Rough / _Normal.png.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 1024
SRC = "Export-01_07 - Default_{}.1001.png"


def load_float(path):
	"""Cette méthode permet de lire une image (8 ou 16 bits, gris ou couleur) en tableau flottant 0..1 (h, w, canaux)."""
	im = Image.open(path)
	if im.mode in ("I;16", "I;16B", "I"):
		a = np.array(im, dtype=np.float64)
		return (a / (65535.0 if a.max() > 255 else 255.0))[..., None]
	return np.array(im.convert("RGBA" if "A" in im.mode else "RGB"), dtype=np.float64) / 255.0


def shrink(a):
	"""Cette méthode permet de réduire un tableau flottant à SIZE² par moyenne de blocs (2048 -> 1024 : blocs 2 x 2)."""
	k = a.shape[0] // SIZE
	return a.reshape(SIZE, k, SIZE, k, a.shape[2]).mean(axis=(1, 3))


def save(a, path, mode):
	"""Cette méthode permet d'écrire un tableau flottant 0..1 en PNG 8 bits (L, RGB ou RGBA)."""
	b = np.clip(np.round(a * 255), 0, 255).astype(np.uint8)
	Image.fromarray(b[..., 0] if mode == "L" else b, mode).save(path)
	print(path, mode, b.shape, "min", int(b.min()), "max", int(b.max()), "moyenne", round(float(b.mean()), 1))


def main():
	"""Cette méthode permet de convertir les quatre cartes utiles et de signaler un canal alpha non opaque."""
	src, out = Path(sys.argv[1]), Path(sys.argv[2])
	out.mkdir(parents=True, exist_ok=True)
	color = load_float(src / SRC.format("BaseColor"))
	if color.shape[2] == 4:
		alpha = color[..., 3]
		print("alpha de BaseColor : min", round(float(alpha.min()), 3), "pixels < 1 :", int((alpha < 1).sum()))
		color = color[..., :3]  # alpha retiré : la SurfaceAppearance du couteau est opaque
	save(shrink(color), out / "Karambit_CG_Color.png", "RGB")
	save(shrink(load_float(src / SRC.format("Metallic"))), out / "Karambit_CG_Metal.png", "L")
	save(shrink(load_float(src / SRC.format("Roughness"))), out / "Karambit_CG_Rough.png", "L")
	n = shrink(load_float(src / SRC.format("Normal"))) * 2 - 1  # moyenne de normales : renormalisée
	n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6)
	save(n * 0.5 + 0.5, out / "Karambit_CG_Normal.png", "RGB")


main()
