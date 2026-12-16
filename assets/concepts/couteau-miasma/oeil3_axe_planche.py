# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Cette méthode permet d'assembler oeil3_axe.png : ligne 1, l'arme de face (orthographique) avant | après, axe visible du
# manche (milieu de sa silhouette, ajusté puis prolongé jusqu'à la pointe) et écart du centre de la pupille ; ligne 2,
# les mêmes au 3/4 « regard caméra » (recadrés sur l'œil), où l'utilisateur a vu l'écart.
# uv run oeil3_axe_planche.py <geo.json> <face1.png>=<titre> ... -- <rendu34_1.png>=<titre> ...
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

ICI = Path(__file__).parent
C = ICI / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
    Fp = ImageFont.truetype("arial.ttf", 18)
except OSError:
    F = Fp = ImageFont.load_default()


# Cette méthode permet de trouver l'axe visible du manche sur un rendu à fond transparent : milieu de la silhouette
# rangée par rangée entre y0 et y1 (manche seul), droite ajustée x = a·y + b.
def axe_visible(al, y0, y1):
    ys, mids = [], []
    for y in range(y0, y1):
        xs = np.nonzero(al[y])[0]
        if len(xs) > 2:
            ys.append(y)
            mids.append((xs.min() + xs.max()) / 2)
    a, b = np.polyfit(ys, mids, 1)
    return a, b, np.std(np.array(mids) - (a * np.array(ys) + b))


# Cette méthode permet de trouver le centre de la pupille (plus grosse tache noire près d'un point attendu).
def pupille(im, x0, y0, r):
    lum = im[..., :3].astype(float).mean(axis=2)
    zone = np.zeros(lum.shape, bool)
    zone[int(y0 - r):int(y0 + r), int(x0 - r):int(x0 + r)] = True
    noir = zone & (lum < lum[zone].min() + 14) & (im[..., 3] > 127)
    lab, n = ndimage.label(noir)
    k = int(np.argmax(ndimage.sum(noir, lab, range(1, n + 1)))) + 1
    cy, cx = ndimage.center_of_mass(lab == k)
    return cx, cy


# Cette méthode permet de dessiner une case : rendu, axe prolongé, centre de pupille, écart (px et studs).
def case(chemin, titre, y_manche, px_stud, attendu, recadre=None, echelle=1.0, force=None):
    im = np.asarray(Image.open(chemin).convert("RGBA"))
    a, b, ec = axe_visible(im[..., 3] > 127, *y_manche)
    # force : centre exact projeté par Blender (vue de face : la détection est biaisée de +4 px par l'ombrage de l'iris)
    cx, cy = force if force else pupille(im, *attendu)
    ecart = cx - (a * cy + b)
    fond = Image.new("RGBA", (im.shape[1], im.shape[0]), (14, 14, 16, 255))
    fond.alpha_composite(Image.fromarray(im))
    d = ImageDraw.Draw(fond)
    h = im.shape[0]
    d.line([(b, 0), (a * h + b, h)], fill=(0, 230, 255, 255), width=1)
    d.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], outline=(255, 60, 60, 255), width=2)
    if recadre:
        x0, y0, x1, y1 = recadre
        fond = fond.crop(recadre).resize((round((x1 - x0) * echelle), round((y1 - y0) * echelle)), Image.LANCZOS)
    out = Image.new("RGB", (fond.width, fond.height + 70), (0, 0, 0))
    out.paste(fond.convert("RGB"), (0, 70))
    d = ImageDraw.Draw(out)
    d.text((8, 4), titre, fill=(255, 230, 0), font=F)
    d.text((8, 34), f"pupille - axe : {ecart:+.1f} px = {ecart / px_stud:+.3f} stud", fill=(255, 255, 255), font=Fp)
    print(f"{titre} : axe x = {a:.5f}*y + {b:.2f} (ecart-type {ec:.2f} px), pupille ({cx:.1f}, {cy:.1f}), ecart "
          f"{ecart:+.2f} px = {ecart / px_stud:+.4f} stud")
    return out


# Cette méthode permet d'assembler des images côte à côte.
def planche(ims):
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), max(i.height for i in ims)), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 10
    return out


geo = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
args = sys.argv[2:]
k = args.index("--")
fg, tg = geo["face"], geo["34"]
lignes = [planche([case(C / p.split("=", 1)[0], p.split("=", 1)[1], fg["y_manche"], fg["px_stud"], fg["attendu"],
                        force=fg.get("pupilles", [None] * k)[i]) for i, p in enumerate(args[:k])]),
          planche([case(C / p.split("=", 1)[0], p.split("=", 1)[1], tg["y_manche"], tg["px_stud"], tg["attendu"],
                        recadre=tg["recadre"], echelle=tg["echelle"]) for p in args[k + 1:]])]
out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10), (30, 30, 30))
out.paste(lignes[0], (0, 0))
out.paste(lignes[1], (0, lignes[0].height + 10))
out.save(C / "oeil3_axe.png")
print("ECRIT", C / "oeil3_axe.png")
