# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Étape 2, reprise 10 (#694) : clarté et contraste de la pierre de la face, image de référence contre rendus 3/4.
# Zone = intérieur de la silhouette commune, hors veines, œil, poignée et bord. Mesures sur la luminance (0-255) :
# p10/p50/p90, contraste fin (détail sous 1,5 px), contraste à mi-échelle (bande 1,5 à 6 px), grandes taches (6 à 25 px).
# Usage : uv run mesure_r10.py rendu_34.png [...]
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = np.asarray(Image.open(C / "reference_redressee.png").convert("RGB")).astype(float)
m0 = np.load(C / "masque_redresse.npy")
H, W = m0.shape
yy, xx = np.mgrid[0:H, 0:W]
ic = rp["iris_c"]
hors = (yy < rp["y_jonction"] + 15) | (np.hypot(xx - ic[0], yy - ic[1]) < 110)
veine = (ref[..., 0] > ref[..., 1] * 1.25) & (ref[..., 0] > 40)
vert = ref[..., 1] > ref[..., 0] * 1.15
exclu_ref = ndi.binary_dilation(veine | vert, iterations=3) | hors


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image et de renvoyer RVB et alpha.
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (L / rp["s"]) / (rb - rt)
    cx = xs[ys < rt + 12].mean()
    rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
    fond = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    fond.alpha_composite(rs, (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k)))
    a = np.asarray(fond).astype(float)
    return a[..., :3], a[..., 3] > 127


# Cette méthode permet de mesurer la luminance d'une zone : centiles et écarts-types par bande d'échelle.
def mesure(rvb, zone):
    lum = rvb @ np.array([0.2126, 0.7152, 0.0722])
    f15, f6, f25 = (ndi.gaussian_filter(lum, s) for s in (1.5, 6, 25))
    p = np.percentile(lum[zone], (10, 50, 90))
    return {"p10": round(p[0]), "p50": round(p[1]), "p90": round(p[2]), "fin": round(float((lum - f15)[zone].std()), 1),
            "mi_echelle": round(float((f15 - f6)[zone].std()), 1), "taches": round(float((f6 - f25)[zone].std()), 1),
            "px": int(zone.sum())}


res = {}
for f in sys.argv[1:]:
    rvb, al = recale(f)
    zone = ndi.binary_erosion(m0 & al, iterations=10) & ~exclu_ref
    if "image" not in res:
        res["image"] = mesure(ref, zone)
    res[Path(f).stem] = mesure(rvb, zone)
print(json.dumps(res, indent=1))
