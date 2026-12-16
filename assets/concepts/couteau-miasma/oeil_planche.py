# /// script
# dependencies = ["pillow"]
# ///
# Cette méthode permet d'assembler la planche des candidats (référence recadrée, puis chaque lettre de face, et en
# seconde ligne en 3/4) lorsqu'on compare les yeux au même cadrage : `oeil_planche.py <sortie> <lettres>`.
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

RACINE = Path(__file__).parent
C = RACINE / "controle"
sortie, lettres = Path(sys.argv[1]), sys.argv[2].split(",")
T = 360
try:
    police = ImageFont.truetype("arial.ttf", 28)
except OSError:
    police = ImageFont.load_default()


# Cette méthode permet de charger une image à la taille de case et d'y écrire son étiquette.
def case(chemin, etiquette):
    if chemin.exists():
        im = Image.open(chemin).convert("RGB").resize((T, T), Image.LANCZOS)
    else:
        im = Image.new("RGB", (T, T), (30, 30, 30))
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, 14 + 17 * len(etiquette), 38), fill=(0, 0, 0))
    d.text((7, 4), etiquette, fill=(255, 230, 0), font=police)
    return im


ref = case(C / "oeil0_reference_x4.png", "REF")
lignes = [[ref] + [case(C / f"oeil1_{l}_face.png", f"{l} face") for l in lettres],
          [ref] + [case(C / f"oeil1_{l}_34.png", f"{l} 3/4") for l in lettres]]
planche = Image.new("RGB", (T * len(lignes[0]), T * 2), (0, 0, 0))
for j, ligne in enumerate(lignes):
    for i, im in enumerate(ligne):
        planche.paste(im, (i * T, j * T))
planche.save(sortie)
print(sortie, planche.size)
