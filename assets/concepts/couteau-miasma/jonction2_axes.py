# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 : repérage des bras de la chair G_E1 au-dessus de l'œil (axes, rayon, hauteur), dessinés sur
# la vue de face, pour choisir où les cordons du bas de la souche se raccordent.
#   uv run jonction2_axes.py
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

ICI = Path(__file__).parent
C = ICI / "controle"
A = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
oc = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
cad = json.loads((C / "jonction1_face_cadre.json").read_text(encoding="utf-8"))
k = cad["px_par_stud"]
uv, r, H, ar = A["uv"], A["r"], A["H"], A["ar"]
X, Z = uv[:, 0] + oc[0], uv[:, 1] + oc[2]
try:
    F = ImageFont.truetype("arial.ttf", 14)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de passer des studs (X, Z) aux pixels de la vue de face.
def px(x, z):
    return (cad["rx"] / 2 + (x - cad["cx"]) * k, cad["ry"] / 2 - (z - cad["cz"]) * k)


im = Image.open(C / "jonction1_face.png").convert("RGB")
d = ImageDraw.Draw(im)
for a, b in ar:
    if Z[a] > -1.0:
        d.line([px(X[a], Z[a]), px(X[b], Z[b])], fill=(0, 255, 0), width=1)
# composantes du graphe restreint au haut, et coupe à Z = -0,62 (bas de la souche)
sel = Z > -0.9
n = len(X)
g = coo_matrix((np.ones(len(ar)), (ar[:, 0], ar[:, 1])), shape=(n, n))
for zc in (-0.55, -0.62, -0.70):
    hits = []
    for a, b in ar:
        if (Z[a] - zc) * (Z[b] - zc) < 0:
            t = (zc - Z[a]) / (Z[b] - Z[a])
            hits.append((X[a] + t * (X[b] - X[a]), r[a] + t * (r[b] - r[a]), H[a] + t * (H[b] - H[a]),
                         np.degrees(np.arctan2(Z[b] - Z[a], X[b] - X[a]))))
    hits.sort()
    print(f"Z = {zc}:", [(round(x, 3), round(rr, 4), round(h, 4), round(an)) for x, rr, h, an in hits])
    for x, rr, h, an in hits:
        p = px(x, zc)
        d.ellipse([p[0] - 3, p[1] - 3, p[0] + 3, p[1] + 3], outline=(255, 0, 0))
        if zc == -0.62:
            d.text((p[0] + 4, p[1] - 16), f"{x:+.2f}", fill=(255, 255, 0), font=F)
print("r global : min", r.min(), "med", np.median(r), "max", r.max(), "; H med", np.median(H), "max", H.max())
im.save(C / "jonction2_axes_face.png")
