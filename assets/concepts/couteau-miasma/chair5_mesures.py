# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 5 (#694) : mesures des cibles 1 à 6 sur l'image et sur des variantes (rendus de face au cadrage du gros
# plan, 2,4 studs ; grilles chair/<nom>) : bande rouge de la muqueuse, couleur du liseré par quadrant, crête et flancs
# des bras en gris, RVB des bras, reflets saturés, contraste liseré / bras, cordons du faisceau vertical, mailles fermées
# et radicelles par quadrant.
#   uv run chair5_mesures.py <sortie.json> <prefixe:nom> [...]   (ex. chair4:F_B chair5_it:G_E1)
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from skimage import color, morphology

import chair3a_dessin as cd
import chair4_mesures as m4

ICI = Path(__file__).parent
OUT = ICI / "controle"
LARG = m4.LARG
N = 600


# Cette méthode permet de passer une image couleur en gris étiré (centiles 2 et 98 → 0 et 1), comme les planches.
def gris(rgb):
    g = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
    lo, hi = np.percentile(g, 2), np.percentile(g, 98)
    return np.clip((g - lo) / max(hi - lo, 1e-6), 0, 1)


# Cette méthode permet de mesurer la bande rouge (muqueuse) le long de 144 rayons : du blanc du globe au premier pixel
# qui n'est plus rouge (beige, bordeaux sombre ou pierre), en studs.
def muqueuse(rgb):
    n = rgb.shape[0]
    s = LARG / n
    lab = color.rgb2lab(rgb)
    rr = np.arange(0.22, 0.75, s * 0.5)
    out = []
    for th in np.radians(np.arange(0, 360, 2.5)):
        x, y = n / 2 + rr * np.cos(th) / s - 0.5, n / 2 - rr * np.sin(th) / s - 0.5
        L_, a_, b_ = (ndi.map_coordinates(lab[..., k], [y, x], order=1) for k in range(3))
        blanc = (L_ > 62) & (np.hypot(a_, b_) < 28)
        rouge = (a_ > 16) & (b_ < 0.6 * a_) & (L_ > 14)
        ib = np.nonzero(blanc)[0]
        if not len(ib):
            out.append(np.nan)
            continue
        k = ib[-1] if ib[-1] < len(rr) * 0.6 else ib[0]
        k0 = k + 1
        while k0 < len(rr) and not rouge[k0]:
            k0 += 1
        k1 = k0
        while k1 < len(rr) and rouge[k1]:
            k1 += 1
        out.append(rr[min(k1, len(rr) - 1)] - rr[min(k0, len(rr) - 1)] if k0 < len(rr) and rr[k0] - rr[k] < 0.05 else np.nan)
    w = np.array(out)
    pc = [round(float(np.nanpercentile(w, q)), 3) for q in (10, 50, 90)]
    return {"p10_p50_p90": pc, "haut_bas_p50": round(float(np.nanmedian(np.r_[w[30:43], w[102:115]])), 3),
            "cotes_p50": round(float(np.nanmedian(np.r_[w[:7], w[137:], w[65:79]])), 3)}


# Cette méthode permet de lire la géométrie de l'image (dessin 3A, paupière relevée) au cadrage du gros plan : masque
# de chair, liseré (anneau r_in → r_pli), distance au bord de la paupière, en px du gros plan.
def image_masques():
    m = np.load(OUT / "chair3a_dessin.npy")
    rin, r = cd.rayon_releve("r_in", m.shape)
    rpl, _ = cd.rayon_releve("r_pli", m.shape)
    lis = (r >= rin) & (r <= rpl)
    P = r <= rpl
    dist = ndi.distance_transform_edt(~P) * cd.S
    d = LARG / 2 / cd.S
    box = (cd.CX - d, cd.CY - d, cd.CX + d, cd.CY + d)
    crop = lambda a, mode: np.asarray(Image.fromarray(a).crop(box).resize((N, N), mode))
    return (crop((m & ~P).astype(np.uint8) * 255, Image.NEAREST) > 127, crop(lis.astype(np.uint8) * 255, Image.NEAREST) > 127,
            crop(dist.astype(np.float32), Image.BILINEAR))


# Cette méthode permet de lire la géométrie d'une variante au cadrage du gros plan : bras (cordons hors paupière),
# liseré (zone 2), distance au bord de la paupière.
def rendu_masques(nom):
    g, h, z, P, dist, UU, VV, pas = m4.grille(nom)
    d = ICI / "chair" / nom
    cord = np.load(d / "cordons.npy") if (d / "cordons.npy").exists() else (h > 0.003)
    to = lambda a: m4.vers_rendu(a, UU, VV, pas, N)
    yy, xx = np.mgrid[0:N, 0:N]
    s = LARG / N
    u, v = (xx + 0.5 - N / 2) * s, -(yy + 0.5 - N / 2) * s
    dd = ndi.map_coordinates(dist, [(v - VV[0, 0]) / pas, (u - UU[0, 0]) / pas], order=1, mode="nearest")
    return to(cord & ~P), to(z == 2), dd


