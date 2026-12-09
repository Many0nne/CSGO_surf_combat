# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 3B (#694) : lignes de crête des cordons de la collerette (les bras qui continuent dans la masse jusqu'à
# la paupière, les cordons qui bordent les trous). Candidates tirées des reflets clairs de l'image (filtre de crêtes
# sur la luminance, dans la collerette du dessin 3A), puis tri et ajouts à la main (chair3b_cretes_main.json).
#   uv run chair3b_cretes.py candidates <x0> <y0> <x1> <y1> <k> <sortie.png>   # tuile ×k numérotée pour trier
#   uv run chair3b_cretes.py planche                                           # controle/chair3b_cretes.png + json
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import color, filters, measure, morphology

import chair3a_dessin as cd

ICI = Path(__file__).parent
OUT = ICI / "controle"
MAIN = ICI / "chair3b_cretes_main.json"
D_COLL = 0.42  # studs : étendue de la collerette depuis le bord de la paupière (pour chercher les crêtes)


# Cette méthode permet de suivre les pixels d'un squelette en polylignes (d'un bout ou d'une fourche à l'autre).
def polylignes(sk):
    sk = sk.copy()
    nb = ndi.convolve(sk.astype(int), np.ones((3, 3), int), mode="constant") - sk
    noeuds = sk & (nb != 2)
    res = []
    vus = np.zeros_like(sk)
    voisins = lambda y, x: [(y + dy, x + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if (dy or dx) and sk[y + dy, x + dx]]
    for y0, x0 in np.argwhere(noeuds):
        for y1, x1 in voisins(y0, x0):
            if vus[y1, x1] and not noeuds[y1, x1]:
                continue
            ch = [(y0, x0), (y1, x1)]
            py, px = y1, x1
            while not noeuds[py, px]:
                vus[py, px] = True
                suiv = [q for q in voisins(py, px) if q not in ch[-2:]]
                if not suiv:
                    break
                py, px = suiv[0]
                ch.append((py, px))
            if len(ch) >= 2:
                res.append(np.array(ch, float))
    # doublons (même chemin parcouru dans les deux sens)
    uniq, cles = [], set()
    for c in res:
        k = (tuple(c[0]), tuple(c[-1]), len(c))
        if k in cles or (tuple(c[-1]), tuple(c[0]), len(c)) in cles:
            continue
        cles.add(k)
        uniq.append(c)
    return uniq


# Cette méthode permet de tirer les crêtes candidates : axe médian de la chair hors paupière (entre les trous, entre un
# trou et le bord, prolongement des bras dans la masse), élagué, gardé dans la collerette et un peu au-delà pour le
# raccord avec les bras ; polylignes (x, y px) d'au moins 4 px.
# Cette méthode permet de ramener notre paupière validée (zones de l'étape 2, sur sa grille) dans le repère de l'image
# redressée (près de l'œil la transposition est une translation) ; renvoie le masque et la distance à son bord (studs).
def paupiere_notre(shape):
    g = json.loads((ICI / "chair" / "V" / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    z = np.load(ICI / "chair" / "V" / "zones.npy")
    Pg = ndi.binary_fill_holes(ndi.binary_dilation((z == 1) | (z == 2), iterations=2))
    H, W = shape
    yy, xx = np.mgrid[0:H, 0:W] + 0.5
    gu = ((xx - cd.CX) * cd.S - g["u0"]) / g["pas"]
    gv = (-(yy - cd.CY) * cd.S - g["v0"]) / g["pas"]
    P = ndi.map_coordinates(Pg.astype(float), [gv, gu], order=0, cval=0) > 0.5
    return P, ndi.distance_transform_edt(~P) * cd.S


# Cette méthode permet (suite) de tirer les crêtes candidates.
def candidates():
    m = np.load(OUT / "chair3a_dessin.npy")
    P, dist = paupiere_notre(m.shape)
    F = m & ~P
    sk = cd.elaguer(morphology.skeletonize(F), L=8) & (dist < D_COLL + 0.08) & (dist > 0.012)
    return [c[:, ::-1] + 0.5 for c in polylignes(sk) if len(c) >= 4]


# Cette méthode permet de lire les crêtes retenues : candidates gardées par numéro, puis lignes ajoutées à la main.
def retenues():
    cand = candidates()
    mn = json.loads(MAIN.read_text(encoding="utf-8")) if MAIN.exists() else {"garder": "tout", "ajouts": []}
    g = range(len(cand)) if mn.get("garder") == "tout" else mn["garder"]
    res = [{"source": f"reflet {i}", "p": cand[i].tolist()} for i in g if i < len(cand)]
    res += [{"source": a.get("nom", "main"), "p": [[x, y] for x, y in a["p"]]} for a in mn.get("ajouts", [])]
    return res, cand


def tuile(x0, y0, x1, y1, k, sortie, lignes, numeros=True, coul=(0, 255, 120)):
    im = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
    im = im.resize((im.width * k, im.height * k), Image.LANCZOS)
    d = ImageDraw.Draw(im, "RGBA")
    f = ImageFont.truetype("arial.ttf", 12)
    for x in range((x0 // 10 + 1) * 10, x1, 10):
        X = (x - x0) * k
        d.line([X, 0, X, im.height], fill=(0, 255, 255, 35 if x % 20 else 80))
        if x % 20 == 0:
            d.text((X + 2, 2), str(x), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    for y in range((y0 // 10 + 1) * 10, y1, 10):
        Y = (y - y0) * k
        d.line([0, Y, im.width, Y], fill=(0, 255, 255, 35 if y % 20 else 80))
        if y % 20 == 0:
            d.text((2, Y + 2), str(y), fill=(255, 255, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    for i, c in enumerate(lignes):
        pts = [((x - x0) * k, (y - y0) * k) for x, y in c]
        d.line(pts, fill=coul + (230,), width=3)
        if numeros:
            X, Y = pts[len(pts) // 2]
            if 0 <= X < im.width and 0 <= Y < im.height:
                d.text((X + 3, Y - 6), str(i), fill=(255, 255, 255), font=f, stroke_width=2, stroke_fill=(150, 0, 0))
    im.save(sortie)
    print(sortie, im.size)


if __name__ == "__main__":
    if sys.argv[1] == "candidates":
        x0, y0, x1, y1, k = (int(v) for v in sys.argv[2:7])
        tuile(x0, y0, x1, y1, k, sys.argv[7], candidates())
    elif sys.argv[1] == "retenues":
        x0, y0, x1, y1, k = (int(v) for v in sys.argv[2:7])
        tuile(x0, y0, x1, y1, k, sys.argv[7], [np.array(r["p"]) for r in retenues()[0]], numeros=False)


# Cette méthode permet de faire la planche des crêtes : image | image + crêtes retenues (×3, autour de l'œil), et
# d'écrire les crêtes en px de l'image (chair3b_cretes.json).
def planche():
    lignes, _ = retenues()
    x0, y0, x1, y1, k = 300, 330, 580, 680, 3
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((x0, y0, x1, y1))
    A = ref.resize(((x1 - x0) * k, (y1 - y0) * k), Image.LANCZOS)
    B = A.copy()
    d = ImageDraw.Draw(B)
    for l in lignes:
        d.line([((x - x0) * k, (y - y0) * k) for x, y in l["p"]], fill=(0, 255, 120), width=3)
    f = ImageFont.truetype("arialbd.ttf", 22)
    for im, t in ((A, "image"), (B, f"image + crêtes des cordons ({len(lignes)} lignes)")):
        ImageDraw.Draw(im).text((10, 8), t, fill=(255, 235, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    pl = Image.new("RGB", (A.width * 2 + 8, A.height), (0, 0, 0))
    pl.paste(A, (0, 0))
    pl.paste(B, (A.width + 8, 0))
    pl.save(OUT / "chair3b_cretes.png")
    (OUT / "chair3b_cretes.json").write_text(json.dumps({"repere": "px de l'image redressée", "lignes": lignes}), encoding="utf-8")
    print(OUT / "chair3b_cretes.png", pl.size, len(lignes))


if __name__ == "__main__" and sys.argv[1] == "planche":
    planche()
