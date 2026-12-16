# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 3, arrêt B : axes de l'élément continu paupière → manche, posés dans le plan de la
# chair (u = X − X_œil, v = Z − Z_œil), recalés sur NOTRE paupière (G_E1) et lus sur l'image redressée.
# - Tige depuis la pointe haute de la paupière, dédoublée autour de F1 (0,14 × 0,18 sur l'image), nœud au pied du manche.
# - Deux arcades depuis les épaules de la paupière : à gauche jusqu'à la griffe basse, à droite jusqu'à l'empattement.
# - Éventail de 5 côtes fines entre la tige et l'arcade gauche, sous F1.
# - Branches : griffe haute, griffe basse, empattement (pointes sur la lame).
# Largeurs : celles de l'image × (largeur de notre pointe de paupière / celle de l'image), puis rendues monotones par
# chair4.py depuis la paupière. Les brins sur la bande sont dans jonction3_brins.py (second objet).
#   uv run jonction3_axes.py          → jonction/J3/axes.json, controle/jonction3_axes_face.png
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
D = ICI / "jonction" / "J3"
D.mkdir(parents=True, exist_ok=True)
RP = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
OC = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
KX = 1.17  # élargissement de la face (3/4 de l'image → face), comme la lame
# recalage vertical : pointe de notre paupière (v 0,55) ↔ pointe de l'image (Z −0,638) ; haut de notre lame sur l'axe
# (Z −0,04, v 1,325) ↔ jonction de l'image (Z 0)
V_TIP, Z_TIP_IMG, V_TOP = 0.55, -0.638, 1.325
KV = (V_TOP - V_TIP) / (0.0 - Z_TIP_IMG)
K_W = 0.11 / 0.095  # largeur de notre pointe de paupière / celle de l'image


# Cette méthode permet de passer d'un point de l'image redressée (px) au plan de la chair (u, v).
def uv(x, y):
    X = (x - XA) * S * KX
    z = (YJ - y) * S
    return (X - OC[0], V_TIP + (z - Z_TIP_IMG) * KV)


# éléments en px de l'image redressée : (x, y, largeur px image, relief visé en studs) ; le premier point est la racine
# (sur la paupière) sauf pour les branches, qui partent d'un nœud nommé
EL = {
    "tige": [(443.0, 418, 13.6, 0.024), (443.5, 405, 12.6, 0.023), (443.5, 391, 12.0, 0.022), (443.8, 376, 11.6, 0.021),
             (443.8, 362, 11.4, 0.020), (443.5, 355, 11.4, 0.020)],
    "F1 bord gauche": [(443.5, 355, 6.0, 0.019), (436.0, 351, 6.0, 0.018), (430.0, 341, 5.7, 0.018),
                       (429.5, 331, 5.7, 0.018), (432.0, 322, 5.7, 0.018), (440.0, 318, 5.7, 0.018)],
    "F1 bord droit": [(443.5, 355, 6.0, 0.019), (452.0, 351, 6.0, 0.018), (457.0, 341, 5.7, 0.018),
                      (457.5, 331, 5.7, 0.018), (454.0, 322, 5.7, 0.018), (447.0, 318, 5.7, 0.018)],
    "arcade gauche": [(428.0, 446, 14.0, 0.034), (414.0, 425, 13.0, 0.032), (402.0, 400, 12.0, 0.030),
                      (395.0, 375, 11.0, 0.028), (393.5, 352, 10.5, 0.027), (397.0, 332, 10.0, 0.026),
                      (402.0, 322, 9.5, 0.025)],
    "arcade droite": [(460.0, 446, 14.0, 0.034), (469.0, 425, 13.0, 0.032), (473.0, 400, 12.0, 0.030),
                      (471.0, 375, 11.0, 0.028), (466.0, 352, 10.5, 0.027), (463.0, 332, 10.0, 0.026),
                      (461.0, 322, 9.5, 0.025)],
    "cote 1": [(436.0, 428, 4.8, 0.016), (437.5, 400, 4.2, 0.015), (438.5, 372, 3.8, 0.014), (439.5, 357, 3.4, 0.013)],
    "cote 2": [(430.5, 431, 4.8, 0.016), (432.0, 400, 4.2, 0.015), (434.5, 372, 3.8, 0.014), (437.0, 357, 3.4, 0.013)],
    "cote 3": [(425.0, 434, 4.6, 0.016), (427.0, 402, 4.0, 0.015), (431.0, 374, 3.6, 0.014), (435.5, 359, 3.2, 0.013)],
    "cote 4": [(419.5, 437, 4.4, 0.016), (421.5, 405, 3.8, 0.015), (427.5, 377, 3.4, 0.014), (434.0, 361, 3.0, 0.013)],
    "cote 5": [(414.5, 440, 4.2, 0.016), (416.5, 409, 3.6, 0.015), (424.0, 381, 3.2, 0.014), (432.5, 364, 2.8, 0.013)],
}
# nœud au pied du manche (où les bords de F1 se rejoignent) et nœuds des arcades
NOEUDS = {"N": (443.5, 318.0, 12.5), "Ng": (402.0, 322.0, 9.5), "Nd": (461.0, 322.0, 9.5)}
BRANCHES = {  # partent d'un nœud, s'effilent jusqu'à la pointe
    "lien gauche": ("N", [(434.0, 318, 7.5, 0.017), (418.0, 320, 7.5, 0.017), (402.0, 322, 7.5, 0.017)]),
    "lien droit": ("N", [(452.0, 318, 7.5, 0.017), (461.0, 322, 7.5, 0.017)]),
    "griffe haute": ("Ng", [(402.0, 318, 7.5, 0.018), (392.0, 310, 7.0, 0.017), (378.0, 304, 5.5, 0.015),
                            (368.0, 304.5, 4.0, 0.012), (363.8, 306, 2.5, 0.008), (362.0, 310, 1.5, 0.005)]),
    "griffe basse": ("Ng", [(400.0, 324, 8.0, 0.020), (390.0, 330, 7.0, 0.018), (382.0, 336, 5.0, 0.014),
                            (376.0, 340, 3.0, 0.009), (373.5, 343, 1.5, 0.005)]),
    "empattement": ("Nd", [(463.0, 324, 8.5, 0.020), (468.0, 332, 7.5, 0.018), (472.0, 339, 6.0, 0.015),
                           (477.0, 346, 4.0, 0.011), (482.2, 353.4, 1.5, 0.005)]),
}
F1 = (443.5, 336.5, 20.0, 26.0)

