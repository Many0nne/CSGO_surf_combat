# /// script
# dependencies = ["pillow", "numpy"]
# ///
# Cette méthode permet d'assembler la planche des iris seuls (REF puis assemblages, de face, même taille d'iris à
# l'image, ×2) et de mesurer sur chaque rendu le rapport pupille / iris, lorsqu'on juge fibres, limbe, anneau et pupille.
# `oeil_iris_planche.py <sortie> M1:0.52,M2:0.52,M3:0.62` (nom : diamètre de l'iris rapporté au globe)
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

R = Path(__file__).parent
C = R / "controle"
T = 540
MARGE = 1.3  # demi-côté du recadrage en rayons d'iris
try:
    police = ImageFont.truetype("arial.ttf", 30)
except OSError:
    police = ImageFont.load_default()


# Cette méthode permet de mesurer le rayon de pupille (première remontée de luminance au-dessus de 0,15) rapporté au
# rayon de l'iris, sur une image et un centre donnés.
def pupille(img, cx, cy, ri):
    a = np.asarray(img.convert("RGB"), dtype=float) / 255
    L = a @ np.array([0.2126, 0.7152, 0.0722])
    yy, xx = np.mgrid[0 : a.shape[0], 0 : a.shape[1]]
    rr = np.hypot(xx - cx, yy - cy)
    for q in np.arange(2, ri, 0.5):
        m = (rr >= q - 0.75) & (rr < q + 0.75) & (L < 0.8)
        if np.median(L[m]) > 0.15:
            return q / ri
    return float("nan")


# Cette méthode permet de recadrer un iris autour de son centre et de le mettre à la taille de case, étiqueté.
def case(img, cx, cy, ri, etiquette):
    d = MARGE * ri
    im = img.convert("RGB").crop((round(cx - d), round(cy - d), round(cx + d), round(cy + d))).resize((T, T), Image.LANCZOS)
    dr = ImageDraw.Draw(im)
    dr.rectangle((0, 0, 14 + 16 * len(etiquette), 40), fill=(0, 0, 0))
    dr.text((7, 4), etiquette, fill=(255, 230, 0), font=police)
    return im


sortie = Path(sys.argv[1])
cases = []
ref = Image.open(C / "oeil0_reference_x4.png")
cx, cy, ri = 239.9, 245.9, 104.0  # mesurés par oeil_compose.py mesure
print(f"REF pupille/iris {pupille(ref, cx, cy, ri):.3f}")
cases.append(case(ref, cx, cy, ri, "REF"))
for item in sys.argv[2].split(","):
    nom, diam = item.split(":")
    im = Image.open(C / f"oeil1_{nom}_face.png")
    w = im.width
    # globe : 0,82 du cadre, ramené par le rayon englobant (cornée de A : 1,013 pour M1 et M2)
    r_eng = 1.013 if nom in ("M1", "M2") else 1.0
    ri_m = float(diam) * 0.82 * w / 2 / r_eng
    c = (w - 1) / 2
    print(f"{nom} iris {2 * ri_m:.0f} px sur {w}, pupille/iris {pupille(im, c, c, ri_m):.3f}")
    cases.append(case(im, c, c, ri_m, nom))
planche = Image.new("RGB", (T * len(cases), T))
for i, im in enumerate(cases):
    planche.paste(im, (i * T, 0))
planche.save(sortie)
print(sortie, planche.size)
