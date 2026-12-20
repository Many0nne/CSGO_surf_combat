# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "uharfbuzz", "fonttools"]
# ///
"""Génère la police bitmap des gros titres Podium (#803) : Roblox ne dessine pas un texte au-delà d'environ 100 px (la
UIScale « PodiumGrow » étire alors une image de 100 px, d'où le flou). `UIKit.podiumTitle` pose au-delà une lettre par
ImageLabel, découpée dans ces planches par ImageRectOffset / ImageRectSize.

Oswald 700 (le fichier de Roblox Studio, même dessin que la police du jeu), blanc sur fond transparent, rendu à EM px par
em : 2 fois le plus gros titre de la maquette 1080p (156 px CSS), net jusqu'à l'échelle 2 (4K). Roblox réduit une image
à 1024 px de côté : les lettres sont réparties sur plusieurs planches de 1024 x 1024.

Avance de chaque lettre et crénage par paire relevés par HarfBuzz (le crénage GPOS d'Oswald, que Roblox applique et que
Pillow ignore) : en unités d'em, recopiés dans src/client/ui/PodiumGlyphs.luau avec la place de chaque lettre.

Usage : uv run tools/ui/make_glyph_sheet.py <dossier de sortie> [police Oswald-Bold.ttf]
Écrit glyphs-N.png et PodiumGlyphs.luau (à copier dans src/client/ui/, ids des planches publiées à reporter dans SHEETS).
Publier chaque planche en Decal (docs/assets.md), puis prendre l'id de l'image contenue.
"""
import glob
import os
import sys

import uharfbuzz as hb
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

EM = 312  # px de planche par em
PAGE = 1024  # côté d'une planche (Roblox réduit au-delà)
PAD = 3  # bord transparent autour de chaque lettre, dans son rectangle (fondu net au filtrage bilinéaire)
GAP = 2  # écart transparent de plus entre deux rectangles
# Taille d'un em pour un TextSize de 1, relevée dans Studio (#803) : avances de GetTextBoundsAsync à TextSize 50, 73 et
# 100 (« H », « I », « O », « AV » x 50), constantes à 0,05 % près. Ni 1 / (ascendante - descendante) (0,675) ni 1 / 1,45.
EM_PER_SIZE = 0.6805
# Capitales, chiffres, accents du français et ponctuation des titres (noms de skins, maps, joueurs en capitales)
CHARS = (
	"ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	"0123456789"
	"ÀÂÄÇÉÈÊËÎÏÔÖÙÛÜŸŒÆ"
	"'’-–.,:;!?&/()#+%_·…«»\"$*@"
)
SPACES = " \u00a0"  # sans encre : seulement une avance (U+202F absent d'Oswald : repli sur le texte)


# Cette méthode permet de trouver la police Oswald Bold de Roblox Studio lorsque aucun chemin n'est donné.
def default_font() -> str:
	pattern = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Roblox", "Versions", "*", "content", "fonts", "Oswald-Bold.ttf")
	found = sorted(glob.glob(pattern))
	if not found:
		sys.exit("Oswald-Bold.ttf introuvable : passer son chemin en second argument")
	return found[-1]


# Cette méthode permet de donner l'avance (unités de police) de chaque lettre d'un texte mis en forme par HarfBuzz.
def shape(hb_font: hb.Font, text: str) -> list[int]:
	buf = hb.Buffer()
	buf.add_str(text)
	buf.guess_segment_properties()
	hb.shape(hb_font, buf, {"kern": True, "liga": False})
	return [p.x_advance for p in buf.glyph_positions]


# Cette méthode permet de dessiner une lettre et de renvoyer son masque recadré sur l'encre (bord PAD compris) et la
# place de ce recadrage par rapport à l'origine de la lettre (point de départ sur la ligne de base), en px de planche.
def render(font: ImageFont.FreeTypeFont, char: str) -> tuple[Image.Image, int, int]:
	size = EM * 3
	origin = (EM, 2 * EM)
	canvas = Image.new("L", (size, size), 0)
	ImageDraw.Draw(canvas).text(origin, char, font=font, fill=255, anchor="ls")
	box = canvas.getbbox()
	assert box, f"rien de dessiné pour {char!r}"
	left, top, right, bottom = box[0] - PAD, box[1] - PAD, box[2] + PAD, box[3] + PAD
	return canvas.crop((left, top, right, bottom)), left - origin[0], top - origin[1]


