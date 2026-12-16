# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Étape 2, reprise 12 (#694) : variation de luminance sur le tranchant (biseaux) seulement.
# - Image : bandes des biseaux relevées à l'étape 0 (bord de la silhouette → ligne intérieure de la bande), hors veines,
#   fumée, œil et poignée.
# - Rendus : masque « poli » du rendu de débogage (<variante>_poli.png) recalé, intersecté avec la lame.
# Mesures (luminance 0-255) : médiane, écart-type, contraste fin (détail sous 1,5 px), mi-échelle (1,5 à 6 px).
# Usage : uv run mesure_r12.py r11 A B C   (lit controle/etape2r12_<v>_34.png et etape2r12_<v>_poli.png)
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
C = ICI / "controle"
REL = json.loads((C / "releve.json").read_text(encoding="utf-8"))
rp, tr = REL["repere"], REL["traces_redresses"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = np.asarray(Image.open(C / "reference_redressee.png").convert("RGB")).astype(float)
m0 = np.load(C / "masque_redresse.npy")
H, W = m0.shape
yy, xx = np.mgrid[0:H, 0:W]
ic = rp["iris_c"]
hors = (yy < rp["y_jonction"] + 15) | (np.hypot(xx - ic[0], yy - ic[1]) < 110)
veine = (ref[..., 0] > ref[..., 1] * 1.25) & (ref[..., 0] > 40)
vert = ref[..., 1] > ref[..., 0] * 1.15
exclu = ndi.binary_dilation(veine | vert, iterations=3) | hors


# Cette méthode permet de lire une polyligne en x fonction de y (tracé quasi vertical).
def x_de_y(pts, y):
    p = sorted(pts, key=lambda q: q[1])
    return np.interp(y, [q[1] for q in p], [q[0] for q in p], left=np.nan, right=np.nan)


# bandes des biseaux de l'image : du bord de la silhouette à la ligne intérieure relevée
gauche = np.where(m0.any(axis=1), np.argmax(m0, axis=1), W)
droite = np.where(m0.any(axis=1), W - 1 - np.argmax(m0[:, ::-1], axis=1), -1)
xg_int = x_de_y(tr["bande_gauche"], np.arange(H))
xd_int = x_de_y(tr["bande_droite"], np.arange(H))
bande_img = ((xx >= gauche[:, None] + 2) & (xx <= xg_int[:, None] - 2)) | (
    (xx >= xd_int[:, None] + 2) & (xx <= droite[:, None] - 2))
bande_img &= m0 & ~exclu


# Cette méthode permet de recaler un rendu (RVBA) à l'échelle de l'image et de renvoyer RVB et alpha.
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


# Cette méthode permet de mesurer la luminance d'une zone : médiane, écart-type, contraste fin et à mi-échelle.
def mesure(rvb, zone):
    lum = rvb @ np.array([0.2126, 0.7152, 0.0722])
    f15, f6 = ndi.gaussian_filter(lum, 1.5), ndi.gaussian_filter(lum, 6)
    return {"p50": round(float(np.median(lum[zone]))), "ecart_type": round(float(lum[zone].std()), 1),
            "fin": round(float((lum - f15)[zone].std()), 1), "mi_echelle": round(float((f15 - f6)[zone].std()), 1),
            "px": int(zone.sum())}


res = {"image": mesure(ref, bande_img)}
for v in sys.argv[1:]:
    rvb, al = recale(C / f"etape2r12_{v}_34.png")
    pm, _ = recale(C / f"etape2r12_{v}_poli.png")
    zone = ndi.binary_erosion((pm.mean(axis=2) > 128) & al, iterations=2)
    zone &= ~hors  # mêmes exclusions géométriques (poignée, œil)
    res[v] = mesure(rvb, zone)
print(json.dumps(res, indent=1))
