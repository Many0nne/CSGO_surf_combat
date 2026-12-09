# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Chair, étape 0 (#694) : plan transposé de la lèvre, de la couronne, des veines et des racines sur la vue de face
# orthographique de la lame actuelle. Aucune géométrie : un dessin et un fichier de tracés en studs.
# Entrées : controle/chair0_releve.json (chair_releve.py), controle/etape1_rendu_face.png et etape1_silhouette_face.png
# (forme_blender.py, calées pixel pour pixel sur l'image redressée), forme_mesh.json, controle/masque_redresse.npy.
# Sorties : controle/chair0_plan.png (image avec tracés | plan), controle/chair0_plan.json (tracés en studs, repère arme),
# controle/chair0_x4_racines.png (contrôle du tracé manuel des racines).
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ICI = Path(__file__).parent
OUT = ICI / "controle"
K = 3  # grossissement du plan
CADRE = (225, 205, 655, 1150)  # px image, de la bande du manche à la pointe actuelle
R_FIXE, R_LIBRE = 0.75, 1.30  # studs : en deçà, tracé recopié tel quel autour de l'œil ; au-delà, proportions aux bords

# Racines : axes relevés à la main sur le recadrage ×4 du haut (origine 270, 230), le masque de couleur ne sépare pas
# les racines grises du cuir. (x, y) du recadrage ; largeur en px image au départ et au bout.
RACINES_X4 = {
    "tronc_gauche": ([(690, 800), (688, 700), (692, 610), (668, 520), (650, 430), (662, 345), (688, 265), (700, 170), (715, 92)], 15, 7),
    "tronc_droit": ([(692, 610), (735, 525), (748, 435), (728, 350), (690, 268)], 12, 9),
    "griffe_1": ([(662, 345), (600, 305), (520, 288), (440, 280), (392, 286), (378, 304)], 10, 2),
    "griffe_2": ([(650, 400), (590, 392), (520, 398), (455, 414), (414, 440), (402, 466)], 10, 2),
    "griffe_3": ([(662, 470), (602, 488), (535, 508), (486, 536), (470, 556)], 8, 2),
    "brin_droit": ([(748, 435), (792, 472), (830, 540), (852, 600)], 6, 2),
    "brin_manche": ([(700, 170), (756, 132), (776, 92)], 6, 3),
}
RACINES = {n: ([(270 + x / 4, 230 + y / 4) for x, y in p], w0, w1) for n, (p, w0, w1) in RACINES_X4.items()}


# Cette méthode permet de lire les bords gauche et droit d'une silhouette à chaque ligne (NaN hors de la lame).
def bords(sil):
    H = sil.shape[0]
    g, d = np.full(H, np.nan), np.full(H, np.nan)
    for y in range(H):
        xs = np.nonzero(sil[y])[0]
        if len(xs) > 20:
            g[y], d[y] = xs.min(), xs.max()
    return g, d


# Cette méthode permet de préparer la transposition image → lame actuelle (vue de face, px) ; renvoie la fonction et le
# contexte (relevé, repère, forme, centres) ; partagée par le plan de l'étape 0 et le dessin de l'étape 3A.
def transposeur():
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    rep = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    s, xa, yj = rep["s"], rep["x_axe"], rep["y_jonction"]
    cg = rel["centre"]
    oc = forme["globe"]["centre"]
    R = forme["globe"]["rayon"]
    co = (xa + oc[0] / s, yj - oc[2] / s)  # centre de l'œil actuel, en px de la vue de face
    sil_i = np.load(OUT / "masque_redresse.npy")
    sil_a = np.asarray(Image.open(OUT / "etape1_silhouette_face.png").convert("RGBA"))[..., 3] > 128
    gi, di = bords(sil_i)
    ga, da = bords(sil_a)
    y_bot_i = rep["y_bot"]
    y_bot_a = float(np.nonzero(sil_a.any(1))[0].max())
    kz_bas = (y_bot_a - co[1]) / (y_bot_i - cg[1])  # étirement œil → pointe (lame actuelle à pointe complète)

    # Cette méthode permet de transposer un point de l'image vers la lame actuelle : recopié tel quel près de l'œil,
    # puis ramené aux mêmes proportions entre l'œil et le bord (en largeur) et entre l'œil et la pointe (en hauteur).
    def transposer(x, y, etire=True):
        dx, dy = x - cg[0], y - cg[1]
        r = math.hypot(dx, dy) * s
        t = min(1.0, max(0.0, (r - R_FIXE) / (R_LIBRE - R_FIXE)))
        w = t * t * (3 - 2 * t)
        w *= min(1.0, max(0.0, (y - (yj + 10)) / 40))  # racines : près de la jonction et sur le manche, tracé recopié tel quel
        ky = 1 + w * (kz_bas - 1) if (dy > 0 and etire) else 1.0
        y2 = co[1] + dy * ky
        yi, ya = int(min(max(y, 0), len(gi) - 1)), int(min(max(y2, 0), len(ga) - 1))
        if dy < 0:  # au-dessus de l'œil : le décalage de l'œil s'efface vers la jonction (les racines visent l'axe)
            f = min(1.0, max(0.0, (cg[1] - y) / (cg[1] - yj)))
            x_ref = co[0] + (cg[0] - co[0]) * f
        else:
            x_ref = co[0]
        kx = 1.0
        bi, ba = (gi[yi], ga[ya]) if dx < 0 else (di[yi], da[ya])
        if np.isfinite(bi) and np.isfinite(ba) and abs(bi - cg[0]) > 5:
            kx = abs(ba - x_ref) / abs(bi - cg[0])
        return x_ref + dx * (1 + w * (kx - 1)), y2

    return transposer, dict(rel=rel, rep=rep, forme=forme, s=s, xa=xa, yj=yj, cg=cg, oc=oc, R=R, co=co, y_bot_a=y_bot_a, kz_bas=kz_bas)


