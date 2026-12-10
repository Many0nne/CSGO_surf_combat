# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 6 (#694) : mesures de matière sur l'image et sur des rendus de face (gros plan 2,4 studs) : creux entre
# les bras (RVB, luminance), filets clairs des crêtes (saturation HSV), reflets saturés, contraste de la chair (p90 − p10
# de luminance), RVB des bras à 0,3, sclère par anneaux (limbe → bord) et par quadrant, largeur des vaisseaux.
#   uv run chair6_mesures.py <sortie.json> <prefixe:nom> [...]
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from skimage import color, morphology

import chair4_mesures as m4
import chair5_mesures as m5

ICI = Path(__file__).parent
OUT = ICI / "controle"
N = m5.N
LARG = m5.LARG
lum = lambda rgb: 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]


# Cette méthode permet de mesurer la matière de la chair : creux (pied des flancs et bande de pierre au contact, entre
# 0,05 et 0,6 de la paupière), filets clairs (crête, quart le plus lumineux), contraste et RVB des bras.
def chair(rgb, bras, lis, dist):
    dt = ndi.distance_transform_edt(bras)
    mx = ndi.maximum_filter(dt, size=9)
    s_ = dt / np.maximum(mx, 1e-6)
    zone = (dist > 0.05) & (dist < 0.6)
    creux = zone & ((bras & (s_ < 0.25)) | (ndi.binary_dilation(bras, iterations=2) & ~bras & ~lis))
    L = lum(rgb)
    cr = bras & (s_ > 0.8) & (dist > 0.1)
    filets = cr & (L >= np.percentile(L[cr], 75))
    hsv = color.rgb2hsv(rgb)
    ch = bras | lis
    return {"creux_rvb": [int(v) for v in np.median(rgb[creux] * 255, axis=0)], "creux_lum": round(float(np.median(L[creux])), 3),
            "filets_saturation": round(float(np.median(hsv[..., 1][filets])), 3), "filets_rvb": [int(v) for v in np.median(rgb[filets] * 255, axis=0)],
            "satures": round(float((L[ch] > 0.85).mean()), 4), "contraste_p90_p10": round(float(np.percentile(L[ch], 90) - np.percentile(L[ch], 10)), 3),
            "rvb_bras_0,3": m5.rvb(rgb, bras, dist, 0.25, 0.35), "rvb_bras_1,0": m5.rvb(rgb, bras, dist, 0.9, 1.1),
            # reprise 1 : saturation des flancs ; part du bras occupée par le filet clair (luminance ≥ p75 des crêtes)
            "flancs_saturation": round(float(np.median(hsv[..., 1][bras & (s_ > 0.15) & (s_ < 0.6) & (dist > 0.1)])), 3),
            "filet_part_du_bras": round(float((bras & (dist > 0.1) & (L >= np.percentile(L[cr], 75))).sum() / max((bras & (dist > 0.1)).sum(), 1)), 3)}


# Cette méthode permet de mesurer l'ombre de paupière : luminance médiane du haut de la sclère (bande juste sous le bord
# supérieur, 70 à 95 % du chemin limbe → bord, de 60 à 120°) rapportée à celle du blanc voisin (25 à 50 %).
def ombre_haut(rgb):
    n = rgb.shape[0]
    L = lum(rgb)
    s = LARG / n
    yy, xx = np.mgrid[0:n, 0:n]
    r = np.hypot(xx - n / 2, yy - n / 2) * s
    a = np.degrees(np.arctan2(-(yy - n / 2), xx - n / 2)) % 360
    sect = (a > 60) & (a < 120)
    t = (r - 0.155) / (0.34 - 0.155)
    haut, blanc = sect & (t > 0.7) & (t < 0.95), sect & (t > 0.25) & (t < 0.5)
    return round(float(np.median(L[haut]) / max(np.median(L[blanc]), 1e-6)), 3)