# Cette méthode permet de mesurer, en gris étiré, la luminance médiane le long de la crête des bras et sur leurs flancs
# (s = distance au bord / distance maximale voisine : crête > 0,8, flancs 0,15 à 0,45), au-delà de 0,25 de la paupière.
def crete(gr, bras, dist):
    dt = ndi.distance_transform_edt(bras)
    mx = ndi.maximum_filter(dt, size=9)
    s_ = dt / np.maximum(mx, 1e-6)
    zone = bras & (dist > 0.25) & (mx * LARG / N > 0.008)
    c, f = zone & (s_ > 0.8), zone & (s_ > 0.15) & (s_ < 0.45)
    return {"crete": round(float(np.median(gr[c])), 3), "flancs": round(float(np.median(gr[f])), 3),
            "ecart": round(float(np.median(gr[c]) - np.median(gr[f])), 3)}


# Cette méthode permet de mesurer les RVB médians (0-255) des bras à une distance donnée de la paupière.
def rvb(rgb, bras, dist, d0, d1):
    z = bras & (dist >= d0) & (dist < d1)
    return [int(round(v)) for v in np.median(rgb[z] * 255, axis=0)] if z.sum() > 20 else None


# Cette méthode permet de mesurer le liseré : RVB médian par quadrant et contraste en gris avec les bras voisins
# (moyenne du liseré moins moyenne des bras de 0,05 à 0,3).
def lisere(rgb, gr, lis, bras, dist):
    n = rgb.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    th = np.degrees(np.arctan2(-(yy - n / 2), xx - n / 2)) % 360
    q = {}
    for nom, (a, b) in (("haut_droite", (0, 90)), ("haut_gauche", (90, 180)), ("bas_gauche", (180, 270)), ("bas_droite", (270, 360))):
        z = lis & (th >= a) & (th < b)
        q[nom] = [int(round(v)) for v in np.median(rgb[z] * 255, axis=0)]
    vois = bras & (dist > 0.05) & (dist < 0.3)
    return {"rvb_quadrants": q, "gris_lisere": round(float(gr[lis].mean()), 3), "gris_bras_voisins": round(float(gr[vois].mean()), 3),
            "contraste": round(float(gr[lis].mean() - gr[vois].mean()), 3)}


# Cette méthode permet de compter les cordons qui coupent une ligne horizontale dans la bande |u| < 0,15 autour de
# l'axe, à des distances données au-dessus de la pointe haute et au-dessous de la pointe basse de la paupière.
def faisceau(F, u_of, v_of, v_haut, v_bas, cx):
    res = {}
    for sens, v0, sg in (("haut", v_haut, 1), ("bas", v_bas, -1)):
        for d in (0.2, 0.5, 1.0):
            v = v0 + sg * d
            if not 0 <= v_of(v) < F.shape[0]:
                res[f"{sens}_{d}"] = None  # hors du cadre (au-delà de la garde)
                continue
            ligne = F[v_of(v)]
            us = u_of(np.arange(len(ligne)))
            seg = ligne & (np.abs(us - cx) < 0.15)
            lab, k = ndi.label(seg)
            res[f"{sens}_{d}"] = int(k)
    return res


# Cette méthode permet de compter les mailles fermées (pierre enfermée par la chair) et la longueur de radicelles
# (squelette des parties plus fines que 0,014) par quadrant autour de l'œil ; F = chair hors paupière, P = paupière.
def mailles(F, pas, cx, cy, P):
    lab, n = ndi.label(~(F | P))
    bord = set(np.unique(np.r_[lab[0], lab[-1], lab[:, 0], lab[:, -1]]).tolist())
    com = ndi.center_of_mass(np.ones_like(lab), lab, range(1, n + 1))
    taille = ndi.sum(np.ones_like(lab), lab, range(1, n + 1)) * pas * pas
    q = lambda y, x: ("haut" if y < cy else "bas") + ("_droite" if x > cx else "_gauche")
    res = {k: {"mailles": 0, "radicelles_studs": 0.0} for k in ("haut_droite", "haut_gauche", "bas_gauche", "bas_droite")}
    for i, ((y, x), t) in enumerate(zip(com, taille)):
        if i + 1 not in bord and t >= 0.0003:
            res[q(y, x)]["mailles"] += 1
    sk = morphology.skeletonize(F)
    dt = ndi.distance_transform_edt(F) * pas
    fin = sk & (2 * dt <= 0.014) & (2 * dt >= 0.004)
    yy, xx = np.nonzero(fin)
    for y, x in zip(yy, xx):
        res[q(y, x)]["radicelles_studs"] += pas
    for k in res:
        res[k]["radicelles_studs"] = round(res[k]["radicelles_studs"], 3)
    res["total"] = {"mailles": sum(res[k]["mailles"] for k in list(res)[:4]), "radicelles_studs": round(sum(res[k]["radicelles_studs"] for k in list(res)[:4]), 3)}
    return res


