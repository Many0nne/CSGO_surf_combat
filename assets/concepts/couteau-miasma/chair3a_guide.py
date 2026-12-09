# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 3A (#694) : guide pour dessiner la référence en formes pleines. Masque de couleur élargi (chair rouge,
# y compris les veines sombres dans l'ombre), contour posé sur l'image agrandie et quadrillée, quadrant par quadrant ;
# avec un dessin existant (chair3a_dessin.json), son contour est posé en plus pour le corriger.
#   uv run chair3a_guide.py <x0> <y0> <x1> <y1> <k> <sortie.png> [masque|dessin|les deux]
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import color, measure

ICI = Path(__file__).parent
OUT = ICI / "controle"


# Cette méthode permet de calculer le masque de couleur élargi : rouge (a de Lab) au-dessus du gris de la pierre, seuil
# abaissé dans les zones sombres pour attraper les veines à l'ombre ; petites taches retirées.
def masque_guide():
    im = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float) / 255
    lab = color.rgb2lab(ndi.gaussian_filter(im, (0.8, 0.8, 0)))
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    sil = np.load(OUT / "masque_redresse.npy")
    m = ((a > 7.5) & (a - 0.4 * b > 4.5)) | ((L < 32) & (a > 5.0) & (a - 0.4 * b > 3.0))
    m &= ndi.binary_dilation(sil, iterations=4)
    m = ndi.binary_opening(m, iterations=1)
    lab_, n = ndi.label(m)
    taille = np.bincount(lab_.ravel())
    m &= np.isin(lab_, np.nonzero(taille >= 40)[0][1:])
    return m


if __name__ == "__main__":
    x0, y0, x1, y1, k = (int(v) for v in sys.argv[1:6])
    sortie = sys.argv[6]
    mode = sys.argv[7] if len(sys.argv) > 7 else "masque"
    im = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
    im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
    d = ImageDraw.Draw(im, "RGBA")
    f = ImageFont.truetype("arial.ttf", 13)
    for x in range((x0 // 10 + 1) * 10, x1, 10):
        X = (x - x0) * k
        d.line([X, 0, X, im.height], fill=(0, 255, 255, 40 if x % 20 else 90))
        if x % 20 == 0:
            d.text((X + 2, 2), str(x), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    for y in range((y0 // 10 + 1) * 10, y1, 10):
        Y = (y - y0) * k
        d.line([0, Y, im.width, Y], fill=(0, 255, 255, 40 if y % 20 else 90))
        if y % 20 == 0:
            d.text((2, Y + 2), str(y), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    couches = []
    if mode in ("masque", "les deux"):
        couches.append((masque_guide(), (0, 255, 0, 220)))
    if mode in ("dessin", "les deux"):
        dess = np.load(OUT / "chair3a_dessin.npy")
        couches.append((dess, (255, 0, 255, 230)))
        voile = Image.fromarray((dess[y0:y1, x0:x1] * 70).astype(np.uint8)).resize(im.size, Image.NEAREST)
        im.paste(Image.new("RGB", im.size, (60, 255, 120)), (0, 0), voile)
        d = ImageDraw.Draw(im, "RGBA")
    for m, coul in couches:
        for c in measure.find_contours(m[y0:y1, x0:x1].astype(float), 0.5):
            d.line([((p[1] + 0.5) * k, (p[0] + 0.5) * k) for p in c], fill=coul, width=2)
    if mode == "axes":
        rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
        for i, ax in enumerate(rel["axes"]):
            pts = [((x - x0 + 0.5) * k, (y - y0 + 0.5) * k) for x, y in ax["pts"]]
            if not any(0 <= X < im.width and 0 <= Y < im.height for X, Y in pts):
                continue
            w = float(np.mean(ax["larg_px"]))
            d.line(pts, fill=(255, 60, 255, 200), width=max(1, int(w * k / 4)))
            X, Y = pts[len(pts) // 2]
            d.text((X + 3, Y - 7), str(i), fill=(255, 255, 255), font=f, stroke_width=2, stroke_fill=(120, 0, 120))
    im.save(sortie)
    print(sortie, im.size)
