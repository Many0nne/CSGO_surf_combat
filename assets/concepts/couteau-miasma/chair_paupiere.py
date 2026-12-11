# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 1B (#694) : la paupière seule, autour de l'œil enfoncé. Aucun cordon, boucle ni veine.
# - Œil : la demi-sphère (R 0,37) est enfoncée de ENFONCE (défaut R cos 72° = 0,114) : la face de la lame la coupe à
#   72° de l'axe ; l'œil lui-même (textures, iris, nappe) n'est pas modifié.
# - Membrane : muqueuse rouge humide collée au globe, du bord de la sclère visible (relevé r_scl, symétrisé) jusqu'au
#   bord intérieur de la paupière (contour en accolade validé à la reprise 3). Pas de gouttière, pas de jeu.
# - Paupière : une seule pièce beige jaunâtre → rosé vers l'extérieur, entre le contour en accolade et un contour
#   extérieur net de même forme, élargi de la largeur mesurée sur l'image (controle/chair1b_mesure.json).
#   uv run chair_paupiere.py [nom]     → chair/<nom>/ : bourrelet_dense.npz, bourrelet.json, zones.npy, apercu.png
# Repère local : u = X − X(OeilCentre), v = Z − Z(OeilCentre), h = hauteur au-dessus de la face (vers −Y), en studs.
import json
import math
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import interpolate
from scipy import ndimage as ndi
from skimage import draw

ICI = Path(__file__).parent
OUT = ICI / "controle"
NOM = sys.argv[1] if len(sys.argv) > 1 else "B"
DOS = ICI / "chair" / NOM
DOS.mkdir(parents=True, exist_ok=True)
E = lambda k, d: float(os.environ.get(k, d))

R = 0.37
ENFONCE = E("CHAIR_ENFONCE", R * math.cos(math.radians(72)))  # 0,114 : le globe sort de 0,256 au lieu de 0,37
EPS = E("CHAIR_EPS", 0.004)  # épaisseur de la membrane au-dessus du globe (au-dessus de la cornée, à 1,003 R)
G = E("CHAIR_PAS", 0.004)
C3B_FLANC = float(os.environ.get("CHAIR3B_FLANC", "0.55"))  # 3B : la chair prend la couleur du flanc au-delà de ce u
C5 = os.environ.get("CHAIR_5", "0") == "1"  # étape 5 : liseré plus fin, rouge-brun strié ; muqueuse amincie dans les pointes
C4 = os.environ.get("CHAIR_4", "0") == "1" or C5  # étape 4 : paupière tendue et fine, cordons effilés et fibreux (chair4.py)
C3B = os.environ.get("CHAIR_3B", "0") == "1" or C4  # étape 3B : une seule pièce tirée du dessin de la référence
VEINES = os.environ.get("CHAIR_VEINES", "0") == "1" or C3B  # étape 2 : la paupière part en veines sur toute la lame
U0, U1, V0, V1 = (-1.30, 1.45, -3.30 if C3B else -2.80, 1.25) if VEINES else (-0.80, 0.80, -0.95, 0.95)
V1 = E("CHAIR_V1", V1)  # jonction (#694) : grille prolongée jusqu'au haut de la lame (1,48)
# bord intérieur de la paupière (reprise 3, validé) : moitié droite, haut ; pointe à 0,565
CONTOUR = [(0.381, 0.0), (0.379, 0.05), (0.370, 0.10), (0.358, 0.15), (0.337, 0.20), (0.315, 0.25), (0.281, 0.30),
           (0.233, 0.35), (0.165, 0.40), (0.100, 0.45), (0.056, 0.49), (0.026, 0.52), (0.009, 0.545), (0.0, 0.565)]
