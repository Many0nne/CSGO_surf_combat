# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), reprise 5 : planche d'itération image ×3 | nous (Workbench) au même cadrage, et vue de face, après
# chaque retouche de la souche (jonction5_souche.py … rendu).
#   uv run jonction5_it_planche.py   → controle/jonction5_it.png
import json
from pathlib import Path

import numpy as np
from PIL import Image

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
zone = (int(rp["x_axe"] - 150), int(rp["y_jonction"] - 150), int(rp["x_axe"] + 150), int(rp["y_jonction"] + 130))
r = Image.open(C / "jonction5_it_34.png").convert("RGBA")
al = np.asarray(r)[..., 3] > 127
ys, xs = np.nonzero(al)
rt, rb = ys.min(), ys.max()
k = (L / rp["s"]) / (rb - rt)
cx = xs[ys < rt + 24].mean()
ox, oy = rp["x_axe"] - cx * k, rp["y_top"] - rt * k
boite = tuple(round(b) for b in ((zone[0] - ox) / k, (zone[1] - oy) / k, (zone[2] - ox) / k, (zone[3] - oy) / k))
f = Image.new("RGBA", r.size, (30, 30, 34, 255))
f.alpha_composite(r)
taille = ((zone[2] - zone[0]) * 2, (zone[3] - zone[1]) * 2)
nous = f.crop(boite).resize(taille, Image.LANCZOS).convert("RGB")
img = ref.crop(zone).resize(taille, Image.LANCZOS)
fa = Image.open(C / "jonction5_it_face.png").convert("RGBA")
ff = Image.new("RGBA", fa.size, (30, 30, 34, 255))
ff.alpha_composite(fa)
fa = ff.convert("RGB").resize((round(fa.width * taille[1] / fa.height), taille[1]))
out = Image.new("RGB", (taille[0] * 2 + fa.width + 20, taille[1]), (20, 20, 20))
out.paste(img, (0, 0))
out.paste(nous, (taille[0] + 10, 0))
out.paste(fa, (taille[0] * 2 + 20, 0))
out.save(C / "jonction5_it.png")
print("PLANCHE", out.size)
