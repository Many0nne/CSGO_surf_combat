# /// script
# dependencies = ["pillow", "numpy"]
# ///
# Manche (#694), bandage, arrêt B : planches avant (bandage actuel) | B en couleur (toutes les matières) : arme entière
# au 3/4 et manche au 3/4 rapproché (haut de la référence à côté), manche de face, de dos, des deux profils, raccord ;
# et mesures de couleur : RVB médian (sRGB 0-255) du plat du cuir, des tranches, de la pierre et de la chair, lus sur
# les rendus couleur à travers les masques de matière.
#   uv run bandage_planchesB.py <ref>   → controle/bandageB_34.png, bandageB_manche.png, bandageB_raccord.png,
#                                          bandage/B/couleurs.json
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
REF = Path(sys.argv[1])
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()
FOND = (12, 12, 14, 255)
VS = (("actuel", "avant"), ("B", "B cuir"))
PRE = "bandageB"
if len(sys.argv) > 2 and sys.argv[2] == "R1":  # finition : reprise 1 | finition
    VS, PRE = (("R1", "reprise 1"), ("B", "finition")), "bandageF"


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


o = lambda v, vue, suf="_co": Image.open(C / f"bandage_{v}_{vue}{suf}.png")
ref = Image.open(REF).convert("RGB")
ref = ref.crop((0, 0, ref.width, ref.height // 2))
cote([carte(ref, "référence (logique)", 900)] + [carte(o(v, "34"), t, 900) for v, t in VS]
     + [carte(o(v, "34m"), f"{t}, manche 3/4", 900) for v, t in VS]).save(C / f"{PRE}_34.png")
VUES = (("face", "face"), ("dos", "dos"), ("profil", "profil droit"), ("profilG", "profil gauche"))
pile([cote([carte(o(v, vue), f"{t}, {nv}", 800) for vue, nv in VUES]) for v, t in VS]).save(C / f"{PRE}_manche.png")
cote([carte(o(v, "raccord"), f"{t}, raccord", 700) for v, t in VS]).save(C / f"{PRE}_raccord.png")

# ── mesures de couleur ──
CLASSES = {"cuir_plat": (255, 0, 0), "lisere": (0, 255, 255), "tranches": (0, 255, 0), "pierre": (0, 0, 255),
           "chair": (255, 255, 0)}
# vignette : l'arme entière avant | B réduite à 160 px de haut (lit-on encore des lanières en biais ?)
vig = [carte(o(v, "34"), t, 900) for v, t in VS]
cote([i.resize((round(i.width * 160 / i.height), 160), Image.LANCZOS) for i in vig]).save(C / f"{PRE}_vignette.png")
mes = {}
for v, _ in VS:
    mes[v] = {}
    for vue in ("34", "face", "34m"):
        co = np.asarray(o(v, vue).convert("RGBA")).astype(float)
        mq = np.asarray(o(v, vue, "_masque").convert("RGBA")).astype(float)
        res = {}
        for nom, rgb in CLASSES.items():
            sel = (np.abs(mq[..., :3] - rgb).sum(-1) < 60) & (mq[..., 3] > 200) & (co[..., 3] > 200)
            res[nom] = [int(x) for x in np.median(co[sel][:, :3], axis=0)] if sel.sum() > 50 else None
            res[nom + "_pixels"] = int(sel.sum())
            if nom == "lisere" and sel.sum() > 50 and res.get("cuir_plat"):
                # part du liseré interrompue : pixels du rang de bord pas plus clairs que 1,15 × le plat
                lum = co[sel][:, :3].mean(-1)
                res["lisere_interrompu"] = round(float((lum < 1.15 * float(np.mean(res["cuir_plat"]))).mean()), 2)
        mes[v][vue] = res
(ICI / "bandage" / "B" / f"couleurs_{PRE}.json").write_text(json.dumps(mes, indent=1, ensure_ascii=False), encoding="utf-8")
print("PLANCHES", PRE, json.dumps(mes, ensure_ascii=False))