# largeurs de la paupière, mesurées sur l'image jusqu'au rouge-bordeaux franc (chair1b_mesure.json, secteurs) ; le côté
# gauche, à l'ombre, est sous-estimé par la mesure de couleur : relevé à 0,075
# reprise 1 : élargie au-delà de la mesure stricte (0,06 à 0,10), car la paupière est la pièce principale et les bases
# des cordons, absentes ici, l'épaississaient
# étape 4 : liseré ramené à la mesure de l'image (beige strict médian 0,056), plus long dans les pointes (ogive)
# étape 5 : plus fin encore sur les côtés ; le bord intérieur descend dans les pointes (K_IN_V) pour que la muqueuse
# n'y soit plus qu'un filet, comme sur l'image (0,007 en haut et en bas)
W_D, W_G = E("CHAIR_W_D", 0.048 if C5 else 0.062 if C4 else 0.14), E("CHAIR_W_G", 0.042 if C5 else 0.055 if C4 else 0.12)
W_HAUT, W_BAS = E("CHAIR_W_HAUT", 0.10 if C4 else 0.18), E("CHAIR_W_BAS", 0.075 if C4 else 0.14)
H_CRETE = E("CHAIR_H_CRETE", 0.062 if C5 else 0.072 if C4 else 0.125)
K_IN_V = E("CHAIR5_K_IN_V", 0.74 if C5 else 1.0)
U_ARETE = E("CHAIR4_U_ARETE", 0.10)  # étape 4 : arête nette sur ce début de largeur, puis pente douce vers l'extérieur  # crête de la paupière, au-dessus de la bande rouge de l'œil (54° → 0,104)
K_H = E("CHAIR_K_H", 0.85)  # hauteur de crête ≤ K_H × largeur locale + 0,02 (s'abaisse et se pince vers les pointes)
U_CRETE = E("CHAIR_U_CRETE", 0.42)  # position de la crête dans la largeur (0 bord intérieur, 1 bord extérieur)
PLI_H1, PLI_H2 = E("CHAIR_PLI1", 0.026), E("CHAIR_PLI2", 0.016)  # plis de muqueuse dans les pointes (haut, bas)

# albédos sRVB (avant le gain de la matière), calés sur l'image : paupière beige jaunâtre, rosé vers l'extérieur ;
# membrane rouge humide
# reprise 2 : la couleur suit la hauteur et la courbure : crête claire jaune, flancs rouge-brun, pied rosé et ombré
C_CRETE = np.array([196, 166, 134]) / 255  # crête (cible rendue p90 ≈ 191,150,123)
C_FLANC = np.array([94, 52, 49]) / 255  # flancs (cible rendue p50 ≈ 150,82,77)
C_ROSE = np.array([80, 40, 38]) / 255  # pied rouge-brun franc
C_MARB = np.array([120, 30, 34]) / 255  # marbrures rouges sous la peau
C_JAUNE = np.array([206, 170, 112]) / 255  # plages jaunâtres
C_MEMB = np.array([112, 34, 34]) / 255  # rouge sang sombre (image : médiane 83,34,31)
C_MEMB_FOND = np.array([78, 22, 24]) / 255
C_SILLON = np.array([36, 9, 11]) / 255  # sillons sombres entre les plis de muqueuse
# veines (avant le gain de la matière, ×2,4 environ au rendu) : rouge sang sombre près de la paupière, bordeaux, violet
# sombre, bouts plus sombres (cibles rendues 83,42,41 → 70,41,46 → 61,40,45 → 44,27,31)
C_V_SANG = np.array([70, 30, 30]) / 255
C_V_BORD = np.array([58, 28, 34]) / 255
C_V_VIOL = np.array([54, 30, 38]) / 255
C_V_BOUT = np.array([46, 26, 32]) / 255

us = np.arange(U0, U1 + G / 2, G)
vs = np.arange(V0, V1 + G / 2, G)
NX, NY = len(us), len(vs)
UU, VV = np.meshgrid(us, vs)
iu = lambda u: (np.asarray(u) - U0) / G
iv = lambda v: (np.asarray(v) - V0) / G
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))


