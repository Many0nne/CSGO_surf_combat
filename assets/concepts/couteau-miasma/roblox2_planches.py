# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Préparation Roblox (#694), étape 2 : planches Cycles haut | bas avec cartes, et RVB médian par matière haute (masque
# Workbench de la version haute, érodé de 2 px, appliqué aux deux rendus, pixels opaques des deux côtés).
#   uv run roblox2_planches.py   → roblox/controle2/planche_*.png, roblox/mesures_couleur.json
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi

ICI = Path(__file__).parent
D = ICI / "roblox" / "controle2"
MASQUE = {"PierreA": (1, 0, 0), "PierreCasse": (0, 1, 0), "Chair": (0, 0, 1), "ChairManche": (1, 1, 0), "CuirUse": (1, 0, 1),
          "PierreSombre": (0, 1, 1), "OeilSclere": (1, 1, 1), "OeilIris": (0.5, 0.5, 0.5)}
VUES = ["34", "face", "dos", "oeil", "jonction", "jonction_dos", "manche", "casse"]
try:
    FONTE = ImageFont.truetype("arial.ttf", 24)
except OSError:
    FONTE = ImageFont.load_default()


# Cette méthode permet de lire un rendu RVBA en tableau (0-255).
def lire(nom):
    return np.asarray(Image.open(D / nom).convert("RGBA")).astype(float)


res = {}
acc = {m: {"H": [], "B": []} for m in MASQUE}
for vue in VUES:
    if not (D / f"M_{vue}.png").exists():
        continue
    M, Hh, Bb = lire(f"M_{vue}.png"), lire(f"H_{vue}.png"), lire(f"B_{vue}.png")
    res[vue] = {}
    for mat, c in MASQUE.items():
        m = (np.abs(M[..., :3] - np.array(c) * 255).max(-1) < 20) & (M[..., 3] > 250)
        m = ndi.binary_erosion(m, iterations=2) & (Hh[..., 3] > 250) & (Bb[..., 3] > 250)
        if m.sum() < 200:
            continue
        mh, mb = np.median(Hh[m][:, :3], 0), np.median(Bb[m][:, :3], 0)
        acc[mat]["H"].append(Hh[m][:, :3])
        acc[mat]["B"].append(Bb[m][:, :3])
        res[vue][mat] = {"px": int(m.sum()), "haut": mh.round(1).tolist(), "bas": mb.round(1).tolist(),
                         "ecart": (mb - mh).round(1).tolist()}
tot = {}
for mat, d in acc.items():
    if not d["H"]:
        continue
    mh, mb = np.median(np.concatenate(d["H"]), 0), np.median(np.concatenate(d["B"]), 0)
    tot[mat] = {"haut": mh.round(1).tolist(), "bas": mb.round(1).tolist(), "ecart": (mb - mh).round(1).tolist(),
                "ecart_max_canal": round(float(np.abs(mb - mh).max()), 1)}
    print("RVB", mat, json.dumps(tot[mat]))
res["toutes_vues"] = tot
(ICI / "roblox" / "mesures_couleur.json").write_text(json.dumps(res, indent=1), encoding="utf-8")


# Cette méthode permet de poser un rendu Cycles sur fond clair avec une étiquette.
def vignette(ver, vue):
    p = D / f"{ver}_{vue}.png"
    if not p.exists():
        return None
    im = Image.open(p).convert("RGBA")
    fond = Image.new("RGBA", im.size, (200, 198, 194, 255))
    fond.alpha_composite(im)
    out = fond.convert("RGB")
    ImageDraw.Draw(out).text((10, 10), ("HAUT " if ver == "H" else "BAS (cartes) ") + vue, fill=(0, 0, 0), font=FONTE)
    return out


# Cette méthode permet d'assembler des images en grille (hauteur commune) sur fond blanc.
def grille(ims, par_rangee, haut):
    ims = [im.resize((int(im.width * haut / im.height), haut)) for im in ims if im is not None]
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


for nom, vues, n_r, haut in (("34", ["34"], 2, 1200), ("face_dos", ["face", "dos"], 4, 1100),
                             ("oeil_jonction", ["oeil", "jonction", "jonction_dos"], 2, 800),
                             ("manche_casse", ["manche", "casse"], 2, 800)):
    ims = [x for v in vues for x in (vignette("H", v), vignette("B", v))]
    if any(ims):
        grille(ims, n_r, haut).save(D / f"planche_{nom}.png")
print("FIN")
