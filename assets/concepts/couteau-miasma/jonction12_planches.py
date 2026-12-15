# /// script
# dependencies = ["pillow"]
# ///
# Jonction (#694), étape 2 reprise 12 : planches J11 (avant) | J12 (sans la référence), par vue : en couleur (matière de la chair)
# puis en gris. Vues : oeilmanche, ramif, 34, 34z, dos, profil.
#   uv run jonction12_planches.py   → controle/jonction12_<vue>.png
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

C = Path(__file__).parent / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 24)
except OSError:
    F = ImageFont.load_default()
FOND = (12, 12, 14, 255)
NOMS = {"oeilmanche": "de l'œil au manche, face", "ramif": "ramification, face", "pointe": "départ à la paupière", "34": "3/4 arme entière",
        "34z": "jonction au 3/4", "dos": "dos", "profil": "profil droit", "profilg": "profil gauche"}


# Cette méthode permet de poser une image RGBA sur le fond sombre avec un titre.
def carte(chemin, t, h):
    im = Image.open(chemin).convert("RGBA")
    f = Image.new("RGBA", im.size, FOND)
    f.alpha_composite(im)
    f = f.convert("RGB").resize((round(im.width * h / im.height), h), Image.LANCZOS)
    d = ImageDraw.Draw(f)
    d.rectangle([0, 0, f.width, 36], fill=(0, 0, 0))
    d.text((8, 5), t, fill=(255, 230, 0), font=F)
    return f


for vue, titre in NOMS.items():
    lignes = []
    for mode, tm in (("co", "couleur"), ("wb", "gris")):
        ims = [carte(C / f"jonction8_{v}_{mode}_{vue}.png", f"{'J11 (avant)' if v == 'J11' else v}, {tm}", 800)
               for v in ("J11", "J12") if (C / f"jonction8_{v}_{mode}_{vue}.png").exists()]
        if not ims:
            continue
        l_ = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), 800), (30, 30, 30))
        x = 0
        for i in ims:
            l_.paste(i, (x, 0))
            x += i.width + 10
        lignes.append(l_)
    if not lignes:
        continue
    out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10 * (len(lignes) - 1)), (30, 30, 30))
    y = 0
    for l_ in lignes:
        out.paste(l_, (0, y))
        y += l_.height + 10
    out.save(C / f"jonction12_{vue}.png")
    print("PLANCHE", vue, titre)