# Cette méthode permet de tracer un contour fermé en accolade à partir du quart haut-droit (CONTOUR), avec des facteurs
# d'échelle propres à chaque côté (droite, gauche) et à chaque pointe (haut, bas) ; renvoie les points (u, v).
def accolade(kx_d=1.0, kx_g=1.0, kv_h=1.0, kv_b=1.0, n=400):
    c = np.array(CONTOUR)
    pts = np.r_[(c * [1, -1])[:0:-1], c]
    tck, _ = interpolate.splprep([pts[:, 0], pts[:, 1]], s=0.00002, k=3)
    q = np.array(interpolate.splev(np.linspace(0, 1, n), tck)).T
    q[:, 0] = np.clip(q[:, 0], 0, None)
    d = q * [kx_d, 1]
    d[:, 1] *= np.where(d[:, 1] > 0, kv_h, kv_b)
    g = (q * [-kx_g, 1])[::-1]
    g[:, 1] *= np.where(g[:, 1] > 0, kv_h, kv_b)
    return np.r_[d, g]


# Cette méthode permet de remplir un polygone (u, v) sur la grille.
def masque(poly):
    m = np.zeros((NY, NX), bool)
    rr, cc = draw.polygon(iv(poly[:, 1]), iu(poly[:, 0]), (NY, NX))
    m[rr, cc] = True
    return m


# Cette méthode permet de tracer l'ouverture de la sclère visible : rayon relevé sur l'image (r_scl), symétrisé
# gauche/droite et haut/bas, lissé ; borné sous le bord du globe à la face (R sin 72° = 0,352).
def ouverture():
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    a = np.radians(rel["angles_deg"])
    r = np.array([v if v is not None else np.nan for v in rel["r_scl"]]) * s
    # symétrie : moyenne de θ, π − θ, −θ, π + θ (amande redressée)
    f = lambda t: np.interp(np.mod(t, 2 * np.pi), a[np.isfinite(r)], r[np.isfinite(r)], period=2 * np.pi)
    t = np.linspace(0, 2 * np.pi, 360, endpoint=False)
    rm = np.nanmean([f(t), f(np.pi - t), f(-t), f(np.pi + t)], axis=0)
    rm = ndi.gaussian_filter1d(rm, 6, mode="wrap")
    r_max = math.sqrt(R * R - ENFONCE * ENFONCE) - 0.008
    rm = np.minimum(rm * E("CHAIR_K_OUVERTURE", 1.0), r_max)
    return np.c_[rm * np.cos(t), rm * np.sin(t)], rm


