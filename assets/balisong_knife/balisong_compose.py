# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy"]
# ///
"""Assemble les planches de relecture du balisong (#725, étape 1) à partir des rendus de balisong_boards.py.

Usage : uv run assets/balisong_knife/balisong_compose.py <rendus> <gros_plans_cartes> <dossier_sortie>
<gros_plans_cartes> : dossier --gros-plans de balisong_maps.py (recadrages 2048 avant / après de chaque marquage).
Sorties : planche_balisong_karambit.png, planche_vue_tireur.png, marque_avant_apres.png, pieces.png.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

BG = (150, 150, 154)  # gris neutre derrière les rendus (fond transparent dans Workbench)
INK = (20, 20, 24)
PAD = 16


def font(size):
	"""Cette méthode permet de charger une police lisible (Arial si présente, sinon celle de Pillow)."""
	try:
		return ImageFont.truetype("arial.ttf", size)
	except OSError:
		return ImageFont.load_default(size=size)


def tile(path, width=None, bg=BG):
	"""Cette méthode permet de poser un rendu (transparent) sur le fond gris et de le mettre à la largeur demandée."""
	im = Image.open(path).convert("RGBA")
	base = Image.new("RGBA", im.size, bg + (255,))
	base.alpha_composite(im)
	base = base.convert("RGB")
	return base if width is None else base.resize((width, round(im.height * width / im.width)), Image.LANCZOS)


def labeled_grid(title, rows, col_titles, width, notes=()):
	"""Cette méthode permet d'assembler une grille d'images (lignes nommées, colonnes titrées) sous un titre et des notes."""
	f_title, f_lab = font(34), font(24)
	cols = len(col_titles)
	cell_w = (width - PAD * (cols + 1)) // cols
	cells = [[tile(p, cell_w) if isinstance(p, (str, Path)) else p.resize((cell_w, round(p.height * cell_w / p.width)), Image.LANCZOS) for p in r[1]] for r in rows]
	heights = [max(c.height for c in r) for r in cells]
	top = 60 + 34 * len(notes)
	h = top + 40 + sum(hh + 40 for hh in heights) + PAD
	board = Image.new("RGB", (width, h), (235, 235, 238))
	d = ImageDraw.Draw(board)
	d.text((PAD, 14), title, fill=INK, font=f_title)
	for i, n in enumerate(notes):
		d.text((PAD, 60 + 34 * i), n, fill=INK, font=f_lab)
	for j, t in enumerate(col_titles):
		d.text((PAD + j * (cell_w + PAD), top + 4), t, fill=INK, font=f_lab)
	y = top + 40
	for (name, _), r, hh in zip(rows, cells, heights):
		d.text((PAD, y + 4), name, fill=INK, font=f_lab)
		y += 36
		for j, c in enumerate(r):
			board.paste(c, (PAD + j * (cell_w + PAD), y))
		y += hh + 4
	return board


def stretched(paths, c):
	"""Cette méthode permet de rendre un canal de plusieurs recadrages avec le même étirement de contraste (écarts visibles)."""
	arrs = [np.asarray(Image.open(p).convert("RGB"))[..., c].astype(np.float32) for p in paths]
	lo, hi = np.percentile(np.concatenate([a.ravel() for a in arrs]), [1, 99])
	return [Image.fromarray(np.clip((a - lo) / max(hi - lo, 1e-6) * 255, 0, 255).astype(np.uint8), "L").convert("RGB") for a in arrs]


def lay(im):
	"""Cette méthode permet de coucher une image haute et étroite (bande de texte) pour qu'elle tienne en largeur."""
	return im.rotate(90, expand=True) if im.height > 1.5 * im.width else im


def read_measures(path):
	"""Cette méthode permet de lire les mesures de la vue du tireur écrites par balisong_boards.py."""
	out = {}
	for line in Path(path).read_text(encoding="utf-8").splitlines():
		tag, *kv = line.split()
		out[tag] = {k: float(v) for k, v in (x.split("=") for x in kv)}
	return out


def zoom(path, box=(900, 560, 1920, 1080)):
	"""Cette méthode permet de recadrer le quart bas droit de la vue du tireur (là où se tient le couteau)."""
	return tile(path).crop(box)


SECTION_COLORS = {"Blade": (230, 110, 40), "BiteHandle": (60, 170, 60), "SafeHandle": (70, 120, 240), "Latch": (200, 170, 20)}