# Cette méthode permet de mesurer la sclère le long de 144 rayons : du limbe (fin de l'iris) au bord (début de la bande
# rouge ou de la paupière), découpée en 4 anneaux égaux ; RVB médian par anneau et par quadrant ; et la largeur des
# vaisseaux (pixels plus sombres que le fond local de la sclère, 2 × distance au bord sur leur squelette).
def sclere(rgb, k=4):
    n = rgb.shape[0]
    big = np.asarray(Image.fromarray((rgb * 255).astype(np.uint8)).resize((n * k, n * k), Image.BICUBIC)).astype(float) / 255
    s = LARG / (n * k)
    lab = color.rgb2lab(big)
    rr = np.arange(0.05, 0.40, s)
    anneaux = {q: [[] for _ in range(4)] for q in ("haut", "gauche", "bas", "droite")}
    zone = np.zeros(big.shape[:2], bool)
    for th in np.radians(np.arange(0, 360, 2.5)):
        x, y = n * k / 2 + rr * np.cos(th) / s, n * k / 2 - rr * np.sin(th) / s
        xi, yi = np.clip(x.astype(int), 0, n * k - 1), np.clip(y.astype(int), 0, n * k - 1)
        L_, a_, b_ = lab[yi, xi, 0], lab[yi, xi, 1], lab[yi, xi, 2]
        clair = (L_ > 55) & (np.hypot(a_ - 0, b_ - 25) > 0) & ~((b_ < -6) & (L_ < 70))  # pas l'iris violet
        violet = (b_ < -4) | (L_ < 35)
        # limbe : dernier pixel violet ou sombre avant 0,22 ; bord : premier pixel rouge franc ensuite
        iv = np.nonzero(violet & (rr < 0.22))[0]
        k0 = iv[-1] + 1 if len(iv) else 0
        rouge = (a_ > 22) & (L_ < 50)
        ir = np.nonzero(rouge[k0:])[0]
        k1 = k0 + ir[0] if len(ir) else len(rr) - 1
        if k1 - k0 < 8:
            continue
        deg = np.degrees(th) % 360
        q = "droite" if (deg < 45 or deg >= 315) else "haut" if deg < 135 else "gauche" if deg < 225 else "bas"
        for j in range(4):
            a0, a1 = k0 + (k1 - k0) * j // 4, k0 + (k1 - k0) * (j + 1) // 4
            anneaux[q][j].extend(big[yi[a0:a1], xi[a0:a1]].tolist())
        zone[yi[k0:k1], xi[k0:k1]] = True
    res = {q: [[int(v) for v in np.median(np.array(a) * 255, axis=0)] if a else None for a in an] for q, an in anneaux.items()}
    # vaisseaux : dans la sclère (zone élargie), pixels nettement plus sombres et plus rouges que le fond local
    zone = ndi.binary_closing(ndi.binary_dilation(zone, iterations=2), iterations=4)
    L = lab[..., 0]
    fond = ndi.median_filter(L, size=int(0.03 / s) | 1)
    v = zone & (fond - L > 8) & (lab[..., 1] > 8)
    v = morphology.remove_small_objects(v, max_size=int((0.004 / s) ** 2))
    sk = morphology.skeletonize(v)
    w = 2 * ndi.distance_transform_edt(v)[sk] * s
    res["vaisseaux_largeur_p50_p90"] = [round(float(np.median(w)), 4), round(float(np.percentile(w, 90)), 4)] if len(w) else None
    res["vaisseaux_part_de_la_sclere"] = round(float(v.sum() / max(zone.sum(), 1)), 3)
    return res


if __name__ == "__main__":
    out = {}
    rgb = m4.image_face(N)
    bras, lis, dist = m5.image_masques()
    out["image"] = {"chair": chair(rgb, bras, lis, dist), "sclere": sclere(rgb), "ombre_haut": ombre_haut(rgb)}
    for a in sys.argv[2:]:
        pref, nom = a.split(":")
        r = m4.rendu_face(OUT / f"{pref}_{nom}_face_centre.png")
        if r.shape[0] != N:
            r = np.asarray(Image.fromarray((r * 255).astype(np.uint8)).resize((N, N), Image.LANCZOS)).astype(float) / 255
        b2, l2, d2 = m5.rendu_masques(nom)
        out[f"{pref}:{nom}"] = {"chair": chair(r, b2, l2, d2), "sclere": sclere(r), "ombre_haut": ombre_haut(r)}
    (OUT / sys.argv[1]).write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps(out, ensure_ascii=False))