def construire():
    info = {"enfonce": round(ENFONCE, 4), "largeurs": {"droite": W_D, "gauche": W_G, "haut": W_HAUT, "bas": W_BAS}}
    c_in = accolade(kv_h=K_IN_V, kv_b=K_IN_V)
    xi, vi = CONTOUR[0][0], CONTOUR[-1][1]
    c_out = accolade((xi + W_D) / xi, (xi + W_G) / xi, (vi + W_HAUT) / vi, (vi + W_BAS) / vi)
    # irrégularité maîtrisée : ondulation lente du bord extérieur (≤ 0,015), trois termes placés une fois pour toutes
    th_o = np.arctan2(c_out[:, 1], c_out[:, 0])
    ond = 0.009 * np.sin(3 * th_o + 0.7) + 0.005 * np.sin(5 * th_o + 2.1)
    if C5:  # étape 5 : largeur variable (0,025 à 0,065 sur les côtés), le liseré n'est plus un cadre régulier
        ond = ond + 0.011 * np.sin(7 * th_o + 1.3) + 0.006 * np.sin(11 * th_o + 0.4)
    if VEINES and not C3B:  # festons : le bord avance aux départs des troncs et rentre entre eux (irrégulier)
        import chair_veines as cv
        veines, departs, info["veines"] = cv.preparer()
        fest = np.full_like(th_o, -0.02)
        for a in departs:
            da = np.angle(np.exp(1j * (th_o - a)))
            fest = np.maximum(fest, 0.05 * np.exp(-((da / np.radians(6)) ** 2)) - 0.02)
        ond = ond + fest
    c_out = c_out + (c_out / np.maximum(np.linalg.norm(c_out, axis=1, keepdims=True), 1e-6)) * ond[:, None]
    o_poly, r_o = ouverture()
    info["ouverture"] = [round(float(2 * r_o[0]), 3), round(float(2 * r_o[90]), 3)]
    m_in, m_out, m_o = masque(c_in), masque(c_out), masque(o_poly)
    d_in_dedans = ndi.distance_transform_edt(m_in) * G  # distance au contour intérieur, depuis l'intérieur
    d_in_dehors = ndi.gaussian_filter(ndi.distance_transform_edt(~m_in) * G, 2.0)  # lissées : pas d'ondulations
    d_out_dedans = ndi.gaussian_filter(ndi.distance_transform_edt(m_out) * G, 2.0)
    d_o_dehors = ndi.distance_transform_edt(~m_o) * G
    rr_ = np.hypot(UU, VV)
    h_sph = np.sqrt(np.clip(R * R - rr_ * rr_, 0, None)) - ENFONCE
    base = np.where(h_sph > 0, h_sph + EPS, 0.0)

    # paupière : u de 0 (bord intérieur) à 1 (bord extérieur), largeur locale bw, crête à U_CRETE
    pau = m_out & ~m_in
    u = d_in_dehors / np.maximum(d_in_dehors + d_out_dedans, 1e-6)
    bw = d_in_dehors + d_out_dedans
    th = np.arctan2(VV, UU)
    epais = 1 + 0.08 * np.cos(th) + 0.05 * np.sin(2 * th + 0.4)  # plus épaisse à droite, deux variations lentes
    hc = np.minimum(H_CRETE * epais, K_H * bw + 0.02)
    hm = (0.86 if C4 else 0.9) * hc  # hauteur au bord intérieur (raccord avec la membrane, sans creux)
    x1 = u / U_CRETE
    x2 = (u - U_CRETE) / (1 - U_CRETE)
    # bourrelet rond : montée douce côté œil, puis quart de cercle (crête arrondie, flanc qui tombe franchement)
    h_p = np.where(u < U_CRETE, hm + (hc - hm) * np.sin(0.5 * np.pi * np.clip(x1, 0, 1)),
                   hc * np.sqrt(np.clip(1 - np.clip(x2, 0, 1) ** 2, 0, 1)))
    if C4:  # peau tendue : arête nette au bord de l'ouverture (marche sur la membrane), puis pente presque droite
        y4 = np.clip((u - U_ARETE) / (1 - U_ARETE), 0, 1)
        h_p = np.where(u < U_ARETE, hm + (hc - hm) * np.sin(0.5 * np.pi * np.clip(u / U_ARETE, 0, 1)),
                       hc * (1 - y4) ** 1.15)

    # membrane : t de 0 (bord de la sclère, sur le globe) à 1 (bord intérieur de la paupière)
    mem = m_in & ~m_o
    t = d_o_dehors / np.maximum(d_o_dehors + d_in_dedans, 1e-6)
    _, ind = ndi.distance_transform_edt(~pau, return_indices=True)
    hm_proche = hm[ind[0], ind[1]]
    # hauteur au bord de la sclère (point de l'ouverture le plus proche) : la membrane monte de là jusqu'à la
    # paupière sans jamais redescendre (pas de gouttière), et reste au-dessus du globe
    _, ind_o = ndi.distance_transform_edt(~m_o, return_indices=True)
    h_bord = base[ind_o[0], ind_o[1]]
    s_ = lisse(t) ** 0.9
    h_m = np.maximum(h_bord * (1 - s_) + np.maximum(hm_proche, h_bord + 0.01) * s_, base)
    # globe ressorti (plus haut que la paupière) : la membrane descend du bord de la sclère au niveau de la paupière
    # sans jamais retomber (pas de gouttière), collée au globe partout où il est plus haut, avec un léger pli au contact
    # de la paupière
    pli_lp = np.exp(-(((t - 0.78) / 0.09) ** 2))
    h_haut = np.maximum(base, h_bord * (1 - s_) + hm_proche * s_ - 0.015 * pli_lp)
    globe_haut = h_bord > hm_proche
    h_m = np.where(globe_haut, h_haut, h_m)
    pli_lp = pli_lp * globe_haut
    # fins plis concentriques de muqueuse sur toute la membrane (détail), sillons entre eux
    fins = np.sin(2 * np.pi * 7 * t + 1.1 * np.sin(np.arctan2(VV, UU) * 3)) * lisse(t / 0.12) * lisse((0.95 - t) / 0.1)
    h_m = h_m + 0.004 * fins
    # plis de muqueuse dans les pointes (haut et bas, hors du globe) : une seconde lèvre rouge qui double la paupière
    # à l'intérieur, et un pli plus petit ; sillons entre eux ; ils se resserrent d'eux-mêmes vers la pointe (t)
    w_f = lisse((np.abs(VV) - 0.30) / 0.10) * (h_sph <= 0.02)
    # plis du bas : plus marqués et moins réguliers (la clé, en haut à gauche, les éclaire moins que ceux du haut)
    w_f = w_f * np.where(VV < 0, 1.3 * (1 + 0.35 * np.sin(UU * 38 + 1.3)), 1.0)
    pli1 = np.exp(-(((t - 0.62) / 0.10) ** 2))
    pli2 = np.exp(-(((t - 0.30) / 0.08) ** 2))
    sillon = np.exp(-(((t - 0.83) / 0.06) ** 2)) + 0.6 * np.exp(-(((t - 0.46) / 0.05) ** 2))
    h_m = h_m + w_f * (PLI_H1 * pli1 + PLI_H2 * pli2 - 0.012 * sillon)
    h_m = np.maximum(h_m, base)

    h = np.zeros((NY, NX))
    h[pau] = h_p[pau]
    h[mem] = h_m[mem]
    h = ndi.gaussian_filter(h, 1.0) * ((pau | mem) | ndi.binary_dilation(pau | mem))
    h[pau | mem] = np.maximum(h[pau | mem], base[pau | mem])
    h[m_o] = 0
    h[~(pau | mem)] = 0

    # attributs : couleur, rugosité, coordonnées de projection plane (u = x, v = z, en studs)
    att = np.zeros((NY, NX, 7))  # R, V, B, rugosité, u, v, zone (1 membrane, 0 paupière)
    hn = np.clip(h_p / np.maximum(hc, 1e-6), 0, 1)
    lap = -ndi.laplace(ndi.gaussian_filter(h_p * pau, 1.5))
    conv = np.clip(lap / (np.percentile(lap[pau], 90) + 1e-9), 0, 1)
    k_c = (lisse((hn - 0.6) / 0.35) * (0.5 + 0.5 * conv))[..., None]  # jaune réservé à la crête (haute et convexe)
    c_p = C_FLANC * (1 - k_c) + C_CRETE * k_c
    k_r = (0.8 * lisse((u - 0.88) / 0.12))[..., None]  # rosit seulement au pied
    c_p = c_p * (1 - k_r) + C_ROSE * k_r
    c_p = c_p * (1 - 0.6 * lisse((u - 0.86) / 0.14))[..., None]  # ombre de contact peinte au pied, sur la pierre
    c_p = c_p * (1 - 0.4 * lisse(1 - u / 0.07))[..., None]  # creux du pli paupière / membrane, côté paupière
    # variations à grande échelle sous la peau (0,05 à 0,15 stud) : deux bruits lissés à graine fixe ; marbrures plus
    # rouges en bas à gauche, plages plus jaunes en haut à droite (d'après l'image)
    rng = np.random.default_rng(694)
    b1 = ndi.gaussian_filter(rng.standard_normal((NY, NX)), 0.06 / G)
    b2 = ndi.gaussian_filter(rng.standard_normal((NY, NX)), 0.11 / G)
    b1, b2 = b1 / (b1.std() + 1e-9), b2 / (b2.std() + 1e-9)
    dirn = np.cos(np.arctan2(VV, UU) - np.radians(45))  # +1 en haut à droite, −1 en bas à gauche
    k_mr = np.clip(0.35 * lisse((b1 - 0.2) / 1.2) + 0.25 * lisse(-dirn), 0, 0.6)[..., None]
    k_j = np.clip(0.35 * lisse((b2 - 0.3) / 1.2) * lisse(dirn + 0.3) * (0.4 + 0.6 * k_c[..., 0]), 0, 0.45)[..., None]
    k_marb = E("CHAIR_MARBRURES", 0.0)  # retirées à l'étape 1C (invisibles)
    c_p = c_p * (1 - k_marb * k_mr) + C_MARB * k_marb * k_mr
    c_p = c_p * (1 - k_marb * k_j) + C_JAUNE * k_marb * k_j
    k_m = lisse(t / 0.8)[..., None]
    c_m = C_MEMB * (1 - k_m) + C_MEMB_FOND * k_m
    k_s = (np.clip(w_f * np.where(VV < 0, 1.4, 1.0), 0, 1.5) * np.clip(sillon, 0, 1)).clip(0, 1)[..., None]
    c_m = c_m * (1 - k_s) + C_SILLON * k_s
    c_m = c_m * (1 + 0.25 * (w_f * pli1)[..., None])  # crêtes des plis plus claires
    c_m = c_m * (1 + 0.18 * fins)[..., None]  # fins plis : crêtes un peu plus claires, sillons plus sombres
    # noir entre les éléments : contact membrane / globe, pli paupière / membrane
    c_m = c_m * (1 - 0.55 * lisse(1 - t / 0.1))[..., None]
    c_m = c_m * (1 - 0.5 * lisse((t - 0.82) / 0.18))[..., None]
    c_m = c_m * (1 - 0.55 * np.clip(pli_lp, 0, 1))[..., None]
    # raccord membrane → paupière sur 0,012 : le bord de la paupière vire au rouge côté œil
    if C4:  # étape 4 : beige sur le liseré, beige rosé puis rose au pied, sans ombre peinte (pas de halo)
        import chair4

        k4 = lisse((u - E("CHAIR4_U_ROSE", 0.5)) / 0.40)[..., None]
        c_p = C_CRETE * (1 - k4) + chair4.C_ROSE * k4
    if C5:  # étape 5 : liseré rouge-brun (image, par quadrant : 127,84,81 / 82,47,51 / 59,29,27 / 84,43,45) ; le beige ne
        # reste que par touches (plages de bruit, plus en haut à droite, là où l'image en a)
        c_rb = np.array([E("CHAIR5_LIS_R", 88), E("CHAIR5_LIS_V", 48), E("CHAIR5_LIS_B", 45)]) / 255
        rng5 = np.random.default_rng(6947)
        bt = ndi.gaussian_filter(rng5.standard_normal((NY, NX)), 0.04 / G)
        bt = bt / (bt.std() + 1e-9) + 0.8 * np.cos(np.arctan2(VV, UU) - np.radians(45))
        k_be = (0.7 * lisse((bt - 0.9) / 0.6) * lisse((0.6 - u) / 0.3))[..., None]
        c_p = c_rb * (1 - k_be) + C_CRETE * k_be
        c_p = c_p * (1 - k4) + chair4.C_ROSE * k4
        c_m = c_m * (np.array([84, 24, 26]) / 255 / C_MEMB)  # muqueuse plus sombre, peu visible
    k_b = np.exp(-d_in_dehors / 0.012)[..., None] * pau[..., None]
    c_p = c_p * (1 - 0.6 * k_b) + C_MEMB * 0.6 * k_b
    att[..., :3] = np.where(pau[..., None], c_p, c_m)
    # peau lisse et humide ; muqueuse mouillée (étape 4 : moins brillantes)
    att[..., 3] = np.where(pau, E("CHAIR_RUG_PAUPIERE", 0.46 if C4 else 0.28), E("CHAIR_RUG_MEMBRANE", 0.32 if C4 else 0.2))
    att[..., 4], att[..., 5] = UU, VV
    att[..., 6] = np.where(pau, 0.0, 1.0)
    zones = np.zeros((NY, NX), np.int8)
    zones[mem & (d_o_dehors > 0.006)] = 1
    zones[pau & (u > 0.05) & (u < 0.95)] = 2
    if VEINES:
        import chair_veines as cv

        # veines : posées hors de l'œil et de la membrane, coupées au plat de la lame et au biseau droit
        d_pau = ndi.distance_transform_edt(~m_out) * G
        c_base = C_FLANC  # flanc de la paupière, puis rouge sang dès 0,012
        if C4:
            import chair3b
            import chair4

            h_v, col_v, rug_v, dist_v, _, info["chair4"] = chair4.poser(UU, VV, G, m_out, m_in, d_pau, u, pau, bw, DOS)
        elif C3B:
            import chair3b

            h_v, col_v, rug_v, dist_v, _, info["chair3b"] = chair3b.poser(UU, VV, G, m_out, m_in, d_pau, u)
        else:
            h_v, col_v, dist_v = cv.poser(veines, UU, VV, G, d_pau, (c_base, C_V_SANG, C_V_BORD, C_V_VIOL, C_V_BOUT))
        # jonction : la face reste ouverte jusqu'au haut de la lame (chair4 ne pose rien au-delà de 1,17 hors couloir)
        ok, _, _ = cv.masque_lame(UU, VV, v_max=1.50 if os.environ.get("CHAIR_JONCTION") else 1.17)
        if C4 and chair4.coupe_haut_lame(UU, VV) is not None:  # reprise 8 : coupe nette au haut de la lame sous le manche
            ok = ok * ~chair4.coupe_haut_lame(UU, VV)
        ok = ndi.gaussian_filter(ok, 0.012 / G)
        h_v = h_v * np.clip((ok - 0.3) / 0.5, 0, 1)
        h_v[m_in] = 0
        zv = h_v > h
        if C3B:  # la crête et l'ouverture de la paupière restent ; la chair reprend le flanc extérieur en hauteur
            zv &= ~(pau & (u < (0.25 if C5 else 0.5 if C4 else U_CRETE + 0.1))) & ~mem  # 5 : les racines mangent le liseré
        if C3B and not C4:
            # paupière fondue : là où la chair s'y attache, le flanc garde son beige jusqu'au pied (pas d'ombre peinte
            # ni de pied rose foncé), et la chair continue ce beige dehors
            k_c2 = (lisse((hn - 0.6) / 0.35) * (0.5 + 0.5 * conv))[..., None]
            c_flanc = C_FLANC * (1 - k_c2) + C_CRETE * k_c2
            k_b = lisse((u - U_CRETE) / (1 - U_CRETE))[..., None]
            c_flanc = c_flanc * (1 - k_b) + chair3b.C_BEIGE * k_b
            attache = ndi.gaussian_filter((h_v > 0.01).astype(float), 6) > 0.15
            fl = pau & (u > U_CRETE) & attache
            k_a = (lisse((u - U_CRETE) / 0.3) * fl)[..., None]
            att[..., :3] = att[..., :3] * (1 - k_a) + c_flanc * k_a
        h = np.where(zv, h_v, h)
        att[..., :3] = np.where((zv & ~pau)[..., None], col_v, att[..., :3])
        if C3B:  # pied de la paupière : la vallée entre le flanc et la chair est comblée (pas de raccord visible)
            hc = ndi.grey_closing(h, size=(9, 9))
            pied = ((pau & (u > 0.75)) | (~m_out & (d_pau < 0.06))) & (h_v > 0.003)
            h = np.where(pied, np.maximum(h, ndi.gaussian_filter(hc, 1.5)), h)
            zv = zv | pied
        att[..., 3] = np.where(zv & ~pau, rug_v, att[..., 3]) if C3B else np.where(zv, 0.2, att[..., 3])  # chair lisse et mouillée
        att[..., 6] = np.where(zv, 1.0, att[..., 6])  # pas de rides de peau
        zones[zv & (h_v > 0.008) & (dist_v > 0.08)] = 3
        np.save(DOS / "dist_veines.npy", np.where(zv & (h_v > 0.006), dist_v, -1).astype(np.float32))
        vz = h_v > 0.004
        info["portees_veines"] = {"gauche": round(float(-UU[vz].min()), 3), "droite": round(float(UU[vz].max()), 3),
                                  "haut": round(float(VV[vz].max()), 3), "bas": round(float(-VV[vz].min()), 3)}
    info.update({"h_crete_max": round(float(h[pau].max()), 4), "h_membrane_bord_sclere": round(float(np.median(h[mem & (d_o_dehors < 0.01)])), 4),
                 "sommet_globe": round(R - ENFONCE, 4), "largeur_paupiere_p10_p50_p90": [round(float(np.percentile(bw[pau & (np.abs(u - 0.5) < 0.02)], q)), 3) for q in (10, 50, 90)]})
    return h, att, zones, info, c_in, c_out, o_poly