def draw_sections(path, width):
	"""Cette méthode permet de dessiner les coupes de la position fermée (une case par coupe, grille de 5 mm, x vers la
	droite, dos vers le haut) et de les mettre bout à bout sous une légende."""
	cuts = json.loads(Path(path).read_text(encoding="utf-8"))
	s, half = 20, 20  # 20 px par mm, cases de 40 mm
	cells = []
	for cut in cuts:
		im = Image.new("RGB", (2 * half * s, 2 * half * s), (248, 248, 248))
		d = ImageDraw.Draw(im)
		for k in range(-half, half + 1, 5):
			c = (half + k) * s
			d.line([(c, 0), (c, 2 * half * s)], fill=(222, 222, 222), width=2)
			d.line([(0, c), (2 * half * s, c)], fill=(222, 222, 222), width=2)
		for name, segs in cut["segs"].items():
			for a, b in segs:
				d.line([((a[0] + half) * s, (half - a[1]) * s), ((b[0] + half) * s, (half - b[1]) * s)], fill=SECTION_COLORS[name], width=5)
		d.text((14, 10), f"y = {cut['y_mm']:.0f} mm", fill=INK, font=font(52))
		cells.append(im)
	cw = (width - PAD * (len(cells) + 1)) // len(cells)
	out = Image.new("RGB", (width, cw + 80), (235, 235, 238))
	ImageDraw.Draw(out).text((PAD, 14), "Coupes de la position fermée (du talon vers la pointe, grille 5 mm) : lame (orange) dans les canaux des deux manches", fill=INK, font=font(26))
	for i, im in enumerate(cells):
		out.paste(im.resize((cw, cw), Image.LANCZOS), (PAD + i * (cw + PAD), 64))
	return out


def stack(top, bottom):
	"""Cette méthode permet de poser une image sous une autre (même largeur)."""
	out = Image.new("RGB", (top.width, top.height + bottom.height), (235, 235, 238))
	out.paste(top, (0, 0))
	out.paste(bottom, (0, top.height))
	return out


