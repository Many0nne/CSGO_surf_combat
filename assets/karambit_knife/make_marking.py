# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Marquages du plat de la lame (#695, R8), dessinés hors de Blender (pas de police dans Blender) : texte jaune pâle,
emblème vague blanc et repère gravé vertical, à la place, à la taille et aux couleurs de ceux de la réf. de profil du
karambit de CS:GO, mais à nous (ni nom ni logo de la marque d'origine).

Usage : uv run assets/karambit_knife/make_marking.py   -> assets/karambit_knife/marking.png (900 px par pouce, centre = (0, 0))
"""

import os

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONT = "C:/Windows/Fonts/bahnschrift.ttf"
TEXT = "SURF"  # choix de l'utilisateur (22/12/2026), à la place de « BRISANT »
S = 900  # pixels par pouce


def main():
	"""Cette méthode permet de dessiner et d'écrire marking.png : texte centré à l'origine, emblème vers la garde, repère
	vertical au-delà (vue de profil : la pointe à gauche, la garde à droite)."""
	W, H = int(1.6 * S), int(0.6 * S)
	img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
	d = ImageDraw.Draw(img)
	cx, cy = W // 2, H // 2
	d.text((cx, cy), TEXT, font=ImageFont.truetype(FONT, int(0.13 * S)), fill=(222, 214, 140, 255), anchor="mm")
	ex, r = cx + int(0.42 * S), int(0.09 * S)
	white = (235, 235, 235, 255)
	d.arc((ex - r, cy - r, ex + r, cy + r), 200, 520, fill=white, width=max(2, S // 90))
	d.arc((ex - r // 2, cy - r // 2 + r // 3, ex + r // 2, cy + r // 2 + r // 3), 180, 360, fill=white, width=max(2, S // 110))
	d.polygon([(ex - int(1.4 * r), cy + r), (ex + int(1.4 * r), cy + r), (ex + r, cy + int(0.7 * r))], fill=white)
	tag = Image.new("RGBA", (int(0.2 * S), int(0.1 * S)), (0, 0, 0, 0))
	ImageDraw.Draw(tag).text((tag.width // 2, tag.height // 2), "K1", font=ImageFont.truetype(FONT, int(0.07 * S)), fill=(170, 165, 158, 255), anchor="mm")
	img.alpha_composite(tag.rotate(90, expand=True), (cx + int(0.66 * S), cy - int(0.2 * S)))
	out = os.path.join(HERE, "marking.png")
	img.save(out)
	print(out)


if __name__ == "__main__":
	main()
