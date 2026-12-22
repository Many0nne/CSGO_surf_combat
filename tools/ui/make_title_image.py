# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Génère l'image du titre « SURF FFA » du lobby (#802) : Roblox ne dessine pas un texte au-delà d'environ 100 px (la
UIScale qui l'agrandit étire une image de 100 px, d'où le flou), le titre de 243 px est donc une image.

Oswald 700 (le fichier de Roblox Studio, même dessin que la police du jeu), blanc sur fond transparent, rendu 3 fois plus
grand que la maquette 1080p (net jusqu'à l'échelle 3, 4K comprise). Les deux mots sont empilés dans une seule image
(Roblox réduit une image à 1024 px de côté) ; LobbyScreen en montre chacun par ImageRectOffset / ImageRectSize.
Taille de la police (164 px) et place de chaque lettre relevées sur une capture du TextLabel d'avant (largeurs des
lettres et hauteur identiques au pixel ; Pillow sans raqm n'applique pas le crénage d'Oswald, d'où une lettre à la fois).

Usage : uv run tools/ui/make_title_image.py <fichier .png de sortie> [police Oswald-Bold.ttf]
Écrit l'image puis les cotes à recopier dans LobbyScreen.luau (TITLE_WORDS). Publier en Decal (docs/assets.md).
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFont

EM = 164  # taille de police (px CSS) qui redonne le dessin du TextLabel d'avant
SCALE = 3  # suréchantillonnage de l'image par rapport à la maquette 1080p
GAP = 4  # écart entre les deux mots empilés (px de maquette)
# Relevé de la capture d'avant (1080p) : bord gauche de l'encre de chaque lettre (à mi-opacité) et haut des lettres,
# dans le repère de la ligne du titre (900 x 151, bord gauche à x 954, haut à y 605)
ROW_LEFT, ROW_TOP = 954, 605
WORDS = [
    [("S", 1243), ("U", 1329), ("R", 1427), ("F", 1524)],
    [("F", 1637), ("F", 1708), ("A", 1768)],
]
INK_TOP = 620
MARGIN = 20  # marge du dessin de travail (px de maquette)


# Cette méthode permet de trouver la police Oswald Bold de Roblox Studio lorsque aucun chemin n'est donné.
def default_font() -> str:
    pattern = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Roblox", "Versions", "*", "content", "fonts", "Oswald-Bold.ttf")
    found = sorted(glob.glob(pattern))
    if not found:
        sys.exit("Oswald-Bold.ttf introuvable : passer son chemin en second argument")
    return found[-1]


# Cette méthode permet de donner la boîte d'encre à mi-opacité (comme la mesure de la capture) d'un masque.
def ink_box(mask: Image.Image) -> tuple[int, int, int, int]:
    box = mask.point(lambda v: 255 if v > 127 else 0).getbbox()
    assert box, "rien de dessiné"
    return box


# Cette méthode permet de dessiner une ligne de lettres, chacune à son bord gauche relevé, lorsque un mot est rendu ;
# renvoie le masque (repère de la ligne du titre décalé de MARGIN, à l'échelle SCALE).
def draw_word(font: ImageFont.FreeTypeFont, letters: list[tuple[str, int]]) -> Image.Image:
    width = (900 + 2 * MARGIN) * SCALE
    height = 400 * SCALE  # assez haut pour la lettre dessinée depuis y 0 (encre de 61 à 197 px)
    word = Image.new("L", (width, height), 0)
    for char, left in letters:
        probe = Image.new("L", (int(font.getlength(char)) + 4 * MARGIN * SCALE, height), 0)
        ImageDraw.Draw(probe).text((MARGIN * SCALE, 0), char, font=font, fill=255)
        bearing = ink_box(probe)[0] - MARGIN * SCALE
        target = (left - ROW_LEFT + MARGIN) * SCALE
        layer = Image.new("L", (width, height), 0)
        ImageDraw.Draw(layer).text((target - bearing, 0), char, font=font, fill=255)
        word = ImageChops.lighter(word, layer)
    return word


def main() -> None:
    out = sys.argv[1]
    font = ImageFont.truetype(sys.argv[2] if len(sys.argv) > 2 else default_font(), EM * SCALE)
    masks = [draw_word(font, letters) for letters in WORDS]
    # Même ligne de base pour les deux mots : décalage vertical commun, haut d'encre de la ligne sur INK_TOP
    line_top = min(ink_box(m)[1] for m in masks)
    shift = (INK_TOP - ROW_TOP + MARGIN) * SCALE - line_top
    pieces = []
    for mask in masks:
        full = mask.getbbox()
        assert full
        left = full[0] // SCALE * SCALE
        top = (full[1] + shift) // SCALE * SCALE
        right = -(-full[2] // SCALE) * SCALE
        bottom = -(-(full[3] + shift) // SCALE) * SCALE
        crop = mask.crop((left, top - shift, right, bottom - shift))
        pieces.append((crop, left // SCALE - MARGIN, top // SCALE - MARGIN))
    width = max(p[0].width for p in pieces)
    height = sum(p[0].height for p in pieces) + GAP * SCALE * (len(pieces) - 1)
    assert width <= 1024 and height <= 1024, f"image trop grande pour Roblox : {width} x {height}"
    atlas = Image.new("RGBA", (width, height), (255, 255, 255, 0))
    y = 0
    print("local TITLE_WORDS = {")
    for (crop, x, top), letters in zip(pieces, WORDS):
        white = Image.new("RGBA", crop.size, (255, 255, 255, 255))
        white.putalpha(crop)
        atlas.paste(white, (0, y))
        name = "".join(c for c, _ in letters)
        print(
            f"\t{{ rect = Vector2.new(0, {y}), rectSize = Vector2.new({crop.width}, {crop.height}), "
            f"position = Vector2.new({x}, {top}), size = Vector2.new({crop.width // SCALE}, {crop.height // SCALE}) }}, -- {name}"
        )
        y += crop.height + GAP * SCALE
    print("}")
    atlas.save(out)
    print(f"{out} : {width} x {height}")


if __name__ == "__main__":
    main()
