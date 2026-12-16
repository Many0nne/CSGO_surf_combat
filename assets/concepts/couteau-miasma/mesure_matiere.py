# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Étape 2 (#694) : couleur médiane de la face et des arêtes, sur l'image redressée et sur des rendus 3/4 recalés.
# Face = intérieur de la silhouette (hors veines, œil, poignée, bande de bord) ; arêtes = bande de 2 à 7 px à
# l'intérieur du contour, hors poignée et fumée verte. Usage : uv run mesure_matiere.py [rendu_recale.png ...]
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

C = Path(__file__).parent / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
m0 = np.load(C / "masque_redresse.npy")
yy, xx = np.mgrid[0 : m0.shape[0], 0 : m0.shape[1]]
ic = rp["iris_c"]
hors = (yy < rp["y_jonction"] + 15) | (np.hypot(xx - ic[0], yy - ic[1]) < 110)


# Cette méthode permet de calculer les médianes RVB (face, arêtes) d'une image recalée sur l'image redressée.
def mesure(chemin, masque=None):
    a = np.asarray(Image.open(chemin).convert("RGB")).astype(float)
    m = m0 if masque is None else masque
    veine = (a[..., 0] > a[..., 1] * 1.25) & (a[..., 0] > 40)
    vert = a[..., 1] > a[..., 0] * 1.15
    exclu = ndi.binary_dilation(veine | vert, iterations=3) | hors
    face = ndi.binary_erosion(m, iterations=8) & ~exclu
    bord = ndi.binary_erosion(m, iterations=2) & ~ndi.binary_erosion(m, iterations=7) & ~exclu
    return {"face": [round(float(v), 1) for v in np.median(a[face], axis=0)],
            "aretes": [round(float(v), 1) for v in np.median(a[bord], axis=0)],
            "aretes_p75": [round(float(v), 1) for v in np.percentile(a[bord], 75, axis=0)]}


res = {"image": mesure(C / "reference_redressee.png")}
for f in sys.argv[1:]:
    al = np.asarray(Image.open(f).convert("L")) > 14
    res[Path(f).stem] = mesure(f, m0 & al)
print(json.dumps(res))