out = {"elements": {}, "branches": {}, "noeuds": {}, "K_W": K_W, "KV": KV, "KX": KX}
for nom, pts in EL.items():
    out["elements"][nom] = [list(uv(x, y)) + [w * S * K_W * KX, h] for x, y, w, h in pts]
for nom, (nd, pts) in BRANCHES.items():
    out["branches"][nom] = {"depuis": nd, "pts": [list(uv(x, y)) + [w * S * K_W * KX, h] for x, y, w, h in pts]}
for nom, (x, y, w) in NOEUDS.items():
    out["noeuds"][nom] = list(uv(x, y)) + [w * S * K_W * KX]
out["F1"] = list(uv(F1[0], F1[1])) + [F1[2] * S * KX * K_W, F1[3] * S * KV]
(D / "axes.json").write_text(json.dumps(out, indent=1), encoding="utf-8")

# contrôle sur la vue de face de l'étape 1 : bras actuels de G_E1 (vert), nouveaux axes (couleurs), couloir remplacé
cad = json.loads((C / "jonction1_face_cadre.json").read_text(encoding="utf-8"))
k = cad["px_par_stud"]
P = lambda u, v: (cad["rx"] / 2 + (u + OC[0] - cad["cx"]) * k, cad["ry"] / 2 - (v + OC[2] - cad["cz"]) * k)  # noqa: E731
im = Image.open(C / "jonction1_face.png").convert("RGBA")
fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
fond.alpha_composite(im)
cq = Image.new("RGBA", im.size, (0, 0, 0, 0))
d = ImageDraw.Draw(cq)
A = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
for a, b in A["ar"]:
    if A["uv"][a, 1] > 0.3:
        d.line([P(*A["uv"][a]), P(*A["uv"][b])], fill=(0, 255, 0, 200), width=2)
COUL = {"tige": (255, 120, 0), "F1": (255, 200, 0), "arcade": (255, 60, 160), "cote": (0, 220, 255)}
for nom, pts in out["elements"].items():
    c = next(v for kk, v in COUL.items() if nom.startswith(kk))
    for (u0, v0, w0, _), (u1, v1, w1, _) in zip(pts[:-1], pts[1:]):
        d.line([P(u0, v0), P(u1, v1)], fill=c + (230,), width=max(1, int(round((w0 + w1) / 2 * k))))
for nom, b in out["branches"].items():
    pts = b["pts"]
    for (u0, v0, w0, _), (u1, v1, w1, _) in zip(pts[:-1], pts[1:]):
        d.line([P(u0, v0), P(u1, v1)], fill=(255, 255, 0, 230), width=max(1, int(round((w0 + w1) / 2 * k))))
for nom, (u, v, w) in out["noeuds"].items():
    c = P(u, v)
    d.ellipse([c[0] - w * k / 2, c[1] - w * k / 2, c[0] + w * k / 2, c[1] + w * k / 2], fill=(255, 120, 0, 230))
fond.alpha_composite(cq)
fond.convert("RGB").save(C / "jonction3_axes_face.png")
print("AXES", {k_: len(v) for k_, v in out["elements"].items()}, "K_W", round(K_W, 3), "KV", round(KV, 3))
