# /// script
# dependencies = ["pillow"]
# ///
# Étape 2, reprise 1 (#694) : vignettes des scans de pierre à l'échelle prévue sur la lame, à côté d'un recadrage de la
# face de l'image (même surface en studs, même taille d'affichage).
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
S = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
TUILE = 1.5  # studs par répétition du scan sur la lame
ref = Image.open(C / "reference_redressee.png").convert("RGB")
# face sans veines : haut de la corne et bande gauche de la lame (px de l'image redressée)
x0, y0, w, h = 296, 300, 70, 160
cadre = ref.crop((x0, y0, x0 + w, y0 + h))
H_AFF = 640
try:
    F = ImageFont.truetype("arial.ttf", 20)
except OSError:
    F = ImageFont.load_default()
vign = [("image (face, %.2f × %.2f stud)" % (w * S, h * S), cadre)]
for nom in ("dark_rock", "rock_face_04", "rock_surface", "rock_01", "rock_face_03"):
    im = Image.open(ICI / "scans" / nom / f"{nom}_diff_2k.png").convert("RGB")
    k = im.width / TUILE  # px de carte par stud
    vign.append((nom, im.crop((200, 200, 200 + round(w * S * k), 200 + round(h * S * k)))))
# structure seule : niveaux de gris, clarté médiane ramenée à celle de l'image (la teinte sera recalée sur la lame)
from PIL import ImageStat  # noqa: E402

med_ref = ImageStat.Stat(cadre.convert("L")).median[0]
vign = [(t_, im if i == 0 else im.convert("L").point(
    lambda v, k_=med_ref / max(ImageStat.Stat(im.convert("L")).median[0], 1): min(255, v * k_)).convert("RGB"))
        for i, (t_, im) in enumerate(vign)]
out = []
for t, im in vign:
    im = im.resize((round(im.width * H_AFF / im.height), H_AFF), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 26], fill=(0, 0, 0))
    d.text((4, 2), t, fill=(255, 255, 255), font=F)
    out.append(im)
pl = Image.new("RGB", (sum(i.width for i in out) + 10 * (len(out) - 1), H_AFF), (30, 30, 30))
x = 0
for im in out:
    pl.paste(im, (x, 0))
    x += im.width + 10
pl.save(C / "etape2r1_scans_vignettes_gris.png")
print("ok", pl.size)
