# /// script
# dependencies = ["pillow"]
# ///
# Lame (#694), cassures, arrêt B : planches sans éclats | B, en couleur (toutes les matières) puis en gris : arme entière
# au 3/4 (référence à côté pour la logique), face, dos, profil, et les trois gros plans (entaille, petits éclats, coin).
#   uv run cassures3_planches.py   → controle/cassures3_34.png, cassures3_vues.png, cassures3_gp.png
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
FOND = (12, 12, 14, 255)
NIVS = (("nue", "sans éclats"), ("R2B", "B"))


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


ref = Image.open(ICI / "reference" / "miasma-reference.png").convert("RGB")
cote([ref.resize((round(ref.width * 1000 / ref.height), 1000))]
     + [carte(C / f"cassures_{n}_34_co.png", f"{t}, couleur", 1000) for n, t in NIVS]
     + [carte(C / f"cassures_{n}_34.png", f"{t}, gris", 1000) for n, t in NIVS]).save(C / "cassures3_34.png")
pile([cote([carte(C / f"cassures_{n}_{v}{s}.png", f"{t}, {v}, {ts}", 900) for v in ("face", "dos", "profil")])
      for s, ts in (("_co", "couleur"), ("", "gris")) for n, t in NIVS]).save(C / "cassures3_vues.png")
pile([cote([carte(C / f"cassures_nue_{v}_co.png", f"sans éclats, {nv}", 600),
            carte(C / f"cassures_R2B_{v}_co.png", f"B, {nv}, couleur", 600),
            carte(C / f"cassures_R2B_{v}.png", f"B, {nv}, gris", 600)])
      for v, nv in (("gpE", "entaille"), ("gpF", "petits éclats"), ("gpC", "coin"))]).save(C / "cassures3_gp.png")
print("PLANCHES cassures3")
