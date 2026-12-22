# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy", "numba"]
# ///
"""Gabarit d'illustration du karambit (#827) : la lame et l'anneau, à donner à un modèle d'image. Le manche n'y est pas.

`uv run assets/karambit_knife/skins/gabarit.py <cuisson> <vue.npz> <dossier>` écrit (2520 x 1080) :
- `gabarit_masque.png` : lame et anneau en noir (faces), bande grise autour (dessus, dessous, bouts et intérieur de
  l'anneau dépliés, `common.Knife.band`), blanc ailleurs. Sans texte : la seule image à joindre au modèle ;
- `gabarit_annote.png` : tranchant, zones cachées au repos par le bras et par la garde, boîte de la zone de lame visible au
  repos, taille minimale d'un détail (pour nous).
<vue.npz> : mesure de view_1p.py, faite sur le .glb de build_skin_model.py. Affiche aussi les mesures utiles au brief.
"""

import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

W, H = common.W, common.H
COLORS = {"Blade": (205, 208, 214), "Frame": (178, 205, 184)}
LABELS = {"Blade": "LAME", "Frame": "ANNEAU"}
FONT = "C:/Windows/Fonts/bahnschrift.ttf"
FIL = 0.045  # fil repoli en acier nu le long du tranchant, si le skin le garde (unités, comme la M9)
SCREEN = 225  # pixels d'écran par unité en 1080p, au repos comme à l'Inspect (médianes de view_1p.py : 219 et 245)


def visibility(kn, view, key, face_b):
	"""Cette méthode permet de projeter sur la toile la part d'images où chaque point d'une face est vu (0 à 1), pièce par
	pièce ; NaN hors de la lame et de l'anneau."""
	x_out = view["normals"][:, 0]
	side = (x_out > 0.5) if face_b else (x_out < -0.5)
	num, den = np.zeros((H, W)), np.zeros((H, W))
	for i, name in enumerate(view["pieces"]):
		if name not in kn.frame:
			continue
		sel = side & (view["piece"] == i)
		p = view["points"][sel]
		u, v = kn.to_canvas(str(name), -p[:, 2], p[:, 1])  # .glb : y dos, -z pointe
		iu, iv = u.astype(int).clip(0, W - 1), v.astype(int).clip(0, H - 1)
		np.add.at(num, (iv, iu), (view[key][:, sel] > 0).mean(0)), np.add.at(den, (iv, iu), 1.0)
	num, den = ndimage.gaussian_filter(num, 9), ndimage.gaussian_filter(den, 9)
	return np.where(kn.sil, num / np.maximum(den, 1e-9), np.nan)


def edge_line(kn):
	"""Cette méthode permet d'obtenir la bande du fil : le bord creux (haut) de la lame."""
	blade, wide = kn.sil_of["Blade"], FIL * kn.frame["Blade"][2]
	cols = np.nonzero(blade.any(0))[0]
	first = blade[:, cols].argmax(0)
	heel = first[: len(cols) // 5].argmin()  # coin haut du talon : le fil part de là, pas du bout de la lame
	line = np.ones((H, W), bool)
	line[first[heel:], cols[heel:]] = False
	return blade & (ndimage.distance_transform_edt(line) < wide)


def box(mask):
	"""Cette méthode permet de lire la boîte englobante d'un masque : x0, y0, x1, y1 (pixels de toile)."""
	ys, xs = np.nonzero(mask)
	return int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())


