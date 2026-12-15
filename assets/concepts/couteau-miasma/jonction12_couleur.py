# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 12 : RVB médian (rendu couleur de face, vue « ramif ») des quatre branches de chair
# juste sous la ligne et du collier juste au-dessus, au même X (point de contact). Caméra orthographique centrée en
# (0 ; 0,08), cadre 1,0, 900 × 900 (jonction8_rendu.py).
#   uv run jonction12_couleur.py J11 J12   → jonction/<V>/couleur_contact.json
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ICI = Path(__file__).parent
HL = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))["haut_lame"]
for V in sys.argv[1:] or ["J11", "J12"]:
    im = np.asarray(Image.open(ICI / "controle" / f"jonction8_{V}_co_ramif.png").convert("RGBA")).astype(float)
    res = {}
    for x in (-0.13, -0.045, 0.045, 0.13):
        zt = float(np.interp(x, HL["X"], HL["Z"]))
        px = int(round(450 + x * 900))
        out = {}
        for nom, z in (("branche_chair", zt - 0.035), ("collier", zt + 0.035)):
            py = int(round(450 - (z - 0.08) * 900))
            w = im[py - 5:py + 6, px - 5:px + 6]
            w = w[w[..., 3] > 200][:, :3]
            out[nom] = np.median(w, axis=0).round(0).tolist() if len(w) else None
        res[str(x)] = out
    b = np.median([v["branche_chair"] for v in res.values() if v["branche_chair"]], axis=0)
    c = np.median([v["collier"] for v in res.values() if v["collier"]], axis=0)
    res["median"] = {"branche_chair": b.round(0).tolist(), "collier": c.round(0).tolist(),
                     "ecart_RVB": (c - b).round(0).tolist()}
    (ICI / "jonction" / V / "couleur_contact.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
    print("COULEUR", V, json.dumps(res["median"]))
