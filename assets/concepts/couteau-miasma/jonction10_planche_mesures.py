# /// script
# dependencies = ["numpy", "pillow"]
# ///
# Jonction (#694), étape 2 reprise 10 : rayon de l'angle comblé sur les silhouettes (jonction10_mesures_vue.py) et
# planche des silhouettes J9 | J10. Dans chaque angle (flanc du manche / bord haut de la lame), on cherche le plus grand
# rayon r tel que tout le coin entre les deux bords et le quart de cercle de rayon r tangent aux deux soit de la matière
# (98 % des pixels noirs) : c'est le rayon du congé que forment les veines (0 : angle vif).
#   uv run jonction10_planche_mesures.py J9 J10   → controle/jonction10_silhouettes.png, jonction/<V>/angles.json
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
C = ICI / "controle"
HL = json.loads((ICI / "jonction" / "J3" / "manche.json").read_text(encoding="utf-8"))["haut_lame"]
HX, HZ = np.array(HL["X"]), np.array(HL["Z"])
PG, PD = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
try:
    F = ImageFont.truetype("arialbd.ttf", 22)
except OSError:
    F = ImageFont.load_default()


# Cette méthode permet de donner Z du haut de la lame à l'abscisse X (prolongé en ligne droite).
def ztop(x):
    return float(np.polyval(PG, x) if x < HX[0] else np.polyval(PD, x) if x > HX[-1] else np.interp(x, HX, HZ))


lignes = []
for V in sys.argv[1:] or ["J9", "J10"]:
    out = {}
    ims = []
    for vue in ("face", "dos"):
        im = np.asarray(Image.open(C / f"jonction10_{V}_sil_{vue}.png").convert("L")) < 128
        nu = np.asarray(Image.open(C / f"jonction10_{V}_silnu_{vue}.png").convert("L")) < 128  # sans les veines
        ry, rx = im.shape
        k = 0.8 / rx  # studs par pixel
        res_v = {}
        for sx_img, cote in ((-1, "gauche"), (1, "droite")):  # côté de l'image
            # contour nu : flanc du manche (dernier pixel noir depuis l'axe, à mi-hauteur du manche visible) et haut de
            # la lame colonne par colonne (premier pixel noir depuis le haut), au-delà du flanc
            py_h = int(ry * 0.15)
            px_w = rx // 2
            while 0 < px_w < rx - 1 and nu[py_h, px_w + sx_img]:
                px_w += sx_img
            haut = {}
            for px in range(px_w + sx_img, min(max(px_w + sx_img * int(0.30 / k), -1), rx), sx_img):
                col = np.nonzero(nu[:, px])[0]
                haut[px] = int(col[0]) if len(col) else ry
            # bord de lame nu : droite ajustée sur les colonnes de 0,05 à 0,25 du flanc (où le manche n'est plus)
            cols = [px for px in haut if 0.05 / k <= abs(px - px_w) <= 0.25 / k and haut[px] < ry]
            a_, b_ = np.polyfit(cols, [haut[px] for px in cols], 1)  # py = a px + b
            # flanc nu près de l'angle : colonne la plus extérieure du manche juste au-dessus du bord de lame
            py_c = int(a_ * px_w + b_)
            ext = px_w
            for py in range(max(py_c - int(0.15 / k), 0), py_c - 2):
                row = np.nonzero(nu[py, :])[0]
                if len(row):
                    lim = row.min() if sx_img < 0 else row.max()
                    lim_b = np.nonzero(nu[py, min(px_w, rx // 2):max(px_w, rx // 2) + 1])[0]
                    # le manche seul : on suit la ligne noire depuis l'axe
                    p_ = rx // 2
                    while 0 < p_ < rx - 1 and nu[py, p_ + sx_img]:
                        p_ += sx_img
                    ext = p_ if (p_ - ext) * sx_img > 0 else ext
            # cercle tangent au flanc (verticale px = ext) et au bord de lame (droite) : le plus petit rayon qui tient
            # sans toucher la matière de la silhouette avec veines = rayon de l'angle comblé (angle vif : ≈ 0)
            nrm = np.array([a_, -1.0]) / np.hypot(a_, 1.0)  # normale de la droite, vers le haut de l'image
            if nrm[1] > 0:
                nrm = -nrm
            yy, xx = np.mgrid[0:ry, 0:rx]

            # Cette méthode permet de donner le plus petit rayon de cercle tangent aux deux bords nus qui tient dans
            # le blanc d'une silhouette (sans toucher la matière).
            def rayon(sil):
                for r in np.arange(0.004, 0.30, 0.004):
                    rp = r / k
                    cx = ext + sx_img * rp
                    cy = a_ * cx + b_ - rp * np.hypot(a_, 1.0)  # centre sur la parallèle au bord de lame décalée de rp
                    disque = (xx - cx) ** 2 + (yy - cy) ** 2 <= (rp * 0.97) ** 2
                    if disque.any() and sil[disque].mean() <= 0.01:
                        return round(float(r), 3)
                return ">0,30"
            res_v[cote] = {"rayon_angle_comble": rayon(im), "rayon_sans_veines": rayon(nu),
                           "flanc_px": int(ext), "bord_lame": [round(float(a_), 4), round(float(b_), 1)]}
        out[vue] = res_v
        img = Image.open(C / f"jonction10_{V}_sil_{vue}.png").convert("RGB")
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, img.width, 60], fill=(255, 255, 255))
        d.text((6, 4), f"{V} silhouette {vue}", fill=(200, 0, 0), font=F)
        d.text((6, 30), "angle comblé : " + ", ".join(f"{c} {res_v[c]['rayon_angle_comble']}" for c in res_v),
               fill=(200, 0, 0), font=F)
        ims.append(img.resize((600, 600), Image.LANCZOS))
    (ICI / "jonction" / V / "angles.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8")
    print("ANGLES", V, json.dumps(out, ensure_ascii=False))
    l_ = Image.new("RGB", (1210, 600), (120, 120, 120))
    l_.paste(ims[0], (0, 0))
    l_.paste(ims[1], (610, 0))
    lignes.append(l_)
o = Image.new("RGB", (1210, 610 * len(lignes) - 10), (120, 120, 120))
for i, l_ in enumerate(lignes):
    o.paste(l_, (0, 610 * i))
o.save(C / "jonction10_silhouettes.png")
