# /// script
# dependencies = ["pillow"]
# ///
# Manche (#694), bandage, arrêt A : planches actuel | A | B en gris : manche face, dos, profil ; arme entière au 3/4
# avec le haut de la référence à côté (logique seulement) ; gros plan du raccord avec les veines de la jonction.
#   uv run bandage_planches.py <ref>   → controle/bandage_manche.png, bandage_34.png, bandage_raccord.png
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
REF = Path(sys.argv[1])
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
FOND = (12, 12, 14, 255)
VS = (("actuel", "actuel"), ("A", "A toile"), ("B", "B cuir"))


# Cette méthode permet de poser une image RGBA sur fond sombre, à une hauteur donnée, avec un titre.
def carte(im, t, h):
    im = im.convert("RGBA")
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


o = lambda v, vue: Image.open(C / f"bandage_{v}_{vue}.png")
pile([cote([carte(o(v, vue), f"{t}, {vue}", 800) for vue in ("face", "dos", "profil")]) for v, t in VS]).save(
    C / "bandage_manche.png")
ref = Image.open(REF).convert("RGB")
ref = ref.crop((0, 0, ref.width, ref.height // 2))
cote([carte(ref, "référence (logique)", 900)] + [carte(o(v, "34"), t, 900) for v, t in VS]).save(C / "bandage_34.png")
cote([carte(ref, "référence (logique)", 900)] + [carte(o(v, "34m"), f"{t}, manche 3/4", 900) for v, t in VS]).save(
    C / "bandage_34m.png")
cote([carte(o(v, "raccord"), f"{t}, raccord", 700) for v, t in VS]).save(C / "bandage_raccord.png")
print("PLANCHES bandage")
