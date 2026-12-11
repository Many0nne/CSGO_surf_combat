# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Lame (#694), cassures, arrêt B : RVB médian du biseau poli, des faces de cassure et du plat sur les gros plans en
# couleur (cassures_<N>_<vue>_co.png), d'après le masque de matières (cassures_<N>_<vue>_masque.png : rouge = biseau
# poli, vert = cassure, bleu = plat), avec une marge de 3 pixels pour éviter les bords.
#   uv run cassures_mesures.py R2B   → cassures/<N>/couleurs.json
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
N = sys.argv[1] if len(sys.argv) > 1 else "R2B"
res = {}
tout = {"poli": [], "casse": [], "plat": []}
for vue in ("gpE", "gpF", "gpC"):
    m = np.asarray(Image.open(ICI / "controle" / f"cassures_{N}_{vue}_masque.png").convert("RGBA")).astype(int)
    c = np.asarray(Image.open(ICI / "controle" / f"cassures_{N}_{vue}_co.png").convert("RGBA")).astype(float)
    r = {}
    for nom, ch in (("poli", 0), ("casse", 1), ("plat", 2)):
        k = (m[..., ch] > 200) & (m[..., (ch + 1) % 3] < 50) & (m[..., (ch + 2) % 3] < 50) & (m[..., 3] > 200)
        k = ndi.binary_erosion(k, iterations=3) & (c[..., 3] > 200)
        px = c[k][:, :3]
        r[nom] = {"pixels": int(k.sum()), "rvb_median": np.median(px, axis=0).round(0).tolist() if len(px) else None,
                  "luminance_mediane": round(float(np.median(px @ [0.299, 0.587, 0.114])), 1) if len(px) else None}
        if len(px):
            tout[nom].append(px)
    res[vue] = r
res["ensemble"] = {k: {"rvb_median": np.median(np.concatenate(v), axis=0).round(0).tolist(),
                       "luminance_mediane": round(float(np.median(np.concatenate(v) @ [0.299, 0.587, 0.114])), 1)}
                   for k, v in tout.items() if v}
(ICI / "cassures" / N / "couleurs.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print("COULEURS", N, json.dumps(res["ensemble"]))
