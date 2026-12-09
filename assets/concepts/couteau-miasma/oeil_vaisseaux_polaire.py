# /// script
# dependencies = ["pillow", "numpy", "scipy"]
# ///
# Cette méthode permet de générer les vaisseaux de la sclère directement dans le dépliage polaire de la demi-sphère
# (rayon UV ∝ angle depuis l'axe, 90° au bord) : troncs sinueux partis du bord, de longueurs inégales (certains jusqu'au
# limbe), au plus deux niveaux de fourches aiguës, plus une trame fine et des prolongements fins sous l'iris, lorsqu'on
# remplace les « brindilles » de l'étape 2 (#694). Graine fixe : résultat reproductible.
import math

import numpy as np
from scipy.ndimage import gaussian_filter

N = 1024
PX_DEG = (N / 2) / 90.0  # pixels de texture par degré d'angle depuis l'axe
TH_LIMBE = math.degrees(math.asin(0.52))  # 31,3° : bord de l'iris
TH_07 = math.degrees(math.asin(0.70))  # 44,4° : 0,7 du rayon vu de face


# Cette méthode permet de donner la demi-largeur (px polaires) d'un vaisseau à l'angle theta, pour que, vu de face, il
# garde la force V1 de l'étape 2 (6 px au bord, 1,4 px au limbe, sur une texture de face de 1024).
def demi_largeur(theta_deg, l_bord=6.0, l_pointe=1.8):
    r = math.sin(math.radians(theta_deg))
    t = min(max((r - 0.56) / (1 - 0.56), 0), 1)
    l_face = l_pointe + (l_bord - l_pointe) * t ** 0.8
    # de face, 1 px polaire couvre 1,571·cos θ px de face (texture de face : globe = 512 px de rayon)
    return min(l_face / (1.571 * max(math.cos(math.radians(theta_deg)), 0.2)), 9.0) / 2  # plafond : flanc vu en rasant


# Cette méthode permet de faire avancer une marche sinueuse depuis (x, y) (px, centre de la texture en 0) jusqu'à
# l'angle theta_fin ou la longueur max : cap lissé (somme de sinus de grande longueur d'onde) attiré vers le centre.
def marche(rng, x, y, cap, theta_fin, l_max, attraction=0.03, amp=16.0, pas=1.5):
    ondes = [(rng.uniform(60, 140), rng.uniform(0, 2 * math.pi), amp * rng.uniform(0.5, 1.0)) for _ in range(3)]
    pts, s = [(x, y)], 0.0
    while s < l_max:
        vers_centre = math.atan2(-y, -x)
        ecart = (vers_centre - cap + math.pi) % (2 * math.pi) - math.pi
        cap += attraction * ecart * pas / 3
        sinue = sum(a * math.sin(2 * math.pi * s / lo + ph) for lo, ph, a in ondes)
        dx, dy = math.cos(cap + math.radians(sinue)), math.sin(cap + math.radians(sinue))
        x, y = x + dx * pas, y + dy * pas
        s += pas
        pts.append((x, y))
        if math.hypot(x, y) / PX_DEG <= theta_fin:
            break
    return pts, cap


# Cette méthode permet de tamponner un tracé (liste de points, demi-largeur et opacité par point) dans un champ
# d'intensité, en gardant le maximum, avec un bord adouci d'un demi-pixel.
def tamponner(champ, pts, demis, opas):
    c = N / 2
    for (x, y), h, o in zip(pts, demis, opas):
        cx, cy = c + x, c - y
        r = int(math.ceil(h + 2))
        x0, x1 = max(int(cx) - r, 0), min(int(cx) + r + 1, N)
        y0, y1 = max(int(cy) - r, 0), min(int(cy) + r + 1, N)
        if x0 >= x1 or y0 >= y1:
            continue
        yy, xx = np.mgrid[y0:y1, x0:x1]
        d = np.hypot(xx + 0.5 - cx, yy + 0.5 - cy)
        v = np.clip(h - d + 0.5, 0, 1) * o
        champ[y0:y1, x0:x1] = np.maximum(champ[y0:y1, x0:x1], v)