def main():
	"""Cette méthode permet d'écrire le masque et le gabarit annoté, et d'afficher les mesures."""
	bake, view_path, out = sys.argv[1:4]
	os.makedirs(out, exist_ok=True)
	kn, view = common.Knife(bake), np.load(view_path)
	mask = np.full((H, W), 255, np.uint8)
	mask[kn.band], mask[kn.sil] = 150, 0
	Image.fromarray(mask).save(os.path.join(out, "gabarit_masque.png"))

	rest, bare, inspect = (np.nan_to_num(visibility(kn, view, k, b)) for k, b in (("repos", 0), ("repos_nu", 0), ("inspect", 1)))
	blade = kn.sil_of["Blade"]
	guard = kn.sil & (bare < 0.5)  # caché même sans le bras : la garde ou le manche passe devant
	arm = kn.sil & (rest < 0.5) & ~guard
	shown = blade & (rest >= 0.5)
	lab, _ = ndimage.label(shown)
	shown = lab == np.bincount(lab[shown]).argmax()  # la zone principale, sans les miettes de bord
	x0, y0, x1, y1 = box(shown)

	yy, xx = np.mgrid[0:H, 0:W]
	img = np.full((H, W, 3), 255, np.uint8)
	img[kn.band] = (150, 150, 150)
	for name, color in COLORS.items():
		img[kn.sil_of[name]] = color
	img[arm & ((xx + yy) % 24 < 6)] = (190, 60, 50)
	img[guard & ((xx + yy) % 24 < 6)] = (225, 140, 30)
	img[edge_line(kn) & ((xx - yy) % 16 < 5)] = (60, 100, 170)
	img[kn.sil & ~ndimage.binary_erosion(kn.sil, iterations=3)] = (40, 40, 45)
	im = Image.fromarray(img)
	d = ImageDraw.Draw(im)
	f, small = ImageFont.truetype(FONT, 34), ImageFont.truetype(FONT, 25)
	d.rectangle((x0, y0, x1, y1), outline=(20, 130, 60), width=4)
	d.text((x0 + 12, y0 + 8), f"VISIBLE AU REPOS : x {x0}-{x1}, y {y0}-{y1}", fill=(20, 130, 60), font=small)
	for name in COLORS:
		ys, xs = np.nonzero(kn.sil_of[name])
		at = (xs.mean(), ys.mean())
		d.text(at, LABELS[name], fill=(10, 10, 10), font=f, anchor="mm", stroke_width=4, stroke_fill=(255, 255, 255))
	lines = [
		("Pointe à droite, creux en haut : sens du repos (face A). Inspect (face B) : même dessin en miroir.", (10, 10, 10)),
		("Rayé rouge : caché par le bras au repos.", (190, 60, 50)),
		("Rayé orange : caché par la garde ou le manche.", (205, 120, 20)),
		("Rayé bleu : fil du tranchant, si le skin le garde en acier nu.", (60, 100, 170)),
		("Bande grise : tranches et intérieur de l'anneau, dépliés.", (90, 90, 90)),
	]
	px = {n: kn.frame[n][2] / SCREEN for n in COLORS}
	lines.append((f"Trait lisible (3 px d'écran) : lame {3 * px['Blade']:.0f} px, anneau {3 * px['Frame']:.0f} px.", (10, 10, 10)))
	lines.append((f"Motif lisible (12 px d'écran) : lame {12 * px['Blade']:.0f} px, anneau {12 * px['Frame']:.0f} px.", (10, 10, 10)))
	for i, (t, c) in enumerate(lines):
		d.text((640, 112 + 29 * i), t, fill=c, font=small)  # dans le creux de la lame
	im.save(os.path.join(out, "gabarit_annote.png"))

	print(f"[gabarit] écart lame-anneau {kn.gap:.0f} px, dessin {100 * kn.sil.mean():.1f} % de l'image, bande {100 * kn.band.mean():.1f} %")
	den = np.concatenate([np.load(os.path.join(bake, c.name + ".npz"))["den"][None] for c in kn.cards.values()])[0]
	for name in COLORS:
		a, s = kn.sil_of[name], kn.frame[name][2]
		b, wide = box(a), kn.half[name] * s
		tex = np.median(den[kn.cards["BLADE"].piece[name]])
		print(
			f"  {name:6s} x {b[0]}-{b[2]}, y {b[1]}-{b[3]} ({b[2] - b[0] + 1} x {b[3] - b[1] + 1} px), {a.sum()} px², bande {wide:.0f} px,"
			f" {s:.0f} px de toile et {tex:.0f} texels par unité, trait {3 * px[name]:.0f} px, motif {12 * px[name]:.0f} px"
		)
		print(
			f"         face A au repos : vu {100 * (rest[a] >= 0.5).mean():.0f} %, caché par le bras {100 * arm[a].mean():.0f} %,"
			f" par la garde ou le manche {100 * guard[a].mean():.0f} % ; face B à l'Inspect : vu {100 * inspect[a].mean():.0f} % en moyenne"
		)
	hidden = np.nonzero(((arm | guard) & blade & (kn.dist > 12)).sum(0) > 6)[0]
	safe = int(hidden[hidden < W // 2].max()) + 1
	print(f"  lame visible au repos : x {x0}-{x1}, y {y0}-{y1}, {shown.sum()} px² ; dégagée sur toute sa hauteur à partir de x {safe}")


if __name__ == "__main__":
	main()
