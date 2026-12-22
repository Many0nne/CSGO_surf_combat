# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy", "numba"]
# ///
"""Gabarit d'illustration du karambit (#827) : tout le couteau d'un seul tenant, à donner à un modèle d'image.

`uv run assets/karambit_knife/skins/gabarit.py <cuisson> <vue.npz> <dossier>` écrit (2520 x 1080) :
- `gabarit_masque.png` : couteau en noir (faces), bande grise autour (dessus, dessous, bouts et intérieur de l'anneau
  dépliés, `common.Knife.band`), blanc ailleurs. Sans texte : la seule image à joindre au modèle ;
- `gabarit_annote.png` : pièces, tranchant, zones cachées par le bras, taille minimale d'un détail (pour nous) ;
- `gabarit_vue.png` : ce que le joueur voit de chaque face, au repos (face A) et pendant l'Inspect (face B).
<vue.npz> : mesure de view_1p.py, faite sur le .glb de build_skin_model.py.
"""

import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

W, H = common.W, common.H
COLORS = {"Blade": (205, 208, 214), "Handle": (214, 196, 170), "Frame": (178, 205, 184)}
FONT = "C:/Windows/Fonts/bahnschrift.ttf"
FIL = 0.045  # fil repoli en acier nu le long du tranchant, si le skin le garde (unités, comme la M9)


def visibility(kn, view, key, face_b):
	"""Cette méthode permet de projeter sur la toile la part d'images où chaque point d'une face est vu (0 à 1) ; NaN hors
	du couteau."""
	x_out = view["normals"][:, 0]
	sel = (x_out > 0.5) if face_b else (x_out < -0.5)
	p = view["points"][sel]
	u, v = kn.to_canvas(-p[:, 2], p[:, 1])  # .glb : y dos, -z pointe
	val = (view[key][:, sel] > 0).mean(0)
	iu, iv = u.astype(int).clip(0, W - 1), v.astype(int).clip(0, H - 1)
	num, den = np.zeros((H, W)), np.zeros((H, W))
	np.add.at(num, (iv, iu), val), np.add.at(den, (iv, iu), 1.0)
	num, den = ndimage.gaussian_filter(num, 6), ndimage.gaussian_filter(den, 6)
	return np.where(kn.sil, num / np.maximum(den, 1e-6), np.nan)


def edge_line(kn):
	"""Cette méthode permet d'obtenir la bande du fil : le bord creux (haut) de la lame, hors talon côté manche."""
	blade = kn.sil_of["Blade"] & ~kn.sil_of["Handle"]
	top = np.zeros_like(blade)
	cols = np.nonzero(blade.any(0))[0]
	first = blade.argmax(0)
	y = np.arange(H)[:, None]
	top[:, cols] = (y >= first[cols]) & (y < first[cols] + 3 * FIL * kn.s)
	return blade & top & (kn.dist < FIL * kn.s)


