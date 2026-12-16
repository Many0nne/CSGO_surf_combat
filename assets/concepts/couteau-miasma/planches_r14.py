# /// script
# dependencies = ["numpy", "pillow", "scikit-image"]
# ///
# Reprise 14 (#694) : planches du coin haut droit. Sorties controle/etape1r11_* :
# coin_34_x3 (image | r13 | V1 | V2, Workbench 3/4 recalé), coin_face_x3 (r13 | V1 | V2), contours_V1 et contours_V2
# (silhouette, arête plat/tranchant, ligne claire relevée sur l'image), C2_34 (image | V1 | V2, Cycles) et C2_haut_x3.
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage import measure

ICI = Path(__file__).parent
C = ICI / "controle"
rp = json.loads((C / "releve.json").read_text(encoding="utf-8"))["repere"]
L = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["info"]["longueur_totale"]
ref = Image.open(C / "reference_redressee.png").convert("RGB")
W, H0 = ref.size
H = int(rp["y_top"] + L / rp["s"] + 40)
LIGNE = [(463, 371), (481, 375), (501, 381), (521, 387), (535, 389), (551, 388), (567, 385), (583, 379), (596, 369.6)]
try:
    F = ImageFont.truetype("arialbd.ttf", 30)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de recaler un rendu 3/4 (fond transparent) à l'échelle de l'image ; renvoie RVB et alpha.
def recale(chemin):
    r = Image.open(chemin).convert("RGBA")
    al = np.asarray(r)[..., 3] > 127
    ys, xs = np.nonzero(al)
    rt, rb = ys.min(), ys.max()
    k = (L / rp["s"]) / (rb - rt)
    cx = xs[ys < rt + 12].mean()
    rs = r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
    o = (round(rp["x_axe"] - cx * k), round(rp["y_top"] - rt * k))
    fond = Image.new("RGBA", (W, H), (10, 10, 12, 255))
    fond.alpha_composite(rs, o)
    a = Image.new("L", (W, H), 0)
    a.paste(rs.getchannel("A"), o)
    return fond.convert("RGB"), np.asarray(a) > 127


# Cette méthode permet de poser un titre sur une image.
def titre(im, t):
    im = im.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, im.width, 42], fill=(0, 0, 0))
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


K = 3
ref_h = Image.new("RGB", (W, H), (10, 10, 12))
ref_h.paste(ref, (0, 0))
x0, y0, x1, y1 = 440, 300, 640, 450


# Cette méthode permet de recadrer et d'agrandir ×K la zone du coin.
def zoom(im, box=(x0, y0, x1, y1)):
    return im.crop(box).resize(((box[2] - box[0]) * K, (box[3] - box[1]) * K), Image.LANCZOS)


wb = {v: recale(C / f"etape1r11_{v}_wb34.png") for v in ("r13", "V1", "V2")}
planche([titre(zoom(ref_h), "image")] + [titre(zoom(wb[v][0]), t) for v, t in
                                         (("r13", "r13 (refusé)"), ("V1", "V1 silhouette en arc"),
                                          ("V2", "V2 tranchant en croissant"))]).save(C / "etape1r11_coin_34_x3.png")
fbox = (440, 290, 720, 460)
planche([titre(zoom(Image.open(C / f"etape1r11_{v}_face.png").convert("RGB"), fbox), t) for v, t in
         (("r13", "face r13 (refusé)"), ("V1", "face V1"), ("V2", "face V2"))]).save(C / "etape1r11_coin_face_x3.png")
# contours : silhouette (rouge), arête plat/tranchant (cyan), ligne claire de l'image (jaune, points)
for v in ("V1", "V2"):
    _, al = recale(C / f"etape1r11_{v}_wb34.png")
    pl, _ = recale(C / f"etape1r11_{v}_poli.png")
    poli = (np.asarray(pl).mean(axis=2) > 128) & al
    big = zoom(ref_h)
    d = ImageDraw.Draw(big)
    for msk, col, w in ((al, (255, 50, 50), 3), (poli, (0, 230, 255), 2)):
        for cc in measure.find_contours(msk[y0:y1, x0:x1].astype(float), 0.5):
            if len(cc) > 20:
                d.line([(q[1] * K, q[0] * K) for q in cc], fill=col, width=w)
    pts = [((x - x0) * K, (y - y0) * K) for x, y in LIGNE]
    d.line(pts, fill=(255, 230, 0), width=2)
    for px_, py_ in pts:
        d.ellipse([px_ - 6, py_ - 6, px_ + 6, py_ + 6], outline=(255, 230, 0), width=3)
    d.rectangle([0, 0, big.width, 42], fill=(0, 0, 0))
    d.text((8, 4), f"{v} : rouge silhouette, cyan tranchant, jaune ligne claire de l'image", fill=(255, 255, 255),
           font=F)
    big.save(C / f"etape1r11_contours_{v}.png")
# Cycles C2
cy = {v: recale(C / f"etape1r11_{v}_C2_34.png")[0] for v in ("V1", "V2")}
planche([titre(ref_h, "image"), titre(cy["V1"], "V1 (C2)"), titre(cy["V2"], "V2 (C2)")]).save(C / "etape1r11_C2_34.png")
hb = (230, 250, 640, 480)
planche([titre(zoom(ref_h, hb), "image"), titre(zoom(cy["V1"], hb), "V1 (C2)"), titre(zoom(cy["V2"], hb), "V2 (C2)")]
        ).save(C / "etape1r11_C2_haut_x3.png")
print("ok")
