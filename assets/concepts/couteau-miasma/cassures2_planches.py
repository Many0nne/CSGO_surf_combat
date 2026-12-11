# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Lame (#694), cassures, reprise 1 : plan des éclats de C (ceux de B en jaune, ajouts de C en rouge) et planches
# sans éclats | B | C en gris, référence à côté de l'arme entière pour la logique seulement.
#   uv run cassures2_planches.py   → controle/cassures2_plan.png, cassures2_34.png, cassures2_vues.png, cassures2_gp.png
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
    Fp = ImageFont.truetype("arialbd.ttf", 16)
except OSError:
    F = Fp = ImageFont.load_default()
FOND = (12, 12, 14, 255)
NIVS = (("nue", "sans éclats"), ("R1B", "B"), ("R1C", "C"))


# Cette méthode permet de poser une image RGBA sur fond sombre, à une hauteur donnée, avec un titre.
def carte(chemin, t, h):
    im = Image.open(chemin).convert("RGBA")
    f = Image.new("RGBA", im.size, FOND)
    f.alpha_composite(im)
    f = f.convert("RGB").resize((round(im.width * h / im.height), h), Image.LANCZOS)
    d = ImageDraw.Draw(f)
    d.rectangle([0, 0, f.width, 34], fill=(0, 0, 0))
    d.text((8, 5), t, fill=(255, 230, 0), font=F)
    return f


# Cette méthode permet d'assembler des images côte à côte.
def cote(ims):
    h = max(i.height for i in ims)
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), h), (30, 30, 30))
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + 10
    return out


# Cette méthode permet d'empiler des lignes d'images.
def pile(lig):
    out = Image.new("RGB", (max(l.width for l in lig), sum(l.height for l in lig) + 10 * (len(lig) - 1)), (30, 30, 30))
    y = 0
    for l in lig:
        out.paste(l, (0, y))
        y += l.height + 10
    return out


JB = json.loads((ICI / "cassures" / "R1B" / "eclats.json").read_text(encoding="utf-8"))
JC = json.loads((ICI / "cassures" / "R1C" / "eclats.json").read_text(encoding="utf-8"))
fil = np.array(JC["fil"])
K, X0, Z1 = 230, -1.6, 0.9
W, H = int(3.0 * K), int(6.9 * K)
im = Image.new("RGB", (W, H), (36, 36, 40))
d = ImageDraw.Draw(im)
px = lambda p: ((p[0] - X0) * K, (Z1 - p[1]) * K)
d.polygon([px(p) for p in fil], fill=(90, 90, 95), outline=(200, 200, 200))
tabB = {e["table"]: e for e in JB["plan"]}
for e in JC["plan"]:
    col = (240, 200, 40) if e["table"] in tabB else (230, 60, 60)
    for q in np.array(e["contour"]):
        x, y = px(q)
        d.ellipse([x - 1, y - 1, x + 1, y + 1], fill=col)
    x, y = px((e["X"], e["Z"]))
    d.text((x + (-62 if e["X"] < 0 else 18), y - 9), str(e["n"]), fill=col, font=Fp)
d.rectangle([0, 0, W, 64], fill=(36, 36, 40))
d.text((10, 8), "Plan des éclats (C, vue de face)", fill=(255, 230, 0), font=F)
d.text((10, 38), "jaune : B et C ; rouge : C seulement", fill=(220, 220, 220), font=Fp)
lignes = ["n  bord         type      X      Z    L(B/C)     p(B/C)   vol"]
for e in JC["plan"]:
    b = tabB.get(e["table"])
    lb = f"{b['longueur']:.2f}" if b else " -  "
    pb = f"{b['profondeur']:.3f}" if b else "  -  "
    lignes.append(f"{e['n']:<2} {e['bord']:<11} {e['type']:<8} {e['X']:+.2f} {e['Z']:+.2f}  {lb}/{e['longueur']:.2f}  "
                  f"{pb}/{e['profondeur']:.3f}  {e['volumes']}")
tab = Image.new("RGB", (640, H), (24, 24, 26))
dt = ImageDraw.Draw(tab)
for i, l in enumerate(lignes):
    dt.text((10, 20 + 26 * i), l, fill=(230, 230, 230), font=Fp)
cote([im, tab]).save(C / "cassures2_plan.png")
ref = Image.open(ICI / "reference" / "miasma-reference.png").convert("RGB")
cote([ref.resize((round(ref.width * 1000 / ref.height), 1000))] + [carte(C / f"cassures_{n}_34.png", t, 1000) for n, t in NIVS]).save(C / "cassures2_34.png")
pile([cote([carte(C / f"cassures_{n}_{v}.png", f"{t}, {v}", 900) for v in ("face", "dos", "profil")]) for n, t in NIVS]).save(C / "cassures2_vues.png")
pile([cote([carte(C / f"cassures_{n}_{v}.png", f"{t}, {nv}", 600) for n, t in NIVS])
      for v, nv in (("gpE", "entaille"), ("gpF", "petits éclats"), ("gpC", "coin"))]).save(C / "cassures2_gp.png")
print("PLANCHES cassures2")