# Cette méthode permet de construire un vaisseau (tronc puis fourches, deux niveaux au plus) et de le tamponner.
def vaisseau(rng, champ, x, y, cap, theta_fin, niveau=0, l_max=900.0, opa_fin=0.6):
    pts, _ = marche(rng, x, y, cap, theta_fin, l_max)
    if len(pts) < 27:  # moins de ~40 px : pas de ramille
        return pts
    th = [math.hypot(px, py) / PX_DEG for px, py in pts]
    th0, th1 = th[0], th[-1]
    demis = [demi_largeur(t) * (1.0 if niveau == 0 else 0.7 if niveau == 1 else 0.5) for t in th]
    opas = [opa_fin + (1 - opa_fin) * min(max((t - th1) / max(th0 - th1, 1e-3), 0), 1) ** 0.7 for t in th]
    tamponner(champ, pts, demis, opas)
    if niveau >= 2:
        return pts
    n_f = rng.integers(1, 3) if niveau == 0 else int(rng.random() < 0.4)
    for _ in range(n_f):
        k = int(len(pts) * rng.uniform(0.2, 0.6))
        if k < 2:
            continue
        (xa, ya), (xb, yb) = pts[k - 1], pts[k]
        cap_k = math.atan2(yb - ya, xb - xa) + math.radians(rng.choice([-1, 1]) * rng.uniform(18, 32))
        reste = th[k] - theta_fin
        fin_f = th[k] - reste * rng.uniform(0.3, 0.6)
        vaisseau(rng, champ, xa, ya, cap_k, fin_f, niveau + 1, l_max=(len(pts) - k) * 1.5 * 0.8, opa_fin=opa_fin)
    return pts


# Cette méthode permet de générer les trois couches de vaisseaux en polaire : troncs (V1), trame fine, prolongements
# sous l'iris. Retourne (troncs, fins, sous_iris), intensités 0-1.
def generer(graine=694, n_troncs=18, n_limbe=5, n_07=6):
    rng = np.random.default_rng(graine)
    troncs = np.zeros((N, N))
    sous = np.zeros((N, N))
    # angles de départ répartis autour du bord, avec du jeu ; fin de chaque tronc : limbe, 0,7 ou court
    phis = (np.arange(n_troncs) + rng.uniform(-0.3, 0.3, n_troncs)) * 2 * math.pi / n_troncs
    ordre = rng.permutation(n_troncs)
    fins = {}
    for i, k in enumerate(ordre):
        if i < n_limbe:
            fins[k] = TH_LIMBE + rng.uniform(0.5, 2.0)
        elif i < n_limbe + n_07:
            fins[k] = TH_07 + rng.uniform(-3, 3)
        else:
            fins[k] = rng.uniform(55, 70)
    for k in range(n_troncs):
        phi = phis[k]
        x, y = math.cos(phi) * 88 * PX_DEG, math.sin(phi) * 88 * PX_DEG
        cap = phi + math.pi + math.radians(rng.uniform(-20, 20))
        pts = vaisseau(rng, troncs, x, y, cap, fins[k])
        if fins[k] < TH_LIMBE + 3:
            # prolongement fin sous l'iris (découvert quand il bouge), depuis la pointe du tronc, opacité faible
            xb, yb = pts[-1]
            p2, _ = marche(rng, xb, yb, math.atan2(-yb, -xb), rng.uniform(10, 18), 400, amp=28)
            tamponner(sous, p2, [0.6] * len(p2), [1.0] * len(p2))
    # trame fine : capillaires courts et pâles, au-delà du limbe
    fins_c = np.zeros((N, N))
    for _ in range(70):
        th = rng.uniform(40, 86)
        phi = rng.uniform(0, 2 * math.pi)
        x, y = math.cos(phi) * th * PX_DEG, math.sin(phi) * th * PX_DEG
        pts, _ = marche(rng, x, y, phi + math.pi + rng.uniform(-1.2, 1.2), 34, rng.uniform(40, 110), attraction=0.02,
                        amp=35)
        tamponner(fins_c, pts, [0.45] * len(pts), [1.0] * len(pts))
    # bords légèrement flous (les traits de l'étape 2 étaient trop nets à côté de l'image)
    return gaussian_filter(troncs, 1.1), gaussian_filter(fins_c, 0.8), gaussian_filter(sous, 0.8)
