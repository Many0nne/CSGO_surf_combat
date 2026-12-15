# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Reprise 14 (#694) : coin haut droit. En 3/4 recalé, pour chaque colonne de la ligne claire relevée sur l'image,
# position du haut de la silhouette et de l'arête plat/tranchant du dessus (fin du masque « poli » sous la silhouette),
# comparées à la ligne claire. Usage : uv run mesure_r14.py <variante> (lit controle/etape1r11_<v>_poli.png).
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
W, H0 = 864, 1152
H = int(rp["y_top"] + L / rp["s"] + 40)
LIGNE = np.array([[463, 371], [481, 375], [501, 381], [521, 387], [535, 389], [551, 388], [567, 385],
                  [583, 379], [596, 369.6]], float)


# Cette méthode permet de recaler un rendu (RVBA) à l'échelle de l'image ; renvoie la luminance et l'alpha.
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
    return a[..., :3].mean(axis=2), a[..., 3] > 127


v = sys.argv[1]
PRE = sys.argv[2] if len(sys.argv) > 2 else "etape1r11"
lum, al = recale(C / f"{PRE}_{v}_poli.png")
poli = lum > 128
res = {"colonnes": [], "ecarts": []}
for x, y_ref in LIGNE[1:-1]:  # points intérieurs (les extrémités sont la poignée et la pointe)
    x = int(round(x))
    col = al[300:430, x]
    if not col.any():
        continue
    y_s = 300 + int(np.argmax(col))
    pc = poli[y_s:430, x]
    # fin du premier bloc « poli » sous la silhouette = arête plat/tranchant
    debut = int(np.argmax(pc)) if pc.any() else 0
    fin_rel = debut + int(np.argmax(~pc[debut:])) if (~pc[debut:]).any() else len(pc)
    y_a = y_s + fin_rel
    res["colonnes"].append({"x": x, "silhouette": y_s, "arete": y_a, "ligne_image": y_ref})
    res["ecarts"].append(y_a - y_ref)
e = np.abs(res["ecarts"])
res["arete_ecart_moyen"] = round(float(e.mean()), 1)
res["arete_ecart_max"] = round(float(e.max()), 1)
print(json.dumps(res))
