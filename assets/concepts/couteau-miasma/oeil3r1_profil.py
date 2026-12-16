# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Cette méthode permet de mesurer le profil radial du fond de la sclère (médiane par anneau, en écartant les reflets et
# les traits de vaisseaux nets) et sa variation d'un secteur à l'autre, sur la référence ×4 ou sur un gros plan de face
# rendu (globe = 0,82 du cadre), lorsqu'on cale la nappe rouge du bord (œil étape 3 reprise 1, #694).
# uv run oeil3r1_profil.py ref | <rendu.png>   → JSON sur la dernière ligne (PROFIL {...})
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

R = Path(__file__).parent
RAYONS = [0.6, 0.7, 0.8, 0.9, 0.97]
DEMI = 0.025  # demi-largeur des anneaux (en rayon du globe)
NSECT = 12
IRIS = 0.52


# Cette méthode permet de calculer la luminance d'une image RVB (0-255).
def lum(a):
    return a @ np.array([0.2126, 0.7152, 0.0722])


# Cette méthode permet de mesurer une image : centre, rayon du globe en px, puis médianes par anneau et par secteur.
def mesurer(img, cx, cy, rg):
    h, w, _ = img.shape
    yy, xx = np.mgrid[0:h, 0:w]
    r = np.hypot(xx - cx, yy - cy) / rg
    phi = np.arctan2(-(yy - cy), xx - cx)
    L = lum(img)
    res = {}
    for r0 in RAYONS:
        ann = (np.abs(r - r0) < DEMI) & (L < 205)  # sans reflets
        # fond : on écarte les traits nets (luminance sous 85 % de la médiane de l'anneau)
        fond = ann & (L > 0.85 * np.median(L[ann]))
        sect = []
        for k in range(NSECT):
            a0 = -np.pi + 2 * np.pi * k / NSECT
            m = fond & (phi >= a0) & (phi < a0 + 2 * np.pi / NSECT)
            if m.sum() > 10:
                sect.append(np.median(img[m], axis=0))
        sect = np.array(sect)
        ls = lum(sect)
        res[f"{r0:.2f}"] = {"rvb": np.round(np.median(img[fond], axis=0)).astype(int).tolist(),
                            "lum_secteurs_min_max": [round(float(ls.min())), round(float(ls.max()))],
                            "lum_secteurs_ecart_rel": round(float(ls.std() / ls.mean()), 3),
                            "rouge_relatif_min_max": [round(float((sect[:, 1] / sect[:, 0]).min()), 3),
                                                      round(float((sect[:, 1] / sect[:, 0]).max()), 3)]}
    z = (r >= 1.25 * IRIS) & (r < 1.70 * IRIS) & (L < 0.8 * 255)
    res["zone_sclere"] = np.round(np.median(img[z], axis=0)).astype(int).tolist()
    return res


# Cette méthode permet de mettre à jour les nœuds de la nappe (0,8 / 0,9 / 0,97, et 1,0 = 0,97) par le rapport
# référence / rendu, canal par canal, lorsqu'on étalonne N1 sur le gros plan de face rendu.
def etalonner(rendu, ref):
    sys.path.insert(0, str(R))
    from oeil_compose import lire_nappe

    nd = lire_nappe()
    for i, rr in enumerate(nd["r"]):
        k = f"{rr:.2f}"
        if k in ("0.90", "0.97"):  # 0,80 reste à 1 : la nappe n'y agit pas (zone claire)
            g = np.array(ref[k]["rvb"]) / np.maximum(np.array(rendu[k]["rvb"]), 1)
            nd["m"][i] = np.clip(np.array(nd["m"][i]) * g, 0.05, 1.2).round(4).tolist()
            print(f"NAPPE r {k} gain {np.round(g, 3).tolist()} → m {nd['m'][i]}")
    nd["m"][-1] = nd["m"][-2]
    (R / "oeil" / "assemblages" / "R1" / "nappe.json").write_text(json.dumps(nd, indent=1), encoding="utf-8")


if __name__ == "__main__":
    if sys.argv[1] == "maj":
        ref_img = np.asarray(Image.open(R / "controle" / "oeil0_reference_x4.png").convert("RGB"), float)
        img = np.asarray(Image.open(sys.argv[2]).convert("RGB"), float)
        h, w, _ = img.shape
        etalonner(mesurer(img, (w - 1) / 2, (h - 1) / 2, 0.82 * w / 2), mesurer(ref_img, 239.93, 245.86, 200.0))
        sys.exit(0)
    if sys.argv[1] == "ref":
        img = np.asarray(Image.open(R / "controle" / "oeil0_reference_x4.png").convert("RGB"), float)
        res = mesurer(img, 239.93, 245.86, 200.0)  # profil_reference : iris 104 px = 0,52 du globe
    else:
        img = np.asarray(Image.open(sys.argv[1]).convert("RGB"), float)
        h, w, _ = img.shape
        res = mesurer(img, (w - 1) / 2, (h - 1) / 2, 0.82 * w / 2)
    for k, v in res.items():
        print(k, v)
    print("PROFIL", json.dumps(res))
