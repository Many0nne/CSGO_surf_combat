# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Chair, étape 6 (#694) : planche de l'œil seul (chair6_oeil.png), zoom ×6 à l'échelle de l'image : image | E1 étape 5 |
# M1 | M2 (pupille au repos), puis M1 avec la pupille au repos et vers le haut à 14° (l'ombre de paupière ne bouge pas).
#   uv run chair6_planches.py oeil
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
OUT = ICI / "controle"
LARG = 2.4  # studs couverts par les gros plans de face
DEMI = 0.45  # demi-côté du cadre de l'œil (studs)
REL = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
S = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
K = 6
T = int(round(2 * DEMI / S * K))
F = ImageFont.truetype("arialbd.ttf", 22)


# Cette méthode permet d'écrire un titre lisible sur une vignette.
def titre(im, t):
    ImageDraw.Draw(im).text((8, 6), t, fill=(255, 235, 0), font=F, stroke_width=2, stroke_fill=(0, 0, 0))
    return im


# Cette méthode permet de recadrer un rendu de face (centré sur le globe) sur l'œil, à la taille de vignette.
def rendu(nom):
    r = Image.open(OUT / f"{nom}.png").convert("RGBA")
    f = Image.new("RGBA", r.size, (12, 12, 14, 255))
    r = Image.alpha_composite(f, r).convert("RGB")
    n = r.width
    h = DEMI / LARG * n
    return r.crop((n / 2 - h, n / 2 - h, n / 2 + h, n / 2 + h)).resize((T, T), Image.LANCZOS)


def oeil():
    cx, cy = REL["centre"]
    h = DEMI / S
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((cx - h, cy - h, cx + h, cy + h)).resize((T, T), Image.LANCZOS)
    l1 = [titre(ref, "image x6"), titre(rendu("chair5_G_E1_face_centre"), "E1 étape 5"),
          titre(rendu("chair6_H_M1_face_centre"), "M1"), titre(rendu("chair6_H_M2_face_centre"), "M2")]
    l2 = [titre(rendu("chair6_H_M1_face_centre"), "M1, pupille au repos"), titre(rendu("chair6_H_M1_face_haut"), "M1, pupille en haut 14°")]
    pl = Image.new("RGB", (4 * (T + 6) - 6, 2 * (T + 6) - 6), (0, 0, 0))
    for i, c in enumerate(l1):
        pl.paste(c, (i * (T + 6), 0))
    for i, c in enumerate(l2):
        pl.paste(c, (i * (T + 6), T + 6))
    pl.save(OUT / "chair6_oeil.png")
    print(OUT / "chair6_oeil.png", pl.size)


# Cette méthode permet de faire la planche de l'œil de la reprise 1 : image | M1 | N, puis N pupille en haut à 14°.
def oeil_r1():
    cx, cy = REL["centre"]
    h = DEMI / S
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((cx - h, cy - h, cx + h, cy + h)).resize((T, T), Image.LANCZOS)
    l1 = [titre(ref, "image x6"), titre(rendu("chair6_H_M1_face_centre"), "M1"), titre(rendu("chair6_H_N_face_centre"), "N")]
    l2 = [titre(rendu("chair6_H_N_face_centre"), "N, pupille au repos"), titre(rendu("chair6_H_N_face_haut"), "N, pupille en haut 14°")]
    pl = Image.new("RGB", (3 * (T + 6) - 6, 2 * (T + 6) - 6), (0, 0, 0))
    for i, c in enumerate(l1):
        pl.paste(c, (i * (T + 6), 0))
    for i, c in enumerate(l2):
        pl.paste(c, (i * (T + 6), T + 6))
    pl.save(OUT / "chair6r1_oeil.png")
    print(OUT / "chair6r1_oeil.png", pl.size)


if __name__ == "__main__":
    import sys

    oeil_r1() if len(sys.argv) > 1 and sys.argv[1] == "oeil_r1" else oeil()
