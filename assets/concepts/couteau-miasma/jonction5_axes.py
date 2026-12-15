# /// script
# dependencies = ["numpy"]
# ///
# Jonction (#694), étape 2 reprise 5 : le TRONC dans la chair (plan u = X − X_œil, v = Z − Z_œil), lu par chair4.py.
# Quatre cordons épais et sombres qui montent côte à côte dans l'emprise des deux traits rouges de l'utilisateur, des
# épaules de la paupière (v 0,40, u −0,22 et +0,22, relief 0,06) jusqu'au bas de la souche (v 1,10, Z −0,265), en se
# resserrant (emprise 0,59 → 0,25), larges de 0,14-0,15 au départ (ils se touchent) à 0,085-0,09 : sillons francs entre eux. Les deux cordons
# extérieurs sont les « arcades » où se rattachent les bras latéraux de la chair. La souche, au-dessus, est un objet à
# part (jonction5_souche.py).
#   uv run jonction5_axes.py   → jonction/J5/axes.json
import json
from pathlib import Path

ICI = Path(__file__).parent
D = ICI / "jonction" / "J5"
D.mkdir(parents=True, exist_ok=True)
V = [0.40, 0.55, 0.70, 0.85, 0.98, 1.10]
CORDONS = {  # u par hauteur, largeur départ → fin, relief départ → fin
    "arcade gauche": ([-0.220, -0.185, -0.150, -0.110, -0.080, -0.055], (0.150, 0.090), (0.062, 0.058)),
    "cordon gauche": ([-0.075, -0.065, -0.050, -0.030, -0.012, 0.005], (0.140, 0.085), (0.060, 0.056)),
    "cordon droit": ([0.075, 0.075, 0.075, 0.075, 0.072, 0.068], (0.140, 0.085), (0.060, 0.056)),
    "arcade droite": ([0.225, 0.205, 0.185, 0.165, 0.145, 0.130], (0.150, 0.090), (0.062, 0.058)),
}
el = {}
for nom, (us, (w0, w1), (h0, h1)) in CORDONS.items():
    el[nom] = [[u, v, w0 + (w1 - w0) * k / (len(V) - 1), h0 + (h1 - h0) * k / (len(V) - 1)] for k, (u, v) in
               enumerate(zip(us, V))]
out = {"elements": el, "branches": {}, "noeuds": {}, "drapeaux": {k: {"param": True} for k in el}}
(D / "axes.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
print("AXES J5", {k: (round(v[0][0], 3), round(v[-1][0], 3)) for k, v in el.items()})