def main():
    transposer, c = transposeur()
    rel, s, xa, yj, cg, oc, R, co, y_bot_a, kz_bas = (c[k] for k in ("rel", "s", "xa", "yj", "cg", "oc", "R", "co", "y_bot_a", "kz_bas"))

    studs = lambda x, y: [round((x - xa) * s, 4), round(-(y - yj) * s, 4)]  # (X, Z) du repère de l'arme
    plan = {"repere": "X vers le fil droit, Z vers le pommeau, studs ; face de l'œil (Y = -0,1)", "oeil_centre": [oc[0], oc[2]],
            "globe_rayon": R, "etirement_bas": round(kz_bas, 3), "veines": [], "racines": [], "trous": []}

    ang = np.radians(rel["angles_deg"])

    def contour(nom):
        rr = np.array([v if v is not None else np.nan for v in rel[nom]], float)
        return [(cg[0] + rr[i] * math.cos(ang[i]), cg[1] - rr[i] * math.sin(ang[i])) for i in range(len(ang)) if np.isfinite(rr[i])]

    for nom in ("r_in", "r_out"):
        plan[{"r_in": "levre_ouverture", "r_out": "levre_exterieur"}[nom]] = [studs(*transposer(x, y)) for x, y in contour(nom)]
    for a in rel["axes"]:
        plan["veines"].append({"pts": [studs(*transposer(x, y)) for x, y in a["pts"]],
                               "larg_studs": [round(w * s, 4) for w in a["larg_px"]], "bout_libre": a["bout_libre"]})
    for n, (p, w0, w1) in RACINES.items():
        plan["racines"].append({"nom": n, "pts": [studs(*transposer(x, y)) for x, y in p], "larg_studs": [round(w0 * s, 3), round(w1 * s, 3)]})
    for t in rel["trous"]:
        plan["trous"].append({"c": studs(*transposer(t["x"], t["y"])), "diam_studs": t["diam_studs"]})
    # portées du plan, en studs depuis le centre de l'œil
    P = np.array([p for v in plan["veines"] for p in v["pts"]])
    plan["portees_studs"] = {"gauche": round(float(oc[0] - P[:, 0].min()), 3), "droite": round(float(P[:, 0].max() - oc[0]), 3),
                             "haut": round(float(P[:, 1].max() - oc[2]), 3), "bas": round(float(oc[2] - P[:, 1].min()), 3),
                             "bas_fraction_oeil_pointe": round(float((oc[2] - P[:, 1].min()) / ((y_bot_a - co[1]) * s)), 3)}
    (OUT / "chair0_plan.json").write_text(json.dumps(plan, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({k: plan[k] for k in ("oeil_centre", "etirement_bas", "portees_studs")}, ensure_ascii=False))

    # dessin
    x0, y0, x1, y1 = CADRE
    try:
        f = ImageFont.truetype("arialbd.ttf", 26)
        fp = ImageFont.truetype("arial.ttf", 20)
    except OSError:
        f = fp = ImageFont.load_default()

    def panneau(src, tr, titre, avec_globe):
        im = Image.open(src).convert("RGB").crop((x0, y0, x1, y1))
        im = im.resize((im.width * K, im.height * K), Image.LANCZOS)
        d = ImageDraw.Draw(im)
        Q = lambda x, y: ((x - x0 + 0.5) * K, (y - y0 + 0.5) * K)
        T = lambda x, y: Q(*tr(x, y))
        for a in rel["axes"]:
            w = a["larg_px"]
            pts = [T(x, y) for x, y in a["pts"]]
            n = len(pts)
            for i in range(n - 1):  # largeur vraie, décroissante le long de la branche
                u = i / max(1, n - 2)
                lw = (w[0] * (1 - u) + w[2] * u) * 0.5 + w[1] * 0.5
                d.line([pts[i], pts[i + 1]], fill=(150, 40, 110), width=max(2, int(round(lw * K))))
        for a in rel["axes"]:
            d.line([T(x, y) for x, y in a["pts"]], fill=(0, 255, 255), width=1)
        for n_, (p, w0, w1) in RACINES.items():
            pts = [T(x, y) for x, y in p]
            for i in range(len(pts) - 1):
                u = i / max(1, len(pts) - 2)
                d.line([pts[i], pts[i + 1]], fill=(120, 70, 60), width=max(2, int(round((w0 * (1 - u) + w1 * u) * K))))
            d.line(pts, fill=(255, 220, 0), width=2)
        for t in rel["trous"]:
            X, Y = T(t["x"], t["y"])
            rr = t["diam_studs"] / s / 2 * K
            d.ellipse([X - rr, Y - rr, X + rr, Y + rr], outline=(0, 255, 0), width=2)
        ci, ce = [T(x, y) for x, y in contour("r_in")], [T(x, y) for x, y in contour("r_out")]
        d.line(ce + ce[:1], fill=(255, 60, 60), width=3)
        d.line(ci + ci[:1], fill=(255, 160, 0), width=3)
        if avec_globe:
            X, Y = Q(*co)
            for rr, c_ in ((R, (255, 255, 255)), (R * math.sin(math.radians(72)), (160, 160, 255))):
                d.ellipse([X - rr / s * K, Y - rr / s * K, X + rr / s * K, Y + rr / s * K], outline=c_, width=2)
        d.text((10, 8), titre, fill=(255, 235, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
        return im, d, Q

    ident = lambda x, y: (x, y)
    A, _, _ = panneau(OUT / "reference_redressee.png", ident, "image redressée + relevé", False)
    B, dB, Q = panneau(OUT / "etape1_rendu_face.png", transposer, "plan transposé sur la lame actuelle (face, ortho)", True)
    # limite basse sans étirement (ambiguïté : portée recopiée en studs)
    ymax_i = max(y for a in rel["axes"] for _, y in a["pts"])
    yl = co[1] + (ymax_i - cg[1])
    for xx in range(x0, x1, 12):
        dB.line([Q(xx, yl), Q(xx + 6, yl)], fill=(255, 255, 255), width=2)
    dB.text((Q(x0, yl)[0] + 8, Q(x0, yl)[1] + 4), "portée basse si l'on recopie en studs (sans étirement)", fill=(255, 255, 255), font=fp,
            stroke_width=2, stroke_fill=(0, 0, 0))
    leg = [("globe actuel R 0,37 (blanc) ; limite M à 72° : 0,352 (bleu)", (255, 255, 255)), ("ouverture de la lèvre", (255, 160, 0)),
           ("bord extérieur de la lèvre", (255, 60, 60)), ("cordons et veines : largeur relevée, axe lissé", (0, 255, 255)),
           ("trous de la couronne", (0, 255, 0)), ("racines (axes tracés à la main)", (255, 220, 0))]
    for i, (t, c_) in enumerate(leg):
        dB.rectangle([10, 48 + i * 26, 28, 66 + i * 26], fill=c_)
        dB.text((36, 45 + i * 26), t, fill=(255, 255, 255), font=fp, stroke_width=2, stroke_fill=(0, 0, 0))
    pl = Image.new("RGB", (A.width + B.width + 12, A.height), (0, 0, 0))
    pl.paste(A, (0, 0))
    pl.paste(B, (A.width + 12, 0))
    pl.save(OUT / "chair0_plan.png")
    print(OUT / "chair0_plan.png", pl.size)

    # contrôle du tracé manuel des racines, ×4
    a0, b0, a1, b1 = 270, 230, 610, 430
    im = Image.open(OUT / "reference_redressee.png").convert("RGB").crop((a0, b0, a1, b1)).resize(((a1 - a0) * 4, (b1 - b0) * 4), Image.LANCZOS)
    tr = im.copy()
    d = ImageDraw.Draw(tr)
    for n_, (p, w0, w1) in RACINES_X4.items():
        d.line(p, fill=(255, 220, 0), width=3)
        d.text(p[-1], n_, fill=(255, 255, 255), font=fp, stroke_width=2, stroke_fill=(0, 0, 0))
    o = Image.new("RGB", (im.width * 2 + 8, im.height))
    o.paste(im, (0, 0))
    o.paste(tr, (im.width + 8, 0))
    o.save(OUT / "chair0_x4_racines.png")


if __name__ == "__main__":
    main()
