# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Reprise 4 (#694) : clarté médiane de la face de la lame, sur l'image (hors veines, œil, poignée, fumée) et sur
# l'aperçu éclairé recalé (même zone, hors globe), pour régler l'albédo uniforme de l'aperçu.
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

C = Path(__file__).parent / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]


# Cette méthode permet de calculer la clarté perçue (Rec. 709, 0-255) d'une image.
def clarte(im):
    a = np.asarray(im.convert("RGB")).astype(float)
    return 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2], a


m = np.load(C / "masque_redresse.npy")
m = ndi.binary_erosion(m, iterations=6)  # loin des bords (fumée, tranche)
yy, xx = np.mgrid[0 : m.shape[0], 0 : m.shape[1]]
ic = rp["iris_c"]
m &= yy > rp["y_jonction"] + 15
m &= np.hypot(xx - ic[0], yy - ic[1]) > 110  # œil et bourrelet
L, a = clarte(Image.open(C / "reference_redressee.png"))
veine = (a[..., 0] > a[..., 1] * 1.25) & (a[..., 0] > 40)
veine = ndi.binary_dilation(veine, iterations=3)
zone_img = m & ~veine
ap = Image.open(C / "etape1_apercu_recale.png")
La, _ = clarte(ap)
zone_ap = m & (La > 14)
mi, ma = float(np.median(L[zone_img])), float(np.median(La[zone_ap]))
print(json.dumps({"image": round(mi, 1), "apercu": round(ma, 1), "ecart_pct": round(100 * (ma - mi) / mi, 1),
                  "px_image": int(zone_img.sum()), "px_apercu": int(zone_ap.sum())}))
