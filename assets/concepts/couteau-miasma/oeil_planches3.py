# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Cette méthode permet d'assembler les planches de l'œil étape 3 (#694) : arme au 3/4 (regard caméra) avec zoom ×3,
# gros plans REF | R1 | C | A | B (face et rasant), poses de A.
# uv run oeil_planches3.py arme <rendu34> [<rendu34> ...] | gros | poses <variante>
import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W = ref.width
H = int(rp["y_top"] + L / rp["s"] + 40)
T = 400
try:
    F = ImageFont.truetype("arialbd.ttf", 24)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image (même code que planches_r17).
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (L / rp["s"]) / (rb - rt)
    cx = xs[ys < rt + 12].mean()
    rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
    fond = Image.new("RGBA", (W, H), (10, 10, 12, 255))
    fond.alpha_composite(rs, (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k)))
    return fond.convert("RGB")


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 36], fill=(0, 0, 0))
    d.text((8, 4), t, fill=(255, 230, 0), font=F)
    return im


# Cette méthode permet d'assembler des images côte à côte.
def planche(ims):
    out = Image.new("RGB", (sum(i.width for i in ims) + 10 * (len(ims) - 1), max(i.height for i in ims)), (30, 30, 30))
    x = 0
    for im in ims:
        out.paste(im, (x, 0))
        x += im.width + 10
    return out


# Cette méthode permet d'empiler des lignes d'images.
def pile(lignes):
    out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 10 * (len(lignes) - 1)),
                    (30, 30, 30))
    y = 0
    for l in lignes:
        out.paste(l, (0, y))
        y += l.height + 10
    return out


# Cette méthode permet de charger un rendu carré à la taille de case.
def case(nom):
    return Image.open(C / f"{nom}.png").convert("RGB").resize((T, T), Image.LANCZOS)


# Cette méthode permet de recadrer la référence ×4 au cadrage des gros plans (œil = 0,82 du cadre, centré).
def ref_case():
    # globe de la référence : rayon 200 px sur le recadrage ×4, soit 50 px sur l'image redressée (centre = iris_c) ;
    # gros plans à la focale 300 (comme oeil2r1_gros_plan) : globe = 0,82 × 300 / 479 = 0,514 du cadre
    ic = rp["iris_c"]
    m = 50 / (0.82 * 300 / 479)
    return ref.crop((round(ic[0] - m), round(ic[1] - m), round(ic[0] + m), round(ic[1] + m))).resize((T, T), Image.LANCZOS)


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "arme":
        # arguments : sortie, puis paires rendu:titre
        sortie = sys.argv[2]
        ref_h = Image.new("RGB", (W, H), (10, 10, 12))
        ref_h.paste(ref, (0, 0))
        ic = rp["iris_c"]
        bx = (round(ic[0]) - 110, round(ic[1]) - 110, round(ic[0]) + 110, round(ic[1]) + 110)
        Z = min(660, (H - 10 * (len(sys.argv) - 3)) // (len(sys.argv) - 2))  # zooms empilés à la hauteur de la planche
        bas = os.environ.get("ZOOM_BAS") == "1"  # chair 3B : un second zoom ×3 sur le bas de la lame
        bb = (round(ic[0]) - 110, round(ic[1]) + 110, round(ic[0]) + 110, round(ic[1]) + 330)
        if bas:
            Z = min(Z, (H - 10) // (2 * (len(sys.argv) - 2)))
        colonnes, zooms = [titre(ref_h, "image")], [titre(ref_h.crop(bx).resize((Z, Z), Image.LANCZOS), "image x3")]
        zb = [titre(ref_h.crop(bb).resize((Z, Z), Image.LANCZOS), "image, bas x3")]
        for arg in sys.argv[3:]:
            chemin, t = arg.split("=", 1)
            arme = recale(C / f"{chemin}.png")
            colonnes.append(titre(arme, t))
            zooms.append(titre(arme.crop(bx).resize((Z, Z), Image.LANCZOS), f"{t} x3"))
            zb.append(titre(arme.crop(bb).resize((Z, Z), Image.LANCZOS), f"{t}, bas x3"))
        z = pile(zooms) if not bas else planche([pile(zooms), pile(zb)])
        planche([planche(colonnes), z]).save(C / sortie)
    elif mode in ("gros", "nappe"):
        if mode == "gros":  # étape 3 : forces de vaisseaux
            noms = [("REF", None), ("R1", "oeil2_R1_{v}_centre"), ("C", "oeil2_O3C_{v}_centre"),
                    ("A", "oeil2_O3A_{v}_centre"), ("B", "oeil2_O3B_{v}_centre")]
            sortie = "oeil3_vaisseaux.png"
        else:  # étape 3 reprise 1 : nappe rouge du bord sur A
            noms = [("REF", None), ("A", "oeil2_O3A_{v}_centre"), ("N2", "oeil2_O3N2_{v}_centre"),
                    ("N1", "oeil2_O3N1_{v}_centre"), ("N3", "oeil2_O3N3_{v}_centre")]
            sortie = "oeil3r1_nappe.png"
        lignes = []
        for v in ("face", "rasant"):
            ims = [titre(ref_case() if n is None else case(n.format(v=v)), f"{t}, {v}" if n else t) for t, n in noms]
            lignes.append(planche(ims))
        pile(lignes).save(C / sortie)
    elif mode == "poses":
        v = sys.argv[2]
        sortie = sys.argv[3] if len(sys.argv) > 3 else "oeil3_poses.png"
        poses = [("centre", "centre"), ("haut", "haut 25°"), ("bas", "bas 25°"), ("gauche", "gauche 25°"),
                 ("droite", "droite 25°"), ("max", "droite 49° (max)")]
        ims = [titre(case(f"oeil2_{v}_face_{p}"), t) for p, t in poses]
        pile([planche(ims[:3]), planche(ims[3:])]).save(C / sortie)
    print("ok", mode)