# Cette méthode permet de mailler le champ de hauteur (deux triangles par case, jupe enfoncée sous la surface au bord).
def mailler(h, att):
    dom = h > 0.0015
    large = ndi.binary_dilation(dom, structure=np.ones((3, 3)))
    hh = np.where(dom, h, -0.006)
    idx = -np.ones(h.shape, int)
    idx[large] = np.arange(large.sum())
    verts = np.c_[UU[large], VV[large], hh[large]]
    _, ind = ndi.distance_transform_edt(~dom, return_indices=True)
    a = att[ind[0][large], ind[1][large]]
    q = large[:-1, :-1] & large[1:, :-1] & large[:-1, 1:] & large[1:, 1:] & (dom[:-1, :-1] | dom[1:, :-1] | dom[:-1, 1:] | dom[1:, 1:])
    i0, i1, i2, i3 = idx[:-1, :-1][q], idx[:-1, 1:][q], idx[1:, 1:][q], idx[1:, :-1][q]
    return verts, np.r_[np.c_[i0, i1, i2], np.c_[i0, i2, i3]], a


def main():
    h, att, zones, info, c_in, c_out, o_poly = construire()
    verts, faces, a = mailler(h, att)
    vide = np.zeros((0, 3), np.float32)
    np.savez_compressed(DOS / "bourrelet_dense.npz", verts=verts.astype(np.float32), faces=faces.astype(np.int32), att=a.astype(np.float32),
                        verts_l=vide, faces_l=np.zeros((0, 3), np.int32), att_l=np.zeros((0, 7), np.float32))
    np.save(DOS / "zones.npy", zones)
    np.save(DOS / "hauteur.npy", h.astype(np.float32))
    jc, ic = int(round(float(iv(0)))), int(round(float(iu(0))))
    half = c_in[c_in[:, 0] >= 0]
    info.update({"triangles_dense": int(len(faces)), "grille": {"u0": U0, "v0": V0, "pas": G, "nx": NX, "ny": NY},
                 "coupe_u": {"u": us.round(4).tolist(), "h": h[jc].round(4).tolist()},
                 "coupe_v": {"v": vs.round(4).tolist(), "h": h[:, ic].round(4).tolist()},
                 "contour_int": np.round(half[np.argsort(half[:, 1])], 4).tolist(), "h_levre": info["h_crete_max"]})
    (DOS / "bourrelet.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")
    # aperçu : relief ombré
    gy, gx = np.gradient(h, G)
    n = np.dstack([-gx, -gy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    lum = np.array([-0.55, 0.55, 0.62]) / np.linalg.norm([-0.55, 0.55, 0.62])
    im = att[..., :3] * (0.3 + 1.0 * np.clip(n @ lum, 0, 1)[..., None])
    im[h <= 0.0015] = (0.22, 0.2, 0.2)
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255).astype(np.uint8)).save(DOS / "apercu.png")
    print("PAUPIERE", NOM, json.dumps({k: info.get(k) for k in ("enfonce", "ouverture", "h_crete_max", "sommet_globe", "veines", "portees_veines", "triangles_dense")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
