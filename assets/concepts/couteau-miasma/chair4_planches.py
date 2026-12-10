# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 4 (#694) : planche des bouts de bras du bas (chair4_bouts.png) : trois bouts de l'image et trois bouts de
# chaque variante, zoom ×6 (à l'échelle de l'image), en couleur et en gris, pour voir le passage relief → micro-veine.
#   uv run chair4_planches.py bouts <prefixe du rendu du bas> F_A F_B
# Rendu du bas attendu : controle/<prefixe>_<nom>_face_centre.png, vue de face centrée sur (U_BAS, V_BAS), LARG_BAS
# studs de large (matiere_blender.py, étape « oeil », MIASMA_OEIL_DECAL).
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import morphology

import chair3a_dessin as cd
import chair_planches as cpl

ICI = Path(__file__).parent
OUT = ICI / "controle"
U_BAS, V_BAS, LARG_BAS = 0.1, -2.05, 1.3
BOITE = 0.40  # studs par vignette
K = 6  # grossissement par rapport à l'image
try:
    F = ImageFont.truetype("arialbd.ttf", 18)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de choisir trois bouts de l'image dans le bas (bouts du squelette du dessin 3A, les plus bas,
# écartés les uns des autres) : position (px image) et direction de sortie.
def bouts_image():
    m = np.load(OUT / "chair3a_dessin.npy")
    sk = cd.elaguer(morphology.skeletonize(m), L=6)
    nb = ndi.convolve(sk.astype(int), np.ones((3, 3), int), mode="constant") - sk
    yg, xg = np.mgrid[0 : m.shape[0], 0 : m.shape[1]]
    # bouts du bas à mi-longueur (0,8 à 1,4 stud sous le centre, loin des bords de la lame), comme ceux de nos variantes
    zone = (yg > cd.CY + 0.8 / cd.S) & (yg < cd.CY + 1.4 / cd.S) & (ndi.distance_transform_edt(np.load(OUT / "masque_redresse.npy")) > 0.12 / cd.S)
    yy, xx = np.nonzero(sk & (nb == 1) & zone)
    ordre = np.argsort(-yy)
    choix = []
    for k in ordre:
        p = np.array([xx[k], yy[k]], float)
        if all(np.hypot(*(p - q[0])) > 40 for q in choix):
            # direction : du point du squelette à ~10 px vers le bout
            d2 = (np.c_[np.nonzero(sk)[1], np.nonzero(sk)[0]] - p)
            pr = d2[(np.hypot(*d2.T) > 8) & (np.hypot(*d2.T) < 12)]
            dirn = -pr.mean(0) if len(pr) else np.array([0, 1.0])
            choix.append((p, dirn / max(np.linalg.norm(dirn), 1e-9)))
        if len(choix) == 3:
            break
    return choix


# Cette méthode permet de mettre une vignette en gris au contraste étiré (centiles 2 et 98).
def gris(im):
    return cpl.gris_meme_contraste([im])[0]


# Cette méthode permet d'écrire un titre sur une vignette.
def titre(im, t):
    ImageDraw.Draw(im).text((6, 4), t, fill=(255, 235, 0), font=F, stroke_width=2, stroke_fill=(0, 0, 0))
    return im


def bouts(pref, noms):
    n_v = int(round(BOITE / cd.S * K))
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB")
    lignes = []
    vi = []
    for p, d in bouts_image():
        c = p + d * 0.06 / cd.S
        h = BOITE / cd.S / 2
        vi.append(ref.crop((c[0] - h, c[1] - h, c[0] + h, c[1] + h)).resize((n_v, n_v), Image.LANCZOS))
    lignes.append([titre(v.copy(), f"image, bout {i + 1} x6") for i, v in enumerate(vi)])
    lignes.append([titre(gris(v), f"image, gris") for v in vi])
    for nom in noms:
        r = Image.open(OUT / f"{pref}_{nom}_face_centre.png").convert("RGBA")
        f = Image.new("RGBA", r.size, (12, 12, 14, 255))
        r = Image.alpha_composite(f, r).convert("RGB")
        N = r.width
        s = LARG_BAS / N
        bts = json.loads((ICI / "chair" / nom / "bouts.json").read_text(encoding="utf-8"))
        mv = {tuple(round(x, 3) for x in t["bout"]): t for t in json.loads((ICI / "chair" / nom / "microveines.json").read_text(encoding="utf-8"))["details"]}
        cand = [b for b in bts if abs(b["uv"][0] - U_BAS) < LARG_BAS / 2 - 0.25 and abs(b["uv"][1] - V_BAS) < LARG_BAS / 2 - 0.2
                and mv.get(tuple(round(x, 3) for x in b["uv"]), {}).get("longueur", 0) >= 0.15]
        cand.sort(key=lambda b: abs(b["uv"][1] - V_BAS))
        choix = []
        for b in cand:
            if all(np.hypot(*(np.array(b["uv"]) - np.array(q["uv"]))) > 0.2 for q in choix):
                choix.append(b)
            if len(choix) == 3:
                break
        vv = []
        for b in choix:
            c = np.array(b["uv"]) + np.array(b["dir"]) * 0.06  # le bout un peu au-dessus du centre : fin du relief et début de la micro-veine
            x, y = N / 2 + (c[0] - U_BAS) / s, N / 2 - (c[1] - V_BAS) / s
            h = BOITE / s / 2
            vv.append(r.crop((x - h, y - h, x + h, y + h)).resize((n_v, n_v), Image.LANCZOS))
        while len(vv) < 3:
            vv.append(Image.new("RGB", (n_v, n_v), (12, 12, 14)))
        lignes.append([titre(v.copy(), f"{nom}, bout {i + 1} x6") for i, v in enumerate(vv)])
        lignes.append([titre(gris(v), f"{nom}, gris") for v in vv])
        print(nom, "bouts", [b["uv"] for b in choix])
    pl = Image.new("RGB", (3 * (n_v + 6) - 6, len(lignes) * (n_v + 6) - 6), (0, 0, 0))
    for j, l in enumerate(lignes):
        for i, c in enumerate(l):
            pl.paste(c, (i * (n_v + 6), j * (n_v + 6)))
    pl.save(OUT / "chair4_bouts.png")
    print(OUT / "chair4_bouts.png", pl.size)


if __name__ == "__main__":
    if sys.argv[1] == "bouts":
        bouts(sys.argv[2], sys.argv[3:])
