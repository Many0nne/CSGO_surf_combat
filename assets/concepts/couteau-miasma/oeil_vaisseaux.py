# /// script
# dependencies = ["pillow", "numpy", "scipy", "scikit-image"]
# ///
# Cette méthode permet de construire les gros vaisseaux de la sclère (troncs de D, prolongés vers l'iris, épaissis au
# bord) et de compter les troncs coupés par un cercle, lorsqu'on rapproche les vaisseaux de M1 de l'image.
# Utilisé par oeil_compose.py ; seul : `oeil_vaisseaux.py compte <image> <cx> <cy> <rayon_globe_px>`.
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import (binary_closing, convolve, distance_transform_edt, gaussian_filter, label,
                           map_coordinates)
from skimage.morphology import remove_small_objects, skeletonize

R = Path(__file__).parent
SRC = R / "oeil" / "assemblages" / "sources"
R_INT = 0.56  # rayon (globe = 1) où s'arrêtent les vaisseaux prolongés : juste hors du limbe (iris 0,52)

# variantes : largeur au bord et à la pointe (px de texture 1024), couleur du cœur, opacité, réseau fin, longueur mini
VARIANTES = {
    "V1": {"l_bord": 6.0, "l_pointe": 1.4, "coeur": (120, 20, 22), "opacite": 0.92, "fin": 0.28, "seuil_long": 150,
           "seuil": float(os.environ.get("OEIL_V_SEUIL", "0.15")), "flou": float(os.environ.get("OEIL_V_FLOU", "1.0"))},
    "V2": {"l_bord": 8.5, "l_pointe": 1.8, "coeur": (96, 12, 16), "opacite": 1.0, "fin": 0.28, "seuil_long": 150,
           "seuil": float(os.environ.get("OEIL_V_SEUIL", "0.15")), "flou": float(os.environ.get("OEIL_V_FLOU", "1.0"))},
}


# Cette méthode permet de lire une image en flottants 0-1.
def lire(p):
    return np.asarray(Image.open(p).convert("RGB"), dtype=np.float64) / 255.0


# Cette méthode permet de calculer la luminance d'une image RVB.
def lum(a):
    return a @ np.array([0.2126, 0.7152, 0.0722])


# Cette méthode permet de mesurer l'intensité « vaisseau » d'une image (creux de luminance par rapport au voisinage),
# lorsqu'on extrait des traits sombres d'un fond clair.
def creux(img, sigma, echelle):
    L = lum(img)
    return np.clip(gaussian_filter(L, sigma) - L, 0, None) / echelle


# Cette méthode permet de rapprocher les vaisseaux de D de l'iris : l'anneau [r_halo, 1] de D (où il a des vaisseaux)
# est étiré sur [R_INT, 1], par rééchantillonnage radial.
def prolonger(champ, r_halo):
    n = champ.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    X, Z = (xx + 0.5) / (n / 2) - 1, 1 - (yy + 0.5) / (n / 2)
    r = np.hypot(X, Z)
    rs = np.where(r >= R_INT, r_halo + (r - R_INT) * (1 - r_halo) / (1 - R_INT), -1)
    k = np.where(r > 0, rs / np.maximum(r, 1e-6), 0)
    xs, zs = X * k, Z * k
    cols, lignes = (xs + 1) * n / 2 - 0.5, (1 - zs) * n / 2 - 0.5
    out = map_coordinates(champ, [lignes, cols], order=1, mode="constant", cval=0)
    return np.where(rs < 0, 0, out)


# Cette méthode permet de retirer d'un squelette les ramilles de moins de n pixels (suppression répétée des extrémités ;
# les troncs perdent n pixels à chaque bout, négligeable), lorsqu'on garde les vaisseaux principaux sans épines.
def elaguer(sq, n):
    k = np.ones((3, 3))
    k[1, 1] = 0
    s = sq.copy()
    for _ in range(n):
        voisins = convolve(s.astype(int), k, mode="constant")
        s = s & ~(voisins <= 1)
    return s


