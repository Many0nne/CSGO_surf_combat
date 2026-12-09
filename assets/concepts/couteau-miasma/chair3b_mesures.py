# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 3B (#694) : mesures du volume posé (chair/C3) comme en 3A (bras à 0,05, largeurs le long des axes,
# couverture par anneau), hauteurs le long des axes, et profil d'un bras du bas (largeur et hauteur en fonction de la
# distance) à côté de la largeur de la référence (dessin 3A, distances étirées comme la transposition).
#   uv run chair3b_mesures.py [nom]   → controle/chair3b_mesures.json, controle/chair3b_profil.png
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import morphology

import chair3a_dessin as cd

ICI = Path(__file__).parent
OUT = ICI / "controle"
NOM = sys.argv[1] if len(sys.argv) > 1 else "C3"
PREF = sys.argv[2] if len(sys.argv) > 2 else "chair3b"
BANDES_P = [(a, a + 0.1) for a in np.arange(0.0, 2.6, 0.1).round(2)]


# Cette méthode permet de lire le volume posé sur sa grille : hauteur, paupière pleine (zones 1 et 2), distance à son
# bord, surface disponible de la lame, repère.
def grille():
    import chair_veines as cv

    g = json.loads((ICI / "chair" / NOM / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    h = np.load(ICI / "chair" / NOM / "hauteur.npy")
    z = np.load(ICI / "chair" / NOM / "zones.npy")
    P = ndi.binary_fill_holes(ndi.binary_dilation((z == 1) | (z == 2), iterations=2))
    dist = ndi.distance_transform_edt(~P) * g["pas"]
    UU, VV = np.meshgrid(g["u0"] + np.arange(g["nx"]) * g["pas"], g["v0"] + np.arange(g["ny"]) * g["pas"])
    dispo = cv.masque_lame(UU, VV, v_max=1.25)[0] > 0.5
    return h, P, dist, dispo, UU, VV, g["pas"], (-g["u0"] / g["pas"], -g["v0"] / g["pas"])


# Cette méthode permet de relever, le long des axes d'une forme, la largeur et la hauteur médianes par bande de
# distance au bord de la paupière (dans une région donnée).
def profil(F, h, dist, pas, region, bandes=BANDES_P):
    sk = cd.elaguer(morphology.skeletonize(F), L=max(4, int(round(0.04 / pas))))
    dt = ndi.distance_transform_edt(F) * pas
    res = []
    for a, b in bandes:
        z = sk & region & (dist >= a) & (dist < b)
        if z.sum() < 4:
            res.append(None)
            continue
        res.append({"d": round((a + b) / 2, 3), "largeur": round(float(np.median(2 * dt[z])), 4),
                    "hauteur": round(float(np.median(h[z])), 4) if h is not None else None,
                    "hauteur_p90": round(float(np.percentile(h[z], 90)), 4) if h is not None else None})
    return res


# Cette méthode permet de dessiner la planche du profil : largeur et hauteur du volume, largeur de la référence.
def dessiner(nous, ref, etire):
    W, H, m = 1100, 620, 70
    im = Image.new("RGB", (W, H), (16, 16, 18))
    d = ImageDraw.Draw(im)
    f = ImageFont.truetype("arial.ttf", 16)
    fb = ImageFont.truetype("arialbd.ttf", 20)
    xmax, ymax = 2.6, 0.13
    X = lambda x: m + x / xmax * (W - 2 * m)
    Y = lambda y: H - m - y / ymax * (H - 2 * m)
    for x in np.arange(0, xmax + 1e-6, 0.2):
        d.line([X(x), Y(0), X(x), Y(ymax)], fill=(45, 45, 50))
        d.text((X(x) - 10, Y(0) + 6), f"{x:.1f}", fill=(200, 200, 200), font=f)
    for y in np.arange(0, ymax + 1e-6, 0.02):
        d.line([X(0), Y(y), X(xmax), Y(y)], fill=(45, 45, 50))
        d.text((10, Y(y) - 8), f"{y:.2f}", fill=(200, 200, 200), font=f)

    def courbe(pts, coul, w=3, tirets=False):
        pts = [p for p in pts if p is not None]
        for i, (p, q) in enumerate(zip(pts[:-1], pts[1:])):
            if tirets and i % 2:
                continue
            d.line([X(p[0]), Y(p[1]), X(q[0]), Y(q[1])], fill=coul, width=w)

    courbe([(p["d"], p["largeur"]) if p else None for p in nous], (255, 60, 200))
    courbe([(p["d"], p["hauteur"]) if p else None for p in nous], (255, 170, 0))
    courbe([(p["d"] * etire, p["largeur"]) if p else None for p in ref], (230, 230, 230), 3, True)
    d.text((m, 14), "bras du bas : largeur et hauteur le long des axes (médianes par bande de 0,1), studs", fill=(255, 235, 0), font=fb)
    for i, (t, c) in enumerate([("largeur, volume 3B", (255, 60, 200)), ("hauteur sur l'axe, volume 3B", (255, 170, 0)),
                                ("largeur, référence (dessin 3A, distance × étirement)", (230, 230, 230))]):
        d.rectangle([W - 470, 50 + i * 24, W - 452, 66 + i * 24], fill=c)
        d.text((W - 444, 48 + i * 24), t, fill=(255, 255, 255), font=f)
    d.text((W // 2 - 140, H - 30), "distance au bord de la paupière (studs)", fill=(200, 200, 200), font=f)
    im.save(OUT / f"{PREF}_profil.png")
    print(OUT / f"{PREF}_profil.png")


# Cette méthode permet de comparer la silhouette pleine du volume au dessin 3A transposé, sur la même grille :
# dessin 3A en aplat | volume 3B en aplat | superposition (blanc commun, rose dessin seul, vert volume seul) | rendu.
def silhouette(V, UU, VV, pas):
    m = np.load(OUT / "chair3a_dessin.npy")
    cs = cd.contours(m)
    _, mt, _ = cd.transposer_dessin(cs, m.shape)
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = forme["camera_face"], forme["globe"]["centre"]
    xp = cf["x_axe_px"] + (UU + oc[0]) / cf["s"] - 0.5
    yp = cf["y_jonction_px"] - (VV + oc[2]) / cf["s"] - 0.5
    D = ndi.map_coordinates(mt.astype(float), [yp, xp], order=0) > 0.5
    u0, u1, v0, v1 = -1.3, 1.45, -3.1, 1.25
    ia, ib = int((u0 - UU[0, 0]) / pas), int((u1 - UU[0, 0]) / pas)
    ja, jb = int((v0 - VV[0, 0]) / pas), int((v1 - VV[0, 0]) / pas)
    cut = lambda a: a[ja:jb, ia:ib][::-1]
    d_, v_ = cut(D), cut(V)
    A = np.where(d_, 255, 0).astype(np.uint8)
    B = np.where(v_, 255, 0).astype(np.uint8)
    C = np.zeros(d_.shape + (3,), np.uint8)
    C[d_ & v_] = (255, 255, 255)
    C[d_ & ~v_] = (255, 60, 200)
    C[~d_ & v_] = (60, 230, 120)
    f = ImageFont.truetype("arialbd.ttf", 22)
    ims = []
    for im, t in ((Image.fromarray(A).convert("RGB"), "dessin 3A transposé"), (Image.fromarray(B).convert("RGB"), "volume (h > 0,003)"),
                  (Image.fromarray(C), "blanc commun, rose dessin seul, vert volume seul")):
        ImageDraw.Draw(im).text((8, 6), t, fill=(255, 235, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
        ims.append(im)
    r = OUT / f"{PREF}ens_{NOM}_face_centre.png"
    if r.exists():
        ren = Image.open(r).convert("RGB").resize((ims[0].height, ims[0].height), Image.LANCZOS)
        ImageDraw.Draw(ren).text((8, 6), "rendu de face", fill=(255, 235, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
        ims.insert(0, ren)
    pl = Image.new("RGB", (sum(i.width for i in ims) + 8 * (len(ims) - 1), max(i.height for i in ims)), (0, 0, 0))
    x = 0
    for im in ims:
        pl.paste(im, (x, 0))
        x += im.width + 8
    pl.save(OUT / f"{PREF}_silhouette.png")
    inter, uni = (d_ & v_).sum(), (d_ | v_).sum()
    print(OUT / f"{PREF}_silhouette.png", "recouvrement", round(inter / uni, 3), "dessin seul", round((d_ & ~v_).sum() / d_.sum(), 3), "volume seul", round((v_ & ~d_).sum() / v_.sum(), 3))


if __name__ == "__main__":
    h, P, dist, dispo, UU, VV, pas, centre = grille()
    F = (h > 0.003) & ~P
    mes, _ = cd.mesurer(F, dist, dispo & ~P, pas, centre, True)
    bas = VV < -0.55
    nous = profil(F, h, dist, pas, bas)
    # référence : dessin 3A, moitié basse, distances à la paupière de la référence ; étirement de la transposition
    m = np.load(OUT / "chair3a_dessin.npy")
    Pr, dr = cd.paupiere_ref(m.shape)
    yy = np.mgrid[0 : m.shape[0], 0 : m.shape[1]][0]
    ref = profil(m & ~Pr, None, dr, cd.S, yy > cd.CY + 0.55 / cd.S)
    import chair_plan as cp

    etire = cp.transposeur()[1]["kz_bas"]
    dessiner(nous, ref, etire)
    # hauteurs le long des axes par bande (toute la lame)
    sk = cd.elaguer(morphology.skeletonize(F), L=10)
    dt = ndi.distance_transform_edt(F) * pas
    hb = {}
    for a, b in cd.BANDES:
        z = sk & (dist >= a) & (dist < b)
        if z.sum() > 3:
            hb[f"{a}-{b}"] = {"largeur_p50": round(float(np.median(2 * dt[z])), 3), "hauteur_p50": round(float(np.median(h[z])), 3),
                              "hauteur_p90": round(float(np.percentile(h[z], 90)), 3)}
    sortie = {"volume_3B": {k: v for k, v in mes.items() if k != "bras_a_0,05"}, "hauteurs_le_long_des_axes": hb,
              "bras_a_0,05": [(b["largeur"], b["angle"]) for b in mes["bras_a_0,05"]],
              "profil_bras_du_bas": nous, "profil_reference": ref, "etirement": etire}
    silhouette(F | P, UU, VV, pas)
    (OUT / f"{PREF}_mesures.json").write_text(json.dumps(sortie, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({k: sortie[k] for k in ("volume_3B", "hauteurs_le_long_des_axes")}, ensure_ascii=False, indent=1))
    print("bras", len(sortie["bras_a_0,05"]))