# Cette méthode permet de mesurer l'image (gros plan et dessin 3A entier).
def mesurer_image():
    rgb = m4.image_face(N)
    gr = gris(rgb)
    bras, lis, dist = image_masques()
    res = {"muqueuse": muqueuse(rgb), "crete": crete(gr, bras, dist), "satures": m4.satures(rgb, bras | lis)[0],
           "lisere": lisere(rgb, gr, lis, bras, dist), "rvb_bras": {"0,3": rvb(rgb, bras, dist, 0.25, 0.35), "1,0": rvb(rgb, bras, dist, 0.9, 1.1)}}
    # bras à 2,0 : image entière
    full = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float) / 255
    m = np.load(OUT / "chair3a_dessin.npy")
    rpl, r = cd.rayon_releve("r_pli", m.shape)
    P = r <= rpl
    dfull = ndi.distance_transform_edt(~P) * cd.S
    res["rvb_bras"]["2,0"] = rvb(full, m & ~P, dfull, 1.9, 2.1)
    # faisceau vertical et mailles (dessin 3A, repère de l'image)
    v_of = lambda v: int(round(cd.CY - v / cd.S))
    u_of = lambda i: (i - cd.CX) * cd.S
    ys = np.nonzero(P[:, int(cd.CX)])[0]
    res["faisceau"] = faisceau(m & ~P, u_of, v_of, (cd.CY - ys.min()) * cd.S, (cd.CY - ys.max()) * cd.S, 0.0)
    res["mailles"] = mailles(m & ~P, cd.S, cd.CX, cd.CY, P)
    return res


# Cette méthode permet de mesurer une variante (rendu de face au préfixe donné, grille chair/<nom>).
def mesurer_variante(pref, nom):
    rgb = m4.rendu_face(OUT / f"{pref}_{nom}_face_centre.png")
    if rgb.shape[0] != N:
        rgb = np.asarray(Image.fromarray((rgb * 255).astype(np.uint8)).resize((N, N), Image.LANCZOS)).astype(float) / 255
    gr = gris(rgb)
    bras, lis, dist = rendu_masques(nom)
    res = {"muqueuse": muqueuse(rgb), "crete": crete(gr, bras, dist), "satures": m4.satures(rgb, bras | lis)[0],
           "lisere": lisere(rgb, gr, lis, bras, dist), "rvb_bras": {"0,3": rvb(rgb, bras, dist, 0.25, 0.35), "1,0": rvb(rgb, bras, dist, 0.9, 1.1)}}
    g, h, z, P, distg, UU, VV, pas = m4.grille(nom)
    d = ICI / "chair" / nom
    F = (h > 0.0015) & ~P
    if (d / "radicelles.npy").exists():
        F = F | (np.load(d / "radicelles.npy").astype(bool) & ~P)
    v_of = lambda v: int(round((v - VV[0, 0]) / pas))
    u_of = lambda i: UU[0, 0] + i * pas
    zz = np.nonzero(z == 2)
    res["faisceau"] = faisceau(F, u_of, v_of, VV[zz].max(), VV[zz].min(), 0.0)
    res["mailles"] = mailles(F[::-1], pas, -UU[0, 0] / pas, F.shape[0] - 1 - (-VV[0, 0] / pas), P[::-1])
    pose = json.loads((d / "pose.json").read_text(encoding="utf-8"))
    res.update({"triangles": pose["triangles"], "debattement_max": pose["debattement_deg"], "enfonce": g["enfonce"],
                "sommet_globe": g["sommet_globe"], "paupiere_h_max": g["h_crete_max"], "paupiere_largeur": g["largeur_paupiere_p10_p50_p90"]})
    return res


if __name__ == "__main__":
    out = {"image": mesurer_image()}
    for a in sys.argv[2:]:
        pref, nom = a.split(":")
        out[nom] = mesurer_variante(pref, nom)
    (OUT / sys.argv[1]).write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps(out, ensure_ascii=False))