# Cette méthode permet de construire le masque d'intensité des gros vaisseaux d'une variante (0-1, bords adoucis)
# et de renvoyer aussi le squelette retenu, lorsqu'on compose la sclère.
def gros_vaisseaux(variante):
    p = VARIANTES[variante]
    D = lire(SRC / "aplat_D.png")
    n = D.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    X, Z = (xx + 0.5) / (n / 2) - 1, 1 - (yy + 0.5) / (n / 2)
    r = np.hypot(X, Z)
    hp = creux(D, 5, 0.12)
    hp[r > 0.985] = 0  # bord du disque rendu (anticrénelage sur le fond noir)
    hp[r < 0.45] = 0  # iris de D (0,38) et son limbe : ce ne sont pas des vaisseaux
    # rayon intérieur où D a encore des vaisseaux (densité > 10 % du maximum), cherché hors de son halo blanc
    bins = np.linspace(0.45, 1.0, 23)
    dens = np.array([(hp[(r >= a) & (r < b)] > p["seuil"]).mean() for a, b in zip(bins[:-1], bins[1:])])
    r_halo = float(bins[np.nonzero(dens > 0.1 * dens.max())[0][0]])
    # léger flou : les ramilles d'un pixel tombent sous le seuil, les troncs restent
    champ = prolonger(gaussian_filter(hp, p.get("flou", 0)), r_halo)
    # seuil bas + fermeture : les vaisseaux pâles de D ne se cassent plus en tronçons
    binaire = binary_closing(champ > p["seuil"], structure=np.ones((3, 3)), iterations=2)
    binaire = remove_small_objects(binaire, max_size=40)
    sq = elaguer(skeletonize(binaire), p.get("elagage", 10))
    # troncs : réseaux qui touchent le bord du globe (les vaisseaux de l'image naissent au bord), les N plus longs
    lab, nb = label(sq, structure=np.ones((3, 3)))
    tailles = np.bincount(lab.ravel(), minlength=nb + 1)
    r_max = np.zeros(nb + 1)
    np.maximum.at(r_max, lab.ravel(), r.ravel())
    candidats = [k for k in range(1, nb + 1) if r_max[k] > 0.9 and tailles[k] >= p["seuil_long"]]
    candidats.sort(key=lambda k: -tailles[k])
    garde = np.zeros(nb + 1, bool)
    garde[candidats[: p.get("n_troncs", 18)]] = True
    sq = garde[lab]
    # largeur selon le rayon du point de squelette le plus proche : large au bord, fine vers l'iris
    d, (iy, ix) = distance_transform_edt(~sq, return_indices=True)
    r_near = r[iy, ix]
    t = np.clip((r_near - R_INT) / (1 - R_INT), 0, 1)
    demi = (p["l_pointe"] + (p["l_bord"] - p["l_pointe"]) * t ** 0.8) / 2
    inten = np.clip(demi - d + 0.5, 0, 1)
    # cœur plus sombre que les bords du trait
    coeur = np.clip(1 - d / np.maximum(demi, 0.5), 0, 1) ** 0.7
    # bords adoucis, cœur plus sombre, et pâlissement vers les pointes (côté iris) comme sur l'image
    inten = gaussian_filter(inten, 1.0) * (0.75 + 0.25 * coeur) * (0.45 + 0.55 * t ** 0.7)
    return inten, sq, r_halo


# Cette méthode permet de construire le réseau fin (vaisseaux de D non retenus et de C), atténué, lorsqu'on garde un
# fond discret sous les troncs.
def reseau_fin(r):
    D = lire(SRC / "aplat_D.png")
    C = lire(SRC / "aplat_C.png")
    # hors de l'iris de D (0,38) et de son limbe : sous la calotte d'iris, la sclère doit rester nue quand l'iris bouge
    vd = creux(D, 5, 0.12) * np.clip((r - 0.47) / 0.05, 0, 1)
    vc = creux(C, 5, 0.05) * np.clip((r - 0.50) / 0.05, 0, 1)
    v = np.clip(np.maximum(vd, 0.8 * vc), 0, 1)
    v = np.where(v > 0.35, v, v * 0.3)  # éclaircit la trame la plus fine
    v[r > 0.985] = 0
    return gaussian_filter(v, 0.6)


# Cette méthode permet de compter les traits de vaisseau coupés par un cercle (rayon en fraction du globe) sur un masque,
# lorsqu'on compare le nombre de troncs de l'image et d'une variante.
def compter_cercle(masque, cx, cy, rg, frac, n=2880):
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    xs, ys = cx + frac * rg * np.cos(a), cy - frac * rg * np.sin(a)
    v = map_coordinates(masque.astype(float), [ys, xs], order=1) > 0.5
    return int(np.sum(v & ~np.roll(v, 1)))


# Cette méthode permet d'extraire d'une photo ou d'un rendu le masque des vaisseaux rouges (creux de luminance à
# dominante rouge), lorsqu'on compte les troncs visibles de face.
def masque_photo(img, sigma, seuil):
    hp = creux(img, sigma, 1.0)
    rouge = img[..., 0] > 1.35 * img[..., 1]
    return (hp > seuil) & rouge


if __name__ == "__main__" and sys.argv[1] == "troncs":
    # troncs d'une variante : traits du squelette retenu coupés par des cercles (texture 1024, globe = 512 px)
    for v in sys.argv[2:]:
        inten, sq, r_halo = gros_vaisseaux(v)
        m = inten > 0.5
        print(v, "r_halo D", round(r_halo, 3), {f: compter_cercle(m, 511.5, 511.5, 512, f) for f in (0.6, 0.75, 0.9)})

if __name__ == "__main__" and sys.argv[1] == "compte":
    img = lire(sys.argv[2])
    cx, cy, rg = map(float, sys.argv[3:6])
    k = img.shape[0] / 480  # seuils et flous réglés à l'échelle du recadrage ×4 (480 px)
    m = masque_photo(img, 3 * k, 0.035)
    m = remove_small_objects(m, max_size=int(12 * k * k))
    print(sys.argv[2], {f: compter_cercle(m, cx, cy, rg, f) for f in (0.65, 0.75, 0.85)})