# Cette méthode permet de ranger les rectangles en étagères sur des planches PAGE x PAGE (les plus hauts d'abord) ;
# renvoie pour chaque lettre (planche, x, y).
def pack(sizes: dict[str, tuple[int, int]]) -> dict[str, tuple[int, int, int]]:
	order = sorted(sizes, key=lambda c: (-sizes[c][1], -sizes[c][0]))
	places: dict[str, tuple[int, int, int]] = {}
	page, x, y, shelf = 0, 0, 0, 0
	for char in order:
		w, h = sizes[char]
		if x + w > PAGE:
			x, y, shelf = 0, y + shelf + GAP, 0
		if y + h > PAGE:
			page, x, y, shelf = page + 1, 0, 0, 0
		places[char] = (page, x, y)
		x += w + GAP
		shelf = max(shelf, h)
	return places


# Cette méthode permet d'écrire un nombre d'em en Luau, arrondi au millième de px de planche.
def num(value: float) -> str:
	text = f"{value:.5f}".rstrip("0").rstrip(".")
	return "0" if text in ("-0", "") else text


def main() -> None:
	out = sys.argv[1]
	path = sys.argv[2] if len(sys.argv) > 2 else default_font()
	os.makedirs(out, exist_ok=True)
	tt = TTFont(path)
	upem = tt["head"].unitsPerEm
	cmap = tt.getBestCmap()
	missing = [c for c in CHARS + SPACES if ord(c) not in cmap]
	assert not missing, f"absents d'Oswald : {missing}"
	blob = hb.Blob.from_file_path(path)
	hb_font = hb.Font(hb.Face(blob))
	font = ImageFont.truetype(path, EM)

	advances = {c: shape(hb_font, c)[0] for c in CHARS + SPACES}
	kerning: dict[str, int] = {}
	for a in CHARS + SPACES:
		for b in CHARS + SPACES:
			delta = shape(hb_font, a + b)[0] - advances[a]
			if delta != 0:
				kerning[a + b] = delta

	crops = {c: render(font, c) for c in CHARS}
	places = pack({c: crops[c][0].size for c in CHARS})
	pages = max(p[0] for p in places.values()) + 1
	sheets = [Image.new("RGBA", (PAGE, PAGE), (255, 255, 255, 0)) for _ in range(pages)]
	for char, (page, x, y) in places.items():
		mask = crops[char][0]
		white = Image.new("RGBA", mask.size, (255, 255, 255, 255))
		white.putalpha(mask)
		sheets[page].paste(white, (x, y))
	for i, sheet in enumerate(sheets):
		sheet.save(os.path.join(out, f"glyphs-{i + 1}.png"), optimize=True)

	hhea = tt["hhea"]
	lines = [
		"-- stylua: ignore",
		"-- Police bitmap des gros titres Podium (#803), générée par tools/ui/make_glyph_sheet.py : ne pas modifier à la main.",
		"-- Oswald 700 rendu à `em` px par em sur des planches de `page` px ; cotes en em (avance, crénage, place de chaque",
		"-- rectangle par rapport à l'origine de la lettre sur la ligne de base), rectangles en px de planche.",
		"return {",
		f"\tem = {EM},",
		f"\tpage = {PAGE},",
		f"\temPerSize = {EM_PER_SIZE}, -- em pour un TextSize de 1, relevé dans Studio",
		f"\tascender = {num(hhea.ascent / upem)},",
		f"\tdescender = {num(hhea.descent / upem)},",
		"\t-- Ids des images (pas des Decals) des planches publiées, dans l'ordre de glyphs-N.png",
		"\tsheets = {",
	]
	lines += [f'\t\t"rbxassetid://0", -- glyphs-{i + 1}.png' for i in range(pages)]
	lines += ["\t},", "\tglyphs = {"]

	# Cette méthode permet d'échapper une lettre en clé de table Luau lorsque le module est écrit.
	def key(char: str) -> str:
		return '"' + char.replace("\\", "\\\\").replace('"', '\\"') + '"'

	for char in CHARS:
		page, x, y = places[char]
		mask, dx, dy = crops[char]
		lines.append(
			f"\t\t[{key(char)}] = {{ sheet = {page + 1}, x = {x}, y = {y}, w = {mask.width}, h = {mask.height}, "
			f"left = {num(dx / EM)}, top = {num(dy / EM)}, advance = {num(advances[char] / upem)} }},"
		)
	for char in SPACES:
		lines.append(f"\t\t[{key(char)}] = {{ advance = {num(advances[char] / upem)} }},")
	lines += ["\t},", "\tkerning = {"]
	for pair in sorted(kerning):
		lines.append(f"\t\t[{key(pair)}] = {num(kerning[pair] / upem)},")
	lines += ["\t},", "}", ""]
	with open(os.path.join(out, "PodiumGlyphs.luau"), "w", encoding="utf-8", newline="\n") as fh:
		fh.write("\n".join(lines))
	print(f"{len(CHARS)} lettres sur {pages} planche(s) de {PAGE} px, {len(kerning)} paires crénées, upem {upem}")
	print(f"ascender {hhea.ascent}, descender {hhea.descent}, lineGap {hhea.lineGap}")


if __name__ == "__main__":
	main()