def main():
	"""Cette méthode permet d'écrire le masque, le gabarit annoté et la carte de ce que le joueur voit."""
	bake, view_path, out = sys.argv[1:4]
	os.makedirs(out, exist_ok=True)
	kn, view = common.Knife(bake), np.load(view_path)
	mask = np.full((H, W), 255, np.uint8)
	mask[kn.band], mask[kn.sil] = 150, 0
	Image.fromarray(mask).save(os.path.join(out, "gabarit_masque.png"))

	rest, inspect = visibility(kn, view, "repos", False), visibility(kn, view, "inspect", True)
	f, small = ImageFont.truetype(FONT, 34), ImageFont.truetype(FONT, 26)
	img = np.full((H, W, 3), 255, np.uint8)
	img[kn.band] = (150, 150, 150)
	for name in ("Blade", "Frame", "Handle"):
		img[kn.sil_of[name]] = COLORS[name]
	yy, xx = np.mgrid[0:H, 0:W]
	arm = np.nan_to_num(np.fmax(rest, inspect), nan=1.0) < 0.35
	img[kn.sil & arm & ((xx + yy) % 22 < 5)] = (190, 60, 50)
	fil = edge_line(kn)
	img[fil & ((xx - yy) % 14 < 5)] = (60, 100, 170)
	for name in ("Blade", "Handle", "Frame"):
		a = kn.sil_of[name]
		img[a & ~ndimage.binary_erosion(a, iterations=3)] = (40, 40, 45)
	im = Image.fromarray(img)
	d = ImageDraw.Draw(im)
	for name, text in (("Blade", "LAME"), ("Handle", "MANCHE"), ("Frame", "ANNEAU")):
		ys, xs = np.nonzero(kn.sil_of[name] & (~kn.sil_of["Handle"] | (name == "Handle")))
		x, y = (xs.mean(), ys.mean()) if name != "Frame" else (xs.mean(), ys.min() - 60)
		d.text((x, y), text, fill=(10, 10, 10), font=f, anchor="mm", stroke_width=4, stroke_fill=(255, 255, 255))
	px = kn.s / 225  # pixels de toile pour 1 px d'écran en 1080p (~225 px par unité au repos comme à l'Inspect)
	lines = [
		("Face A au repos (pointe à droite) ; face B à l'Inspect = même dessin en miroir, toujours à l'endroit.", (10, 10, 10)),
		("Rayé rouge : caché par le bras au repos ET pendant l'Inspect (vu en 3e personne et dans les menus).", (190, 60, 50)),
		("Rayé bleu : fil du tranchant, si le skin le garde en acier nu.", (60, 100, 170)),
		("Bande grise : dessus, dessous, bouts et intérieur de l'anneau, dépliés.", (90, 90, 90)),
	]
	for i, (t, c) in enumerate(lines):
		d.text((40, 30 + 34 * i), t, fill=c, font=small)
	x = W - 640
	for i, (n, t) in enumerate(((3, "trait le plus fin lisible (3 px d'écran)"), (12, "plus petit motif lisible (12 px d'écran)"))):
		w = n * px
		d.rectangle((x - w, H - 120 + 50 * i, x, H - 120 + 50 * i + min(w, 40)), fill=(10, 10, 10))
		d.text((x + 14, H - 122 + 50 * i), f"{t} : {w:.0f} px", fill=(10, 10, 10), font=small)
	im.save(os.path.join(out, "gabarit_annote.png"))

	tiles = []
	for label, vis, flip in (("REPOS, face A", rest, False), ("INSPECT, face B (part des images où c'est visible)", inspect, True)):
		t = np.full((H, W, 3), 255, np.uint8)
		q = np.nan_to_num(vis)[..., None]
		t[kn.sil] = (np.array([70, 70, 78]) * (1 - q) + np.array([255, 190, 60]) * q)[kn.sil].astype(np.uint8)
		ti = Image.fromarray(t[:, ::-1] if flip else t)
		ImageDraw.Draw(ti).text((40, 30), label, fill=(10, 10, 10), font=f)
		tiles.append(np.asarray(ti))
	Image.fromarray(np.vstack(tiles)).resize((W // 2, H)).save(os.path.join(out, "gabarit_vue.png"))

	print(f"[gabarit] {kn.s:.0f} px de toile par unité, 1 px d'écran = {px:.1f} px de toile")
	for name, a in kn.sil_of.items():
		ys, xs = np.nonzero(a)
		print(f"  {name:7s} {np.ptp(xs) + 1} x {np.ptp(ys) + 1} px, {a.sum()} px², x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}, bande {kn.half[name] * kn.s:.0f} px")
	print(f"  silhouette {kn.sil.sum()} px² ({100 * kn.sil.mean():.1f} % de l'image), bande {kn.band.sum()} px²")
	for c in kn.cards.values():
		for name, sel in c.piece.items():
			den = np.load(os.path.join(bake, c.name + ".npz"))["den"][sel]
			print(f"  {name:12s} {np.median(den):.0f} texels par unité (médiane)")


if __name__ == "__main__":
	main()
