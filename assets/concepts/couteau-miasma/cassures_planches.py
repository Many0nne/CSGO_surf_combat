# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Lame (#694), cassures, arrêt A : plan numéroté des éclats (contour de face de la lame, éclats de B en rouge et ceux
# de A en jaune) et planches A | B en gris, avec la référence à côté pour la logique seulement.
#   uv run cassures_planches.py   → controle/cassures_plan.png, cassures_34.png, cassures_vues.png, cassures_gp.png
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
REF = ICI / "reference" / "miasma-reference.png"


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


# ── plan ──
JA = json.loads((ICI / "cassures" / "A" / "eclats.json").read_text(encoding="utf-8"))
JB = json.loads((ICI / "cassures" / "B" / "eclats.json").read_text(encoding="utf-8"))
fil = np.array(JB["fil"])
K, X0, Z1 = 230, -1.6, 0.8
W, H = int(3.0 * K), int(6.8 * K)
im = Image.new("RGB", (W, H), (36, 36, 40))
d = ImageDraw.Draw(im)
px = lambda p: ((p[0] - X0) * K, (Z1 - p[1]) * K)
d.polygon([px(p) for p in fil], fill=(90, 90, 95), outline=(200, 200, 200))
tabA = {e["table"] for e in JA["plan"]}
for e in JB["plan"]:
    col = (240, 200, 40) if e["table"] in tabA else (230, 60, 60)
    d.polygon([px(p) for p in e["contour"]], outline=col)
    x, y = px((e["X"], e["Z"]))
    dx = -60 if e["X"] < 0 else 18
    d.text((x + dx, y - 9), str(e["n"]), fill=col, font=Fp)
d.text((10, 10), "Plan des éclats (vue de face)", fill=(255, 230, 0), font=F)
d.text((10, 40), "jaune : A et B ; rouge : B seulement", fill=(220, 220, 220), font=Fp)
lignes = ["n  bord          type      X      Z    L(A/B)      p(A/B)"]
dA = {e["table"]: e for e in JA["plan"]}
for e in JB["plan"]:
    a = dA.get(e["table"])
    la = f"{a['longueur']:.2f}" if a else "  - "
    pa = f"{a['profondeur']:.3f}" if a else "  -  "
    lignes.append(f"{e['n']:<2} {e['bord']:<12} {e['type']:<8} {e['X']:+.2f} {e['Z']:+.2f}  {la}/{e['longueur']:.2f}  {pa}/{e['profondeur']:.3f}")
tab = Image.new("RGB", (620, H), (24, 24, 26))
dt = ImageDraw.Draw(tab)
for i, l in enumerate(lignes):
    dt.text((10, 20 + 26 * i), l, fill=(230, 230, 230), font=Fp)
cote([im, tab]).save(C / "cassures_plan.png")
# ── planches ──
ref = Image.open(REF).convert("RGB")
cote([ref.resize((round(ref.width * 1000 / ref.height), 1000)), carte(C / "cassures_nue_34.png", "sans éclats", 1000),
      carte(C / "cassures_A_34.png", "A, léger", 1000), carte(C / "cassures_B_34.png", "B, marqué", 1000)]).save(C / "cassures_34.png")
lig = []
for N, t in (("nue", "sans éclats"), ("A", "A, léger"), ("B", "B, marqué")):
    lig.append(cote([carte(C / f"cassures_{N}_{v}.png", f"{t}, {v}", 900) for v in ("face", "dos", "profil")]))
out = Image.new("RGB", (max(l.width for l in lig), sum(l.height for l in lig) + 20), (30, 30, 30))
y = 0
for l in lig:
    out.paste(l, (0, y))
    y += l.height + 10
out.save(C / "cassures_vues.png")
lig = [cote([carte(C / f"cassures_{N}_{v}.png", f"{t}, {v}", 600) for N, t in (("nue", "sans"), ("A", "A"), ("B", "B"))])
       for v in ("gp1", "gp2")]
out = Image.new("RGB", (max(l.width for l in lig), sum(l.height for l in lig) + 10), (30, 30, 30))
out.paste(lig[0], (0, 0))
out.paste(lig[1], (0, lig[0].height + 10))
out.save(C / "cassures_gp.png")
print("PLANCHES cassures")
