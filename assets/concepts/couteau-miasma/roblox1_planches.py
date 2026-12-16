# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Préparation Roblox (#694), étape 1 : silhouettes haute | basse superposées (haut seul en rouge, bas seul en cyan,
# commun en gris) avec l'écart maximal (distance de chaque pixel en trop ou manquant à l'autre silhouette), et
# planches gris haut | bas aux mêmes cadrages.
#   uv run roblox1_planches.py   → roblox/controle/silhouettes.png, planche_gris_*.png, roblox/mesures_silhouettes.json
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi

ICI = Path(__file__).parent
D = ICI / "roblox" / "controle"
# taille d'un pixel en unités (ortho : hauteur de cadre / hauteur d'image ; 3/4 : estimée à la distance de l'arme)
PX = {"face": 8.0 / 2200, "dos": 8.0 / 2200, "profil": 8.0 / 2200, "profilG": 8.0 / 2200, "34": None,
      "jonction": 0.85 / 1000, "jonction_dos": 0.85 / 1000, "jonction_profil": 0.85 / 1000, "manche": 1.35 / 1200,
      "oeil": 1.3 / 1000, "casse": 1.6 / 1000}
try:
    FONTE = ImageFont.truetype("arial.ttf", 26)
except OSError:
    FONTE = ImageFont.load_default()


# Cette méthode permet de lire la silhouette (alpha > 0,5) d'un rendu.
def masque(ver, vue):
    return np.asarray(Image.open(D / f"{ver}_{vue}_masque.png").convert("RGBA"))[..., 3] > 127


# Cette méthode permet de mesurer l'écart de silhouette entre haut et bas lorsque les deux masques sont au même cadrage :
# pixels en trop / manquants, et distance maximale (en pixels) de ces pixels au contour de l'autre silhouette.
def ecart(h, b):
    manque, trop = h & ~b, b & ~h
    d_manque = ndi.distance_transform_edt(~b)[manque]  # pixel du haut absent du bas : distance au bas
    d_trop = ndi.distance_transform_edt(~h)[trop]
    return manque, trop, (float(d_manque.max()) if d_manque.size else 0.0), (float(d_trop.max()) if d_trop.size else 0.0)


res, vignettes = {}, []
for vue, px in PX.items():
    h, b = masque("H", vue), masque("B", vue)
    manque, trop, dm, dt = ecart(h, b)
    px_ = px if px else 0.0049  # 3/4 : ~0,0049 unité par pixel à la distance de l'arme (7,75 sur ~1580 px)
    # pixels « en écart » isolés d'un seul pixel = crénelage ; on retient les amas d'au moins 3 pixels
    lab, n = ndi.label(manque | trop)
    tailles = ndi.sum(np.ones_like(lab), lab, range(1, n + 1)) if n else np.array([])
    res[vue] = {"px_unite": round(px_, 5), "manque_px": int(manque.sum()), "trop_px": int(trop.sum()),
                "aire_haut_px": int(h.sum()), "ecart_relatif": round(float((manque.sum() + trop.sum()) / max(h.sum(), 1)), 4),
                "max_manque_px": round(dm, 1), "max_trop_px": round(dt, 1),
                "max_manque_unite": round(dm * px_, 4), "max_trop_unite": round(dt * px_, 4),
                "amas_3px_et_plus": int((tailles >= 3).sum())}
    img = np.full(h.shape + (3,), 255, np.uint8)
    img[h & b] = (150, 150, 150)
    img[manque] = (230, 30, 30)
    img[trop] = (0, 190, 220)
    # grossit les écarts pour qu'ils se voient sur les vues entières
    if px and px > 0.002 or px is None:
        g_m, g_t = ndi.binary_dilation(manque, iterations=2), ndi.binary_dilation(trop, iterations=2)
        img[g_m & ~(h & b)] = (230, 30, 30)
        img[g_t & ~(h & b)] = (0, 190, 220)
    im = Image.fromarray(img)
    dr = ImageDraw.Draw(im)
    dr.text((10, 10), f"{vue}  manque {dm * px_:.4f}  trop {dt * px_:.4f}", fill=(0, 0, 0), font=FONTE)
    vignettes.append(im)
    print("SIL", vue, json.dumps(res[vue]))
(ICI / "roblox" / "mesures_silhouettes.json").write_text(json.dumps(res, indent=1), encoding="utf-8")


# Cette méthode permet d'assembler des images en grille (hauteur commune par rangée) sur fond blanc.
def grille(ims, par_rangee, haut=900):
    ims = [im.resize((int(im.width * haut / im.height), haut)) for im in ims]
    rangees = [ims[i : i + par_rangee] for i in range(0, len(ims), par_rangee)]
    W = max(sum(im.width for im in r) + 10 * (len(r) - 1) for r in rangees)
    out = Image.new("RGB", (W, len(rangees) * (haut + 10)), "white")
    y = 0
    for r in rangees:
        x = 0
        for im in r:
            out.paste(im, (x, y))
            x += im.width + 10
        y += haut + 10
    return out


grille(vignettes[:5], 5, 1100).save(D / "silhouettes_entieres.png")
grille(vignettes[5:], 3, 800).save(D / "silhouettes_gros_plans.png")


# Cette méthode permet de poser un rendu gris (fond transparent) sur fond clair avec une étiquette.
def gris(ver, vue):
    p = D / f"{ver}_{vue}_gris.png"
    if not p.exists():
        return None
    im = Image.open(p).convert("RGBA")
    fond = Image.new("RGBA", im.size, (235, 233, 228, 255))
    fond.alpha_composite(im)
    out = fond.convert("RGB")
    ImageDraw.Draw(out).text((10, 10), ("HAUT " if ver == "H" else "BAS ") + vue, fill=(0, 0, 0), font=FONTE)
    return out


for nom, vues, n_r, haut in (("entiere", ["face", "dos", "profil", "profilG"], 8, 1100), ("34", ["34"], 2, 1400),
                             ("jonction", ["jonction", "jonction_dos", "jonction_profil"], 2, 800),
                             ("manche_oeil_casse", ["manche", "oeil", "casse"], 2, 800)):
    ims = [x for v in vues for x in (gris("H", v), gris("B", v)) if x is not None]
    if ims:
        grille(ims, n_r, haut).save(D / f"planche_gris_{nom}.png")
print("FIN")
