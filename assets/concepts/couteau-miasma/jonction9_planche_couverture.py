# /// script
# dependencies = ["pillow"]
# ///
# Jonction (#694), étape 2 reprise 9 : planche de la ligne manche / lame cachée, par vue, pour chaque variante donnée :
# rendu gris de la vue, points de la ligne en vert (cachés par une veine) ou en rouge (nus), part cachée et plus long
# segment nu en titre (jonction9_couverture.py).
#   uv run jonction9_planche_couverture.py J8A J9   → controle/jonction9_couverture.png
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
VUES = ["face", "34", "dos", "profil_droit", "profil_gauche"]
H = 600
lignes = []
for V in sys.argv[1:] or ["J8A", "J9"]:
    res = json.loads((ICI / "jonction" / V / "couverture.json").read_text(encoding="utf-8"))
    ims = []
    for vue in VUES:
        r = res[vue]
        im = Image.open(C / f"jonction9_{V}_couv_{vue}.png").convert("RGBA")
        fond = Image.new("RGBA", im.size, (12, 12, 14, 255))
        fond.alpha_composite(im)
        d = ImageDraw.Draw(fond)
        k = max(2, im.width // 300)
        for x, y, e in r["points"]:
            d.ellipse([x - k, y - k, x + k, y + k], fill=(40, 220, 60) if e == "cache" else (240, 30, 30))
        if vue == "34":  # gros plan de la jonction dans l'arme entière (boîte des points)
            xs, ys = [p[0] for p in r["points"]], [p[1] for p in r["points"]]
            m = 0.6 * (max(xs) - min(xs))
            fond = fond.crop((int(min(xs) - m), int(min(ys) - m), int(max(xs) + m), int(max(ys) + m)))
        fond = fond.convert("RGB")
        fond = fond.resize((round(fond.width * H / fond.height), H), Image.LANCZOS)
        d = ImageDraw.Draw(fond)
        d.rectangle([0, 0, fond.width, 58], fill=(0, 0, 0))
        d.text((6, 4), f"{V} {vue}", fill=(255, 230, 0), font=F)
        d.text((6, 30), f"cachée {r['part_cachee'] * 100:.0f} %, nu max {r['plus_long_segment_nu']:.3f}",
               fill=(255, 255, 255), font=F)
        ims.append(fond)
    l_ = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), H), (30, 30, 30))
    x = 0
    for i in ims:
        l_.paste(i, (x, 0))
        x += i.width + 10
    lignes.append(l_)
out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10 * (len(lignes) - 1)), (30, 30, 30))
y = 0
for l_ in lignes:
    out.paste(l_, (0, y))
    y += l_.height + 10
out.save(C / "jonction9_couverture.png")
print("PLANCHE couverture", out.size)