def main():
	"""Cette méthode permet d'écrire les quatre planches de l'étape 1."""
	r, crops, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
	out.mkdir(parents=True, exist_ok=True)

	rows = [(name, [r / f"comp_{key}_BAL.png", r / f"comp_{key}_KAR.png"]) for name, key in (
		("Profil gauche (même échelle orthographique, 9,8 po de large)", "profil_gauche"),
		("Profil droit", "profil_droit"),
		("3/4 avant (même distance et focale)", "trois_quarts"),
		("Dessus", "dessus"),
	)]
	rows.append(("Gros plan du haut du manche (3,2 po de large, netteté des cartes 1024)", [r / "comp_manche_BAL.png", r / "comp_manche_KAR.png"]))
	labeled_grid(
		"Balisong NOX ouvert (227 mm, 6 698 tri) et karambit en jeu (176 mm, 33 049 tri) - Workbench, couleur de base seule",
		rows, ["Balisong (cartes 1024, marquages effacés)", "Karambit CGTrader (cartes 1024 publiées)"], 2000,
	).save(out / "planche_balisong_karambit.png")

	m = read_measures(r / "tireur_mesures.txt")
	b, k = m["BAL"], m["KAR"]
	notes = [
		f"Lame hors du poing (taille réelle) : balisong {b['lame_hors_poing_mm']:.1f} mm pour {b['manche_mm']:.1f} mm de manche (rapport {b['lame_hors_poing_mm'] / b['manche_mm']:.2f}) ; "
		f"karambit {k['lame_hors_poing_mm']:.1f} mm (corde, lame courbe) pour {k['manche_mm']:.1f} mm (rapport {k['lame_hors_poing_mm'] / k['manche_mm']:.2f}).",
		f"À l'écran (1920 x 1080) : avant du poing -> pointe {b['px_pointe_avant_poing']:.0f} px contre {k['px_pointe_avant_poing']:.0f} px ; "
		f"surface de lame visible {b['px_lame_visible']:.0f} px contre {k['px_lame_visible']:.0f} px (x{b['px_lame_visible'] / k['px_lame_visible']:.2f}).",
		"Poing approximatif : boîte 4 x 1,6 x 1,3 po (x1,3 avec le couteau), avant du poing sur l'avant du manche, centre du poing à x 0,45 / y -0,6 de l'écran, 3 studs.",
	]
	tags = ["BAL", "KAR"]
	titles = ["Balisong (ouvert, manches serrés)", "Karambit en jeu (même pose)"]
	if "OTF" in m:
		o = m["OTF"]
		tags.append("OTF")
		titles.append("OTF rejeté #722 (même pose, sans ses cartes)")
		notes.insert(2, f"OTF rejeté, même mesure : {o['lame_hors_poing_mm']:.1f} mm de lame pour {o['manche_mm']:.1f} mm de manche (rapport {o['lame_hors_poing_mm'] / o['manche_mm']:.2f}), "
			f"{o['px_pointe_avant_poing']:.0f} px avant du poing -> pointe, {o['px_lame_visible']:.0f} px de lame visibles.")
	labeled_grid(
		"Vue du tireur, approximation Blender : FOV vertical 90°, 16:9, couteau x1,3, même pose pour tous",
		[
			("Image entière", [r / f"tireur_{t}.png" for t in tags]),
			("Quart bas droit agrandi", [zoom(r / f"tireur_{t}.png") for t in tags]),
			("Masque : lame visible en rouge", [zoom(r / f"tireur_{t}_masque.png") for t in tags]),
		],
		titles, 2400, notes,
	).save(out / "planche_vue_tireur.png")

	mark_rows = []
	labels = {
		"stal_440": "« СТАЛЬ 440 » (talon, face gauche)",
		"noks_logo": "Chauve-souris + « НОКС » (talon, face droite)",
		"signature": "Signature « A.Biryukov design » (plat, face gauche)",
		"balisong": "« БАЛИСОНГ » (plat, face droite)",
	}
	for name, label in labels.items():
		for kind, suffix in (("3D de face", ""), ("3D en biais", "_biais")):
			mark_rows.append((f"{label} : {kind}", [tile(r / f"marque_{name}_{t}{suffix}.png", 1000) for t in ("avant", "apres")]))
		pa, pb = crops / f"{name}_orm_avant.png", crops / f"{name}_orm_apres.png"
		ca, cb = (Image.open(crops / f"{name}_color_{t}.png").convert("RGB") for t in ("avant", "apres"))
		ma, mb = stretched([pa, pb], 2)
		ga, gb = stretched([pa, pb], 1)
		for kind, pair in (("couleur 2048", [ca, cb]), ("métal 2048 (contraste étiré)", [ma, mb]), ("rugosité 2048 (contraste étiré)", [ga, gb])):
			mark_rows.append((f"{label} : {kind}", [lay(p) for p in pair]))
	labeled_grid(
		"Marquages de la lame : avant / après (revêtement voisin recopié, niveau recalé ; la normal map n'a pas de gravure)",
		mark_rows, ["Avant", "Après"], 1400,
	).save(out / "marque_avant_apres.png")

	board = labeled_grid(
		"Pièces : Blade (orange), SafeHandle (bleu, côté dos), BiteHandle (vert, côté fil), Latch (jaune) ; axes en magenta",
		[
			("Vue éclatée : texture et couleurs de pièce", [r / "pieces_eclate_profil.png", r / "pieces_eclate_couleurs.png"]),
			("Ouvert (0°, position de jeu) : profil et 3/4", [r / "pieces_ouvert_profil.png", r / "pieces_ouvert_34.png"]),
			("Mi-course (manches à 90°) : profil et 3/4", [r / "pieces_mi_profil.png", r / "pieces_mi_34.png"]),
			("Fermé (180°) : profil et 3/4", [r / "pieces_ferme_profil.png", r / "pieces_ferme_34.png"]),
			("Transparence : ouvert et fermé", [r / "pieces_ouvert_xray.png", r / "pieces_ferme_xray.png"]),
			("Variante rejetée, axes sur les zen pins : mi-course (manches croisés) et fermé (pointe qui dépasse de 7 mm)", [r / "rejete_mi_profil.png", r / "rejete_ferme_profil.png"]),
		],
		["", ""], 2000,
		["Axes (magenta) = vis de pivot Torx peintes en haut des plaquettes ; cyan = zen pins modélisés (butées des manches, tournent avec eux).",
		 "BiteHandle +180° autour de +X (passe par le côté du fil), SafeHandle -180° (par le dos) ; le loquet tourne avec BiteHandle.",
		 "Aucune face croisée de 0 à 165° (contrôle tous les 15°) ; fermé : pointe couverte de 12 mm, lame logée dans les canaux (coupes en bas)."],
	)
	stack(board, draw_sections(r / "coupes_ferme.json", board.width)).save(out / "pieces.png")
	print("planches écrites dans", out)


main()
