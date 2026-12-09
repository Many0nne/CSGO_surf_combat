# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 1 (#694) : bourrelet autour de l'œil (lèvre, gouttière, pli, collier percé, cordons), sans veines.
# Construction :
# - lèvre : deux gros cordons balayés le long d'une amande en courbe continue (ajustée sur le relevé), section en
#   dôme asymétrique (versant intérieur abrupt, extérieur doux), qui se ressoudent aux pointes en un seul cordon ;
# - le reste est un champ de hauteur au-dessus de la face : gouttière creuse et sombre, sillon, pli extérieur, collier
#   de chair pleine percé des trous relevés (bord arrondi), cordons aplatis qui suivent le chaînage des axes du relevé
#   (longueurs inégales, fourches là où le relevé bifurque), tiges centrales qui se divisent.
#   uv run chair_bourrelet.py <P|M> [nom]
# Entrées : controle/chair0_releve.json, controle/chair0_masque.npy, controle/releve.json.
# Sorties (chair/<nom>/) : bourrelet_dense.npz (sommets locaux u, v, h ; faces ; attributs par sommet : RVB sRVB,
# rugosité, coordonnées de fibre en travers et le long), bourrelet.json (paramètres, trous, cordons, coupes),
# zones.npy et d_levre.npy (mesures de couleur), apercu.png (image | relief ombré, même cadrage).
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
from skimage import draw, graph

ICI = Path(__file__).parent
OUT = ICI / "controle"
VAR = sys.argv[1] if len(sys.argv) > 1 else "P"
NOM = sys.argv[2] if len(sys.argv) > 2 else VAR
E = lambda k, d: float(os.environ.get(k, d))
DOS = ICI / "chair" / NOM
DOS.mkdir(parents=True, exist_ok=True)

R = 0.37  # rayon du globe
G = E("CHAIR_PAS", 0.005)  # pas de la grille (studs)
U0, U1, V0, V1 = -1.20, 1.20, -1.30, 1.32

# amande (reprise 3) : bord intérieur de la lèvre relevé sur l'image (moyenne gauche/droite et haut/bas, axe redressé),
# en accolade : flancs convexes puis contre-courbe concave sur les ~0,1 derniers, pointe aiguë sur l'axe
CONTOUR = [(0.381, 0.0), (0.379, 0.05), (0.370, 0.10), (0.358, 0.15), (0.337, 0.20), (0.315, 0.25), (0.281, 0.30),
           (0.233, 0.35), (0.165, 0.40), (0.100, 0.45), (0.056, 0.49), (0.026, 0.52), (0.009, 0.545), (0.0, 0.565)]
A_OUV, B_OUV = CONTOUR[0][0], CONTOUR[-1][1]
# lèvre : largeur (bord intérieur → pied extérieur), plus large à droite et vers les pointes ; hauteur = K_H × largeur
WL = {-1: E("CHAIR_WL_G", 0.048), 1: E("CHAIR_WL_D", 0.064)}  # relevé : médiane 0,056, p10 0,03, p90 0,087
K_H, H_MAX = E("CHAIR_K_H", 0.95), E("CHAIR_H_LEVRE_MAX", 0.075)
H_M = E("CHAIR_H_LEVRE_M", 0.125)  # M : la lèvre doit dépasser le globe (0,114 à 0,352 du centre)
F_INT = 0.32  # part de la largeur côté intérieur (versant abrupt) ; le reste côté extérieur (versant doux)
JEU = E("CHAIR_SILLON", 0.018)  # sillon entre lèvre et pli
WP, H_PLI = E("CHAIR_PLI_L", 0.10), E("CHAIR_PLI_H", 0.040)  # pli extérieur : largeur, hauteur (sous la crête)
H_GOUT = E("CHAIR_H_GOUT", 0.028)  # gouttière : la chair remonte contre le globe jusqu'à cette hauteur
EVASE, L_EVASE = E("CHAIR_EVASE", 2.0), E("CHAIR_L_EVASE", 0.03)  # cordons : base évasée (× largeur), longueur
SOUDE = E("CHAIR_SOUDE", 0.10)  # cordons voisins soudés en chair commune sur cette distance au pli
W_COL = E("CHAIR_COLLIER", 0.22)  # collier autour du pli : plein sur W_PLEIN, puis lobé selon la chair de l'image
W_PLEIN = E("CHAIR_COLLIER_PLEIN", 0.11)
H_COL0, H_COL1 = E("CHAIR_H_COLLIER0", 0.024), E("CHAIR_H_COLLIER1", 0.012)  # hauteur du collier près du pli, au bord
R_BORD, CREUX = E("CHAIR_R_BORD", 0.024), E("CHAIR_CREUX", 0.22)  # arrondi des bords (trous, contour), creux des plages
D_DEPART = E("CHAIR_D_DEPART", 0.20)  # distance au cœur de l'amande où l'on repère les cordons sur les axes du relevé
PROFIL_C = E("CHAIR_PROFIL_C", 1.35)  # cordons : section en cloche, base noyée dans la pierre
N_FOURCHES = int(E("CHAIR_N_FOURCHES", 9))
N_BALAYAGE = int(E("CHAIR_N_BALAYAGE", 38))  # sections le long de chaque moitié de lèvre
# couronne tracée à la main (reprise 2) : chair/traces_<VAR>.json ; sans ce fichier, construction générée (reprise 1)
TRACES = ICI / "chair" / f"traces_{VAR}.json"
TRACES = TRACES if (TRACES.exists() and os.environ.get("CHAIR_SANS_TRACES") != "1") else None
CALIBRES = {"g": (0.08, 0.10), "m": (0.04, 0.06), "f": (0.025, 0.035)}  # largeur à la base, bornes

# albédos (sRVB, avant le gain de la matière), calés pour que le rendu de face retombe sur les RVB de l'image
C_LEVRE = np.array([250, 196, 172]) / 255
C_CRETE = np.array([232, 180, 146]) / 255  # zones jaune-orangé sur la crête de la lèvre
C_CREUX = np.array([140, 74, 60]) / 255  # brun-rouge dans les creux de la lèvre
C_GOUT_BORD = np.array([118, 34, 36]) / 255  # chair humide qui remonte contre le globe
C_GOUT_FOND = np.array([84, 16, 18]) / 255  # pli de la gouttière sous la lèvre
C_LISERE = np.array([130, 34, 34]) / 255  # liseré rouge net de la lèvre côté œil
C_TROU = np.array([26, 12, 14]) / 255  # fond des trous de la couronne : ombre profonde
C_SILLON = np.array([46, 12, 13]) / 255
C_PLI = np.array([76, 22, 26]) / 255
C_COL = np.array([74, 16, 26]) / 255  # cramoisi saturé  # collier : rouge sombre (médiane de l'image par anneaux)
C_RIVE = np.array([168, 104, 100]) / 255  # crêtes et bords arrondis près du pli : beige rosé
C_BORD = np.array([50, 18, 38]) / 255  # bordeaux-violet  # cordons au loin : bordeaux

us = np.arange(U0, U1 + G / 2, G)
vs = np.arange(V0, V1 + G / 2, G)
NX, NY = len(us), len(vs)
UU, VV = np.meshgrid(us, vs)
iu = lambda u: (np.asarray(u) - U0) / G
iv = lambda v: (np.asarray(v) - V0) / G
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))
NATT = 6  # attributs par cellule ou sommet : R, V, B, rugosité, fibre en travers, fibre le long


# Cette méthode permet de rééchantillonner une courbe (points, valeurs associées) à pas constant le long de son tracé.
def reech(pts, vals, pas):
    pts = np.asarray(pts, float)
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(pts, axis=0).T))]
    n = max(2, int(d[-1] / pas) + 1)
    t = np.linspace(0, d[-1], n)
    p = np.c_[np.interp(t, d, pts[:, 0]), np.interp(t, d, pts[:, 1])]
    sortie = []
    for v in vals:
        v = np.asarray(v, float)
        sortie.append(np.interp(t, d, v) if v.ndim == 1 else np.c_[[np.interp(t, d, v[:, k]) for k in range(v.shape[1])]].T)
    return p, sortie, t


# Cette méthode permet de poser un cordon sur le champ de hauteur : le long de la courbe, un dôme de rayon et de hauteur
# donnés (exposant de profil : 0,5 bords verticaux, > 1 cloche à base noyée) ; le cordon le plus haut l'emporte et
# écrit ses attributs (couleur, rugosité, fibre : décalage en travers et abscisse le long du cordon).
def cordon(h, att, pts, rad, haut, coul, profil=0.62, rugo=0.4, s0=0.0):
    pts = np.asarray(pts, float)
    n = len(pts)
    coul = np.broadcast_to(np.asarray(coul, float), (n, 3)) if np.ndim(coul) == 1 else coul
    p, (r_, h_, c_, g_), t = reech(pts, [np.broadcast_to(rad, n), np.broadcast_to(haut, n), coul, np.broadcast_to(rugo, n)], 0.003)
    tg = np.gradient(p, axis=0)
    tg /= np.linalg.norm(tg, axis=1, keepdims=True) + 1e-12
    for k, ((u, v), r, hh) in enumerate(zip(p, r_, h_)):
        if r <= 0 or hh <= 0:
            continue
        i0, i1 = max(0, int(iu(u - r)) - 1), min(NX, int(iu(u + r)) + 3)
        j0, j1 = max(0, int(iv(v - r)) - 1), min(NY, int(iv(v + r)) + 3)
        if i1 <= i0 or j1 <= j0:
            continue
        du, dv = UU[j0:j1, i0:i1] - u, VV[j0:j1, i0:i1] - v
        val = hh * np.clip(1 - (du * du + dv * dv) / (r * r), 0, 1) ** profil
        z = val > h[j0:j1, i0:i1]
        if not z.any():
            continue
        h[j0:j1, i0:i1][z] = val[z]
        sub = att[j0:j1, i0:i1]
        sub[z, 0:3] = c_[k]
        sub[z, 3] = g_[k]
        sub[z, 4] = (du * -tg[k, 1] + dv * tg[k, 0])[z]
        sub[z, 5] = s0 + t[k]


# Cette méthode permet de tracer le bord intérieur de la lèvre (moitié droite, de la pointe basse à la pointe haute),
# en courbe continue ; en M, la lèvre rentre sur le globe sur les côtés.
def contour_int(n=500):
    c = np.array(CONTOUR)
    pts = np.r_[(c * [1, -1])[:0:-1], c]
    tck, _ = interpolate.splprep([pts[:, 0], pts[:, 1]], s=0.00002, k=3)
    q = np.array(interpolate.splev(np.linspace(0, 1, n), tck)).T
    x, v = np.clip(q[:, 0], 0, None), q[:, 1]
    if VAR == "M":
        x -= E("CHAIR_RENTRE_M", 0.047) * np.clip(1 - (v / 0.42) ** 2, 0, 1)
    return np.c_[x, v]


# Cette méthode permet de calculer la largeur de la lèvre (côté sg) à la hauteur v : plus large vers les pointes.
def largeur(sg, v):
    return WL[sg] * (1 + 0.35 * lisse((np.abs(v) - 0.25) / 0.20))


# Cette méthode permet de tracer une courbe parallèle au bord intérieur (décalée vers l'extérieur de d(v)), prolongée
# au-delà de chaque pointe par une tige le long de l'axe de l'arme, puis mise du côté sg.
def axe_levre(sg, d_fn, e_tige, v_bas, v_haut):
    c = contour_int()
    t = np.gradient(c, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    q = c + np.c_[t[:, 1], -t[:, 0]] * d_fn(c[:, 1])[:, None]
    q = q[q[:, 0] >= e_tige]
    bas = np.c_[np.full(20, e_tige), np.linspace(v_bas, q[0, 1] - 0.05, 20)]
    haut = np.c_[np.full(20, e_tige), np.linspace(q[-1, 1] + 0.05, v_haut, 20)]
    arc = q.copy()
    q, _, _ = reech(np.r_[bas, q, haut], [], 0.004)
    q = ndi.gaussian_filter1d(q, 3.5, axis=0, mode="nearest")
    q[:, 0] *= sg
    arc[:, 0] *= sg
    return q, arc


# Cette méthode permet de donner une petite variation lente et régulière le long d'une abscisse (bruit lissé, graine
# fixe), pour les zones jaune-orangé de la crête et la rugosité.
def variation(s, graine, pas=0.07):
    rng = np.random.default_rng(graine)
    xs = np.arange(-pas, s.max() + 2 * pas, pas)
    return np.interp(s, xs, rng.random(len(xs)))


def construire():
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    rep = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]
    masque = np.load(OUT / "chair0_masque.npy")
    s, cg = rep["s"], rel["centre"]
    loc = lambda x, y: ((np.asarray(x) - cg[0]) * s, -(np.asarray(y) - cg[1]) * s)  # px image → studs locaux
    img = lambda u, v: (cg[0] + np.asarray(u) / s, cg[1] - np.asarray(v) / s)
    info = {"variante": VAR, "pas": G, "ouverture": [round(2 * A_OUV, 3), round(2 * B_OUV, 3)]}
    jeu = E("CHAIR_JEU_GLOBE", 0.009) + 0.008 * (VV / np.maximum(np.hypot(UU, VV), 1e-6)) ** 2  # plus en haut/bas
    sous = np.hypot(UU, VV) < R + jeu  # rien ne passe sous le globe (la cornée frôle la face)
    hauteur_levre = (lambda w: np.full_like(w, H_M)) if VAR == "M" else (lambda w: np.minimum(K_H * w, H_MAX))

    # ── 1. lèvre : crête de chaque côté, à F_INT × largeur du bord intérieur ──
    h = np.zeros((NY, NX))  # lèvre et gouttière seules (aperçu, empreintes ; le maillage de la lèvre est balayé)
    att = np.zeros((NY, NX, NATT))
    levres, axes_p, arcs_p = {}, {}, {}
    c_in = contour_int()
    poly = np.r_[c_in, (c_in * [-1, 1])[::-1]]
    rr, cc = draw.polygon(iv(poly[:, 1]), iu(poly[:, 0]), (NY, NX))
    ouverture = np.zeros((NY, NX), bool)
    ouverture[rr, cc] = True  # intérieur de l'amande : globe et gouttière
    z_levre = np.zeros((NY, NX))
    z_pied = np.zeros((NY, NX))
    for sg in (-1, 1):
        p, arc = axe_levre(sg, lambda v: F_INT * largeur(sg, v), 0.012, -1.0, 1.0)
        v_l = np.abs(arc[:, 1]).max()
        w = largeur(sg, p[:, 1])
        H = hauteur_levre(w)
        garde = np.abs(p[:, 1]) <= v_l - 0.08  # la lèvre balayée s'arrête avant les pointes (reprises au § 2)
        cordon(h, att, p[garde], (1 - F_INT) * w[garde], H[garde], C_LEVRE)
        cordon(z_levre, np.zeros((NY, NX, NATT)), p[garde], 0.5 * w[garde], np.ones(garde.sum()), C_LEVRE)
        cordon(z_pied, np.zeros((NY, NX, NATT)), p[garde], (1 - F_INT) * w[garde], np.ones(garde.sum()), C_LEVRE)
        levres[sg] = {"p": p[garde], "w": w[garde], "H": H[garde], "v_l": v_l, "p_tout": p, "w_tout": w, "H_tout": H}
        axes_p[sg], arcs_p[sg] = axe_levre(sg, lambda v: largeur(sg, v) + JEU + WP / 2, largeur(sg, 0.5) * 0.6 + WP * 0.3, -0.78, 0.80)
    g_ = ouverture & ~sous
    h[g_] = 0.004
    zl = ndi.binary_fill_holes((h > 0) | ouverture)  # empreinte de la lèvre et de la gouttière
    info["levre"] = {"largeur_g_d": [WL[-1], WL[1]], "hauteur_crete_g_d": [round(float(hauteur_levre(np.array([WL[-1]]))[0]), 3),
                                                                            round(float(hauteur_levre(np.array([WL[1]]))[0]), 3)]}

    # ── 2. champ de hauteur : gouttière, sillon, pli, pointes et tiges ──
    hc = np.zeros((NY, NX))
    ac = np.zeros((NY, NX, NATT))
    poly = np.r_[arcs_p[1], arcs_p[-1][::-1]]
    rr, cc = draw.polygon(iv(poly[:, 1]), iu(poly[:, 0]), (NY, NX))
    hc[rr, cc] = 0.006
    ac[rr, cc, :4] = [*C_SILLON, 0.6]  # fond du sillon entre lèvre et pli : sombre, mat
    d_b = ndi.distance_transform_edt(g_) * G  # distance au bord intérieur de la lèvre
    d_gl = np.hypot(UU, VV) - (R + jeu)  # distance au pied du globe (jeu compris)
    # surface concave : remonte contre le globe (paroi humide éclairée), creux sombre sous la lèvre
    mur = np.exp(-np.clip(d_gl, 0, None) / 0.022)
    h_g = 0.004 + H_GOUT * mur + 0.03 * lisse((np.abs(VV) - 0.40) / 0.12)
    hc[g_] = h_g[g_]
    tg_ = (1 - mur)[..., None] * lisse(d_b / 0.03)[..., None]
    ac[..., :3] = np.where(g_[..., None], C_GOUT_BORD * (1 - tg_) + C_GOUT_FOND * tg_, ac[..., :3])
    ac[..., 3] = np.where(g_, 0.34 + 0.3 * tg_[..., 0], ac[..., 3])  # humide contre le globe, mat au fond
    ac[..., 4] = np.where(g_, d_gl, ac[..., 4])
    ac[..., 5] = np.where(g_, np.arctan2(VV, UU) * 0.4, ac[..., 5])
    h[g_] = h_g[g_]
    z_pli = np.zeros((NY, NX))
    for sg in (-1, 1):
        p = axes_p[sg]
        v_p = np.abs(arcs_p[sg][:, 1]).max()
        f = np.clip((np.abs(p[:, 1]) - (v_p - 0.06)) / 0.18, 0, 1)  # le pli s'éteint contre les tiges
        cordon(hc, ac, p, (WP / 2) * (1 - 0.6 * f), H_PLI * (1 - f) ** 0.8, C_PLI, 0.95, 0.28)
        arc = np.abs(p[:, 1]) <= v_p
        cordon(z_pli, np.zeros((NY, NX, NATT)), p[arc], WP * 0.3, np.ones(arc.sum()), C_PLI)
    # pointes : les deux côtés de la lèvre se ressoudent en un seul cordon (léger sillon au milieu)
    for sg in (-1, 1):
        L = levres[sg]
        p, v_l = L["p_tout"], L["v_l"]
        for sens in (1, -1):
            gk = (sens * p[:, 1] >= v_l - 0.12) & (sens * p[:, 1] <= v_l + 0.04)
            x_ = np.clip((sens * p[gk, 1] - (v_l - 0.12)) / 0.16, 0, 1)
            rk = (0.5 * L["w_tout"][gk]) * (1 - x_) + 0.018 * x_  # se resserre vers la pointe
            hk = L["H_tout"][gk] * (1 - 0.45 * x_)
            cordon(hc, ac, p[gk], rk, hk, C_LEVRE * (1 - 0.5 * x_[:, None]) + C_PLI * 0.5 * x_[:, None], 0.75, 0.38)
    # tiges centrales : sinueuses ; en haut elle s'élargit puis se divise en trois (amorce des racines), en bas elle
    # s'effile et se fend en deux
    v_l = max(L["v_l"] for L in levres.values())
    w_t = 0.5 * (largeur(-1, v_l) + largeur(1, v_l))
    H_t = float(hauteur_levre(np.array([w_t]))[0])
    tiges = []
    for sens, v_div, branches in ((1, 0.95, []), (-1, -0.80, [(-0.06, -0.95, 1.0), (0.045, -0.92, 0.9)])):
        vv = np.linspace(sens * (v_l - 0.03), v_div, 60)
        x = np.clip((np.abs(vv) - v_l) / (abs(v_div) - v_l), 0, 1)
        uu = 0.016 * np.sin(2 * np.pi * (np.abs(vv) - v_l) / 0.26 + (0.6 if sens > 0 else 2.2)) * lisse(x / 0.3)
        rad = (0.022 - 0.008 * x) if sens > 0 else 0.017 * (1 - 0.4 * x)  # cordon fin dès la pointe
        hh = H_t * 0.55 * (1 - 0.3 * x)
        if sens > 0:  # bout effilé, pas de boule
            fin_ = lisse((x - 0.82) / 0.18)
            rad, hh = rad * (1 - 0.8 * fin_), hh * (1 - 0.85 * fin_)
        tc = lisse((np.abs(vv) - v_l) / 0.10)[:, None]
        tronc = np.c_[uu, vv]
        tiges.append(tronc)
        cordon(hc, ac, tronc, rad, hh, C_PLI * (1 - tc) + C_BORD * tc, PROFIL_C, 0.38)
        for bu, bv, kl in branches:  # branches : courbe de Bézier du bout du tronc vers (bu, bv)
            p0 = tronc[-1]
            p1 = p0 + np.array([0.3 * bu, 0.6 * (bv - p0[1])])
            p2 = np.array([bu, bv])
            tt = np.linspace(0, 1, 40)[:, None]
            br = (1 - tt) ** 2 * p0 + 2 * (1 - tt) * tt * p1 + tt * tt * p2
            xb = tt[:, 0]
            rb = rad[-1] * 0.75 * kl * (1 - xb) + 0.004 * xb
            hb = hh[-1] * 0.8 * kl * (1 - xb) ** 1.2 + 0.002
            cordon(hc, ac, br, rb, hb, np.outer(np.ones(40), C_LEVRE * 0.3 + C_BORD * 0.7) if sens > 0 else C_BORD, PROFIL_C, 0.4)
            tiges.append(br)
    hc[sous] = 0
    coeur_am = ndi.binary_fill_holes((hc > 0.02) | zl) & (np.abs(VV) < 0.75)  # amande (pli compris) sans les tiges
    d_am = ndi.distance_transform_edt(~coeur_am) * G
    d_zl = ndi.distance_transform_edt(~zl) * G

    # ── 3. trous relevés : les gros (Ø > 0,10) et une douzaine de moyens ; ils percent le pli et le collier, pas la lèvre ──
    lab, n = ndi.label(~masque)
    trous = []
    for k in range(1, n + 1):
        ys, xs = np.nonzero(lab == k)
        if not 12 <= len(xs) <= 1500:
            continue
        cu, cv = loc(xs.mean(), ys.mean())
        diam = 2 * math.sqrt(len(xs) / math.pi) * s
        j, i = int(round(float(iv(cv)))), int(round(float(iu(cu))))
        if not (0 <= j < NY and 0 <= i < NX) or diam < E("CHAIR_TROU_MIN", 0.03) or abs(cv) > 1.0:
            continue
        if d_zl[j, i] < 0.45 * diam + 0.01 or d_am[j, i] > W_COL - 0.01:
            continue
        w, vec = np.linalg.eigh(np.cov(np.c_[xs * s, -ys * s].T))
        a_, b_ = 2 * math.sqrt(max(w[1], 1e-6)), 2 * math.sqrt(max(w[0], 1e-6))
        if abs(cv) > 0.5 and abs(cu) - a_ < 0.08:  # le trou ne coupe pas la tige centrale : il passe à côté
            cu = math.copysign(0.08 + a_, cu if cu else 1.0)
        trous.append({"c": [float(cu), float(cv)], "a": a_, "b": max(b_, 0.016), "ang": math.atan2(vec[1, 1], vec[0, 1]),
                      "diam": diam, "da": float(d_am[j, i])})
    gros = [t for t in trous if t["diam"] >= 0.10]
    moyens = sorted([t for t in trous if t["diam"] < 0.10], key=lambda t: t["da"])[: int(E("CHAIR_N_MOYENS", 12))]
    trous = gros + moyens
    info["trous"] = {"gros": len(gros), "moyens": len(moyens)}
    perce = np.zeros((NY, NX), bool)
    for t in trous:
        du, dv = UU - t["c"][0], VV - t["c"][1]
        ca, sa = math.cos(t["ang"]), math.sin(t["ang"])
        perce |= ((du * ca + dv * sa) / t["a"]) ** 2 + ((-du * sa + dv * ca) / t["b"]) ** 2 < 1

    # ── 4. collier : chair pleine sur W_COL autour du pli (bord extérieur lobé par la chair de l'image), moins les trous ;
    # relief tiré de la distance au bord : bord arrondi épais autour des trous, plages légèrement creusées ──
    chair_img = ndi.map_coordinates(masque.astype(float), list(img(UU, VV))[::-1], order=1, mode="constant")
    chair_img = ndi.gaussian_filter(chair_img, 0.010 / G)
    col_m = (d_am <= W_PLEIN) | ((chair_img > 0.45) & (d_am <= W_COL + 0.03))
    col_m = ndi.gaussian_filter(col_m.astype(float), 0.012 / G) > 0.5
    col_m &= ~zl & ~sous & ~perce & (np.abs(VV) < 0.95)
    lab_w, _ = ndi.label(col_m | coeur_am)
    col_m &= lab_w == lab_w[int(round(float(iv(0.0)))), int(round(float(iu(0.6))))]
    e_t = ndi.distance_transform_edt(~perce) * G  # distance aux trous gardés : bord arrondi épais autour d'eux
    rond = np.sqrt(1 - (1 - np.clip(e_t / R_BORD, 0, 1)) ** 2)
    e_o = ndi.distance_transform_edt(col_m | coeur_am | perce) * G  # bord extérieur : descente douce, sans rebord
    douce = np.clip(e_o / 0.045, 0, 1) ** 0.7
    rive = np.exp(-(((e_t - 0.8 * R_BORD) / (0.9 * R_BORD)) ** 2)) * np.clip(1 - d_am / 0.14, 0, 1)  # bords des trous près du pli
    th = np.arctan2(VV, UU)

    # ── 5. cordons : repérés là où les axes du relevé franchissent D_DEPART, prolongés en suivant le chaînage des axes
    # jusqu'à une portée inégale ; fourche aiguë là où le relevé bifurque (ou ajoutée aux plus longs) ──
    H_, W_ = masque.shape
    yy, xx = np.mgrid[0:H_, 0:W_]
    lu, lv = loc(xx, yy)
    da_img = ndi.map_coordinates(d_am, [iv(lv), iu(lu)], order=1, mode="nearest")
    dedans_img = ndi.map_coordinates(coeur_am.astype(float), [iv(lv), iu(lu)], order=0, mode="constant") > 0.5
    d_px = lambda p: ndi.map_coordinates(da_img, [np.asarray(p)[:, 1], np.asarray(p)[:, 0]], order=1)
    axes = [reech(np.array(a["pts"]), [], 1.0)[0] for a in rel["axes"]]

    def suites(pt, exclu):  # axes qui partent du nœud pt, orientés depuis lui
        res = []
        for j, a in enumerate(axes):
            if j == exclu:
                continue
            for a_ in (a, a[::-1]):
                if math.hypot(*(a_[0] - pt)) < 3.0 and len(a_) > 3:
                    res.append((j, a_))
        return res

    graines = []
    for i, a in enumerate(axes):
        d = d_px(a)
        for k in range(len(a) - 1):
            if (d[k] - D_DEPART) * (d[k + 1] - D_DEPART) <= 0 and d[k] != d[k + 1]:
                a_ = a if d[k + 1] > d[k] else a[::-1]
                k_ = k if d[k + 1] > d[k] else len(a) - 2 - k
                u, v = loc(*a_[k_])
                if abs(u) < 0.10 and abs(v) > 0.5:  # couloir des tiges centrales
                    continue
                if all(math.hypot(*(a_[k_] - g[1][g[2]])) * s > 0.05 for g in graines):
                    graines.append((i, a_, k_))
                break
    edt = ndi.distance_transform_edt(masque)
    cout = np.where(masque, 1.0 / (edt + 0.7), 25.0)
    cout[dedans_img] = 1e4
    mcp = graph.MCP_Geometric(cout)
    mcp.find_costs(np.argwhere((da_img < 0.01) & ~dedans_img).tolist())
    rng = np.random.default_rng(694)
    cordons = []
    for n_, (i, a_, k_) in enumerate(graines):
        dep = a_[k_]
        ang = math.degrees(math.atan2(*loc(*dep)[::-1])) % 360
        bas = 235 <= ang <= 305
        cible = 0.56 if bas else float(rng.choice([0.24, 0.27, 0.31, 0.36, 0.42]))
        x0, y0 = (int(round(c)) for c in dep)
        dedans = np.array(mcp.traceback((y0, x0)))[:, ::-1].astype(float)
        chemin = list(dedans) + list(a_[k_:])
        cour, bout = i, a_[-1]
        while d_px([bout])[0] < cible:
            su = [(j, b) for j, b in suites(bout, cour) if d_px([b[-1]])[0] > d_px([bout])[0] + 0.01]
            if not su:
                break
            dir0 = np.asarray(chemin[-1]) - np.asarray(chemin[-6])
            j, b = min(su, key=lambda jb: -np.dot(dir0, jb[1][min(5, len(jb[1]) - 1)] - jb[1][0]))
            chemin += list(b[1:])
            cour, bout = j, b[-1]
        chemin = np.array(chemin)
        dc = d_px(chemin)
        if dc.max() > cible:  # coupé à la portée voulue
            chemin = chemin[: int(np.argmax(dc > cible)) + 1]
            branches_px = []
        else:
            branches_px = [b for j, b in suites(chemin[-1], cour) if d_px([b[-1]])[0] > d_px([chemin[-1]])[0]][:2]
        p = np.c_[loc(chemin[:, 0], chemin[:, 1])][::3]
        if len(p) < 6:
            continue
        tck, _ = interpolate.splprep([p[:, 0], p[:, 1]], s=len(p) * E("CHAIR_LISSAGE", 0.014) ** 2, k=3)
        q = np.array(interpolate.splev(np.linspace(0, 1, 120), tck)).T
        gn = q[0] / (np.linalg.norm(q[0]) + 1e-9)
        q = np.r_[[q[0] - gn * WP * 0.6], q]  # départ noyé dans le pli
        q, _, t = reech(q, [], 0.004)
        q = ndi.gaussian_filter1d(q, 2.5, axis=0, mode="nearest")
        branches = []
        for b in branches_px:  # fourche relevée : deux brins courts, effilés
            pb = np.c_[loc(b[:, 0], b[:, 1])]
            lb = np.r_[0, np.cumsum(np.hypot(*np.diff(pb, axis=0).T))]
            pb = pb[lb <= 0.085]
            if len(pb) >= 3:
                branches.append(ndi.gaussian_filter1d(np.r_[[q[-1]], pb[1:]], 1.5, axis=0, mode="nearest"))
        cordons.append({"q": q, "t": t, "bas": bas, "branches": branches if len(branches) == 2 else [], "ang": ang})
    # au moins N_FOURCHES fourches : ajoutées aux plus longs qui n'en ont pas (deux brins à ±24°, légèrement courbés)
    for c in sorted(cordons, key=lambda c: -c["t"][-1]):
        if sum(bool(c_["branches"]) for c_ in cordons) >= N_FOURCHES:
            break
        if c["branches"]:
            continue
        q = c["q"]
        tf = q[-1] - q[-6]
        tf /= np.linalg.norm(tf)
        for sgn in (-1, 1):
            a0 = math.radians(24 * sgn)
            d1 = np.array([tf[0] * math.cos(a0) - tf[1] * math.sin(a0), tf[0] * math.sin(a0) + tf[1] * math.cos(a0)])
            tt = np.linspace(0, 1, 20)[:, None]
            c["branches"].append(q[-1] + d1 * 0.075 * tt + np.array([-d1[1], d1[0]]) * 0.012 * sgn * tt**2)
    # tendons courts : du pli au bord du collier, dans les directions où aucun cordon ne passe (tous les 12°), en
    # suivant la chair de l'image ; ils donnent au collier son relief fibreux
    angs = [c["ang"] for c in cordons] + [math.degrees(math.atan2(t["c"][1], t["c"][0])) % 360 for t in trous]
    tendons = []
    rng_t = np.random.default_rng(7)
    for a_deg in np.arange(3, 360, E("CHAIR_TENDON_PAS", 10)):
        if min([abs((a_deg - a + 180) % 360 - 180) for a in angs] + [99]) < E("CHAIR_TENDON_ECART", 10) or 70 <= a_deg % 180 <= 110:
            continue
        portee = float(rng_t.uniform(E("CHAIR_TENDON_MIN", 0.14), 0.26))
        cand = np.argwhere((np.abs(da_img - portee) < 0.012) & masque)
        cu_, cv_ = loc(cand[:, 1], cand[:, 0])
        da_ = np.abs((np.degrees(np.arctan2(cv_, cu_)) - a_deg + 180) % 360 - 180)
        if len(cand) and da_.min() <= 6:
            y0, x0 = cand[int(np.argmin(da_))]
            tr = np.array(mcp.traceback((int(y0), int(x0))))[:, ::-1].astype(float)
            p = np.c_[loc(tr[:, 0], tr[:, 1])][::3]
        else:  # pas de chair dans l'image : tendon radial jusqu'à la même portée
            dr = np.array([math.cos(math.radians(a_deg)), math.sin(math.radians(a_deg))])
            r0 = next(r_ for r_ in np.arange(0.3, 1.2, 0.005) if d_am[int(round(float(iv(r_ * dr[1])))), int(round(float(iu(r_ * dr[0]))))] > 0.005)
            p = np.outer(np.linspace(r0, r0 + portee, 12), dr)
        if len(p) < 5:
            continue
        tck, _ = interpolate.splprep([p[:, 0], p[:, 1]], s=len(p) * 0.012**2, k=3)
        q = np.array(interpolate.splev(np.linspace(0, 1, 60), tck)).T
        gn = q[0] / (np.linalg.norm(q[0]) + 1e-9)
        q = np.r_[[q[0] - gn * WP * 0.6], q, [q[-1] + (q[-1] - q[-4]) / (np.linalg.norm(q[-1] - q[-4]) + 1e-9) * 0.04]]
        q, _, t = reech(q, [], 0.004)
        tendons.append({"q": ndi.gaussian_filter1d(q, 2.0, axis=0, mode="nearest"), "t": t})
    info["cordons"] = {"tendons_courts": len(tendons), "nombre": len(cordons), "fourches": sum(bool(c["branches"]) for c in cordons),
                       "longueurs": [round(float(c["t"][-1]), 3) for c in sorted(cordons, key=lambda c: c["ang"])]}
    hcord = np.zeros((NY, NX))
    acord = np.zeros((NY, NX, NATT))
    for c in cordons:
        q, t = c["q"], c["t"]
        L = t[-1]
        w0, w1 = (0.095, 0.034) if c["bas"] else (0.08, 0.03)
        x = t / L
        w = w1 + (w0 - w1) * (1 - x) ** 1.1
        if not c["branches"]:  # bout effilé en pointe sur les 0,05 derniers
            bt = lisse((t - (L - 0.05)) / 0.05)
            w = w * (1 - bt) + 0.006 * bt
        hh = 0.5 * w
        dq = ndi.map_coordinates(d_am, [iv(q[:, 1]), iu(q[:, 0])], order=1)
        tcd = np.clip((dq - 0.02) / 0.32, 0, 1)[:, None] ** 0.8
        coul = C_COL * (1 - tcd) + C_BORD * tcd
        cordon(hcord, acord, q, w / 2, hh, coul, PROFIL_C, 0.4)
        for b in c["branches"]:
            nb = len(b)
            xb = np.linspace(0, 1, nb)
            cordon(hcord, acord, b, (w1 / 2) * (1 - xb) + 0.003 * xb, 0.5 * w1 * (1 - xb) ** 1.3 + 0.001, C_BORD, PROFIL_C, 0.4, L)

    for t_ in trous:  # bord épais et arrondi autour de chaque trou, relié au pli par un cordon
        rr_ = float(np.clip(0.22 * math.sqrt(t_["a"] * t_["b"]) + 0.02, 0.026, 0.036))
        a = np.linspace(0, 2 * math.pi, 80)
        ca, sa = math.cos(t_["ang"]), math.sin(t_["ang"])
        ex, ey = (t_["a"] + rr_ * 0.6) * np.cos(a), (t_["b"] + rr_ * 0.6) * np.sin(a)
        p = np.c_[t_["c"][0] + ex * ca - ey * sa, t_["c"][1] + ex * sa + ey * ca]
        x = float(np.clip(t_["da"] / W_COL, 0, 1)) ** 0.8
        cordon(hcord, acord, p, np.full(80, rr_), np.full(80, 0.85 * rr_), C_COL * (1 - x) + C_BORD * x, 1.0, 0.4)
        x0, y0 = (int(round(float(v_))) for v_ in img(*t_["c"]))
        tr = np.array(mcp.traceback((y0, x0)))[:, ::-1].astype(float)
        p = np.c_[loc(tr[:, 0], tr[:, 1])]
        if len(p) >= 6 and t_["da"] > 0.03:
            p = ndi.gaussian_filter1d(p[::2], 2.0, axis=0, mode="nearest")
            gn = p[0] / (np.linalg.norm(p[0]) + 1e-9)
            p = np.r_[[p[0] - gn * WP * 0.6], p]
            cordon(hcord, acord, p, 0.032, 0.03, C_COL, PROFIL_C, 0.4)
    for c in tendons:
        q, t = c["q"], c["t"]
        x = t / t[-1]
        w = E("CHAIR_TENDON_W1", 0.032) + E("CHAIR_TENDON_W0", 0.055) * (1 - x) ** 1.2
        bt = lisse((x - 0.75) / 0.25)
        w = w * (1 - bt) + 0.006 * bt
        cordon(hcord, acord, q, w / 2, 0.5 * w, C_COL * 0.8 + C_RIVE * 0.2, PROFIL_C, 0.4)

    if TRACES:  # couronne tracée à la main : ni trous percés, ni collier, ni tendons générés
        trous, cordons = [], []
        perce = np.zeros((NY, NX), bool)
        hcord, acord, info["traces"] = cordons_traces(loc, masque, s, d_am, coeur_am)
        info["pieds"] = pieds_manquants(rel, s, masque, img, z_pied, ouverture, d_am, hcord, acord)
        info["trous"], info["cordons"] = "aucun percé (tracé)", "tracés"

    # ── 6. assemblage : palmures = nappe tendue entre tendons et cordons voisins (fermeture), creusée au milieu,
    # limitée à la zone lobée du collier, bord arrondi épais autour des trous ; cordons et tendons en relief dessus ──
    # nappe basse du collier : pleine dans la zone lobée, descente douce au bord extérieur, bord arrondi aux trous
    nappe = (H_COL0 + (H_COL1 - H_COL0) * np.clip(d_am / W_COL, 0, 1)) * rond * douce
    nappe[~col_m] = 0
    if TRACES:
        nappe[:] = 0
    _, ind = ndi.distance_transform_edt(acord[..., :3].sum(-1) == 0, return_indices=True)
    a_nap = acord[ind[0], ind[1]].copy()
    a_nap[..., :3] = a_nap[..., :3] * (1 - E("CHAIR_RIVE", 0.5) * rive[..., None]) + C_RIVE * E("CHAIR_RIVE", 0.5) * rive[..., None]
    a_nap[..., 3] = 0.42
    a_nap[..., 4], a_nap[..., 5] = d_am, th * (0.45 + d_am)  # fibres des nappes : tour de l'amande
    base = np.maximum(hc, nappe)
    a_base = np.where((nappe > hc)[..., None], a_nap, ac)
    haut = np.maximum(base, nappe + E("CHAIR_K_CORDONS", 0.85) * hcord)  # tendons et cordons en arêtes sur la nappe
    a_tout = np.where((hcord > 0.6 * base)[..., None] & (hcord > 0.004)[..., None], acord, a_base)
    if TRACES:
        # chair commune sur les SOUDE premiers studs autour du pli : fermeture du relief (congé ≥ 0,03), creusée
        # entre deux cordons, seulement là où l'image montre de la chair (ses trous restent ouverts)
        chair_img = ndi.map_coordinates(masque.astype(float), list(img(UU, VV))[::-1], order=1, mode="constant")
        chair_img = ndi.gaussian_filter(chair_img, E("CHAIR_LISSE_IMG", 0.003) / G) > 0.5
        n_ = int(round(E("CHAIR_CONGE", 0.03) / G))
        disque = np.hypot(*np.mgrid[-n_ : n_ + 1, -n_ : n_ + 1]) <= n_
        ferme = ndi.grey_closing(np.maximum(haut, np.where(coeur_am, H_PLI * 0.8, 0)), footprint=disque)
        k_s = 1 - lisse((d_am - 0.6 * SOUDE) / (0.4 * SOUDE))
        d_c = ndi.distance_transform_edt(hcord < 0.006) * G
        nappe2 = ferme * (0.55 + 0.45 * np.exp(-d_c / 0.015)) * k_s
        nappe2[~chair_img | coeur_am | zl | sous] = 0
        zn = nappe2 > haut
        haut = np.maximum(haut, nappe2)
        a_tout = np.where(zn[..., None], a_nap, a_tout)
        # trous fermés par la couronne : fond en ombre profonde (bord épais, intérieur sombre)
        chair_m = haut > 0.004
        trous_m = ndi.binary_fill_holes(chair_m | zl) & ~chair_m & ~zl & ~sous
        lab_t, n_t = ndi.label(trous_m)
        tailles = np.bincount(lab_t.ravel()) * G * G
        garde_t = np.isin(lab_t, [k for k in range(1, n_t + 1) if tailles[k] > 0.018**2])
        if E("CHAIR_FOND_TROUS", 0) > 0:  # désactivé (reprise 4) : la pierre grise reste visible au fond des trous
            haut[garde_t] = 0.0015
            a_tout[garde_t, :3] = C_TROU
            a_tout[garde_t, 3] = 0.85
        info["trous_fond"] = int(sum(1 for k in range(1, n_t + 1) if tailles[k] > 0.018**2))
    haut = ndi.gaussian_filter(haut, E("CHAIR_FLOU", 1.2 if TRACES else 0.8))  # congé des soudures (~0,01)
    # seuil après congé : haut près du pli (garde les écarts entre cordons voisins), bas au loin (garde les bouts fins)
    seuil = np.where(d_am < 0.10, E("CHAIR_SEUIL", 0.008), 0.0015) if TRACES else 0.003
    haut[(haut < seuil) | sous | perce] = 0
    haut[g_] = np.maximum(haut[g_], 0.003)
    lab_c, _ = ndi.label((haut > 0) | zl)  # miettes détachées de l'amande retirées (on garde ce qui touche la lèvre)
    attache = np.unique(lab_c[ndi.binary_dilation(zl, iterations=2) & (lab_c > 0)])
    haut[~np.isin(lab_c, attache)] = 0
    vide = (haut > 0) & (a_tout[..., :3].sum(-1) == 0)
    _, ind = ndi.distance_transform_edt(a_tout[..., :3].sum(-1) == 0, return_indices=True)
    a_tout[vide] = a_tout[ind[0][vide], ind[1][vide]]
    for k in range(3):
        a_tout[..., k] = ndi.gaussian_filter(a_tout[..., k] * (haut > 0), 1.0) / np.maximum(ndi.gaussian_filter((haut > 0).astype(float), 1.0), 1e-6)

    # zones de mesure : 1 gouttière, 2 lèvre, 3 pli, 4 cordons et collier (base) ; distance au bord extérieur de la lèvre
    zones = np.zeros((NY, NX), np.int8)
    zones[g_ & (d_b > 0.008)] = 1
    zones[z_levre > 0] = 2
    zones[(z_pli > 0) & (haut > 0.02) & ~zl] = 3
    zones[(haut > 0.02) & (d_am > 0.02) & (d_am < 0.22) & ~zl] = 4
    d_levre = ndi.distance_transform_edt(~(ndi.binary_fill_holes(z_pied > 0) | ouverture)) * G
    chair = (haut > 0.003) | (z_pied > 0)
    z = haut > h
    h_tout = np.where(z, haut, h)
    a_aff = np.where(z[..., None], a_tout, att)
    return {"h": h_tout, "att": a_aff, "info": info, "trous": trous, "cordons": cordons, "pied": z_pied > 0, "levres": levres,
            "hc": haut, "ac": a_tout, "zones": zones, "d_levre": d_levre, "chair": chair}


# Cette méthode permet de construire la couronne à partir des cordons tracés à la main sur l'image : chaque courbe est
# recalée au départ sur le pli de l'amande redressée (décalage fondu sur 0,15), lissée, et balayée avec une largeur
# mesurée sur l'image (bornée par son calibre) qui s'affine vers le bout ; union des volumes, pointes effilées.
def cordons_traces(loc, masque, s, d_am, coeur_am):
    tr = json.loads(TRACES.read_text(encoding="utf-8"))["cordons"]
    edt = ndi.distance_transform_edt(masque)
    h = np.zeros((NY, NX))
    a = np.zeros((NY, NX, NATT))
    _, ind = ndi.distance_transform_edt(~coeur_am, return_indices=True)
    bouts = [tuple(c["pts"][-1]) for c in tr]
    departs = [tuple(c["pts"][0]) for c in tr]
    info = {"cordons": len(tr), "boucles": sum(bool(c.get("boucle")) for c in tr), "fourches": 0, "largeurs_base": []}
    rng_p = np.random.default_rng(694)
    # boucles : trou allongé (étiré de 1,35 vers l'extérieur, resserré de 0,8 en travers), pas une rondelle
    for c in tr:
        if c.get("boucle"):
            pp = np.array(c["pts"], float)
            base = (pp[0] + pp[-1]) / 2
            ax = pp.mean(0) - base
            ax /= np.linalg.norm(ax) + 1e-9
            pe = np.array([-ax[1], ax[0]])
            rel_ = pp - base
            c["pts"] = (base + np.outer(rel_ @ ax * 1.35, ax) + np.outer(rel_ @ pe * 0.8, pe)).tolist()
    # fourches : celles du tracé (deux brins qui partent du bout d'un cordon), complétées aux bouts libres les plus longs
    libres = [k for k, c in enumerate(tr) if not c.get("boucle") and tuple(c["pts"][-1]) not in departs]
    lg_px = {k: float(np.hypot(*np.diff(np.array(tr[k]["pts"], float), axis=0).T).sum()) for k in libres}
    n_trace = len({tuple(c["pts"][-1]) for c in tr if tuple(c["pts"][-1]) in departs})
    a_fendre = set(sorted(libres, key=lambda k: -lg_px[k])[: max(0, int(E("CHAIR_N_FOURCHES", 9)) - n_trace)])
    info["fourches"] = n_trace + len(a_fendre)
    for n_c, c in enumerate(tr):
        px = np.array(c["pts"], float)
        p = np.c_[loc(px[:, 0], px[:, 1])]
        # départ recalé sur le pli : on rentre de 0,25 × largeur du pli dans l'amande, décalage fondu le long du cordon
        lg = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
        j, i = int(round(float(iv(p[0, 1])))), int(round(float(iu(p[0, 0]))))
        if d_am[j, i] > -1:
            cible = np.array([UU[ind[0][j, i], ind[1][j, i]], VV[ind[0][j, i], ind[1][j, i]]])
            dirn = cible - p[0]
            nrm = np.linalg.norm(dirn)
            dec = dirn * (1 + WP * 0.25 / nrm) if nrm > 1e-6 else np.zeros(2)
            p = p + np.outer(np.clip(1 - lg / 0.15, 0, 1), dec)
        if c.get("boucle"):  # le retour d'une boucle se pose aussi sur le pli s'il en est proche
            j, i = int(round(float(iv(p[-1, 1])))), int(round(float(iu(p[-1, 0]))))
            if d_am[j, i] < 0.05:
                cible = np.array([UU[ind[0][j, i], ind[1][j, i]], VV[ind[0][j, i], ind[1][j, i]]])
                dirn = cible - p[-1]
                nrm = np.linalg.norm(dirn)
                if nrm > 1e-6:
                    p = p + np.outer(np.clip(1 - (lg[-1] - lg) / 0.10, 0, 1), dirn * (1 + WP * 0.25 / nrm))
        k = min(3, len(p) - 1)
        tck, _ = interpolate.splprep([p[:, 0], p[:, 1]], s=len(p) * 0.004**2, k=k)
        q = np.array(interpolate.splev(np.linspace(0, 1, 200), tck)).T
        q, _, t = reech(q, [], 0.004)
        L = t[-1]
        x = t / L
        # largeur relevée sur l'image (2 × distance au bord du masque), sur le premier quart, bornée par le calibre
        xs_img = np.array(c["pts"], float)
        w_img = 2 * float(np.median(ndi.map_coordinates(edt, [xs_img[: max(2, len(xs_img) // 3), 1], xs_img[: max(2, len(xs_img) // 3), 0]], order=1))) * s
        lo, hi = CALIBRES[c["calibre"]]
        w0 = float(np.clip(w_img * E("CHAIR_K_LARGEUR", 1.25), lo, hi))
        info["largeurs_base"].append(round(w0, 3))
        libre = not c.get("boucle") and tuple(c["pts"][-1]) not in departs and n_c not in a_fendre
        branche = tuple(c["pts"][0]) in bouts
        w1 = max(0.012, 0.38 * w0)
        if c.get("boucle"):  # deux cordons qui s'écartent et se rejoignent : gros d'un côté, fin de l'autre
            w = w0 * (1 - 0.5 * lisse((x - 0.3) / 0.4))
            ev = 1 + (EVASE - 1) * np.exp(-t / L_EVASE)
        else:
            w = w1 + (w0 - w1) * (1 - x) ** 1.4
            ev = 1 + (EVASE - 1) * np.exp(-t / L_EVASE)  # base évasée, comme une racine ou un tendon
        if not branche:
            w = w * np.minimum(ev, EVASE)
        if libre:  # pointe : longueur et finesse variées d'un cordon à l'autre
            lt = float(rng_p.uniform(0.02, 0.07))
            bt = lisse((t - (L - lt)) / lt)
            w = w * (1 - bt) + float(rng_p.uniform(0.003, 0.012)) * bt
        # section aplatie près de l'amande (hauteur 0,33 × largeur), plus ronde dans le dernier tiers (0,55)
        kh = 0.45 + 0.1 * lisse((x - 0.66) / 0.34)  # assez haut pour prendre la lumière
        dq0 = ndi.map_coordinates(d_am, [iv(q[:, 1]), iu(q[:, 0])], order=1)
        w = w * (1 + 0.2 * np.clip(1 - dq0 / 0.10, 0, 1))  # élargis près de l'amande : les bases se touchent
        if branche:  # brin de fourche : il part fin
            w = np.minimum(w, w0 * (0.75 + 0.25 * x))
        dq = ndi.map_coordinates(d_am, [iv(q[:, 1]), iu(q[:, 0])], order=1)
        tcd = np.clip((dq - 0.03) / 0.25, 0, 1)[:, None] ** 0.8
        coul = C_COL * (1 - tcd) + C_BORD * tcd
        cordon(h, a, q, w / 2, kh * w, coul, PROFIL_C, 0.25)
        if n_c in a_fendre:  # fourche aiguë au bout : deux brins à ±22°, légèrement courbés, qui finissent en pointe
            tf = q[-1] - q[-6]
            tf /= np.linalg.norm(tf)
            for sgn, lb in ((-1, 0.065), (1, 0.05)):
                a0 = math.radians(22 * sgn)
                d1 = np.array([tf[0] * math.cos(a0) - tf[1] * math.sin(a0), tf[0] * math.sin(a0) + tf[1] * math.cos(a0)])
                tt = np.linspace(0, 1, 18)[:, None]
                br = q[-1] + d1 * lb * tt + np.array([-d1[1], d1[0]]) * 0.008 * sgn * tt**2
                wb = w[-1] * (1 - tt[:, 0]) ** 1.1 + 0.003
                cordon(h, a, br, wb / 2, 0.55 * wb, C_BORD, PROFIL_C, 0.25)
    # crêtes beige rosé seulement près du pli (moins de 0,10) : là où le cordon est le plus haut
    crete = np.clip(h / np.maximum(ndi.maximum_filter(h, size=int(0.03 / G) | 1), 1e-6), 0, 1) ** 4
    pres = np.clip(1 - d_am / 0.10, 0, 1) * (h > 0)
    k_ = (E("CHAIR_CRETE_BEIGE", 0.55) * crete * pres)[..., None]
    a[..., :3] = a[..., :3] * (1 - k_) + C_RIVE * k_
    return h, a, info


# Cette méthode permet de dédoubler les cordons là où l'image montre une crête de chair que le tracé ne couvre pas :
# sur l'anneau à 0,15 du bord extérieur de la lèvre, chaque segment de chair de l'image sans chair du modèle à moins de
# 0,02 reçoit un « pied » qui part du pli, passe par ce segment et rejoint le cordon voisin (ou s'effile sur 0,08).
def pieds_manquants(rel, s, masque, img, z_pied, ouverture, d_am, hcord, acord):
    ang = np.radians(rel["angles_deg"])
    ro = np.array([v if v is not None else np.nan for v in rel["r_out"]]) * s
    r_g = np.hypot(UU, VV)
    th_g = np.arctan2(VV, UU) % (2 * np.pi)
    d_img = r_g - np.interp(th_g, ang, ro, period=2 * np.pi)  # distance au bord de la lèvre de l'image
    chair_img = ndi.map_coordinates(masque.astype(float), list(img(UU, VV))[::-1], order=1, mode="constant") > 0.5
    lev = ndi.binary_fill_holes(z_pied > 0) | ouverture
    d_mod = ndi.distance_transform_edt(~lev) * G
    anneau_i = (np.abs(d_img - 0.15) < 0.006) & (np.abs(VV) < 0.75) & chair_img
    lab, n = ndi.label(anneau_i, structure=np.ones((3, 3)))
    ajout = 0
    for k in range(1, n + 1):
        zz = lab == k
        if zz.sum() * G < 0.015:
            continue
        a0 = float(np.arctan2(VV[zz].mean(), UU[zz].mean()))
        dr = np.array([math.cos(a0), math.sin(a0)])
        rs_ = np.arange(0.3, 1.2, G)
        pts = rs_[:, None] * dr
        jj = np.clip(np.round(iv(pts[:, 1])).astype(int), 0, NY - 1)
        ii = np.clip(np.round(iu(pts[:, 0])).astype(int), 0, NX - 1)
        dm = d_mod[jj, ii]
        if not (dm > 0.15).any():
            continue
        k15 = int(np.argmax(dm >= 0.15))
        p15 = pts[k15]
        # chair du modèle à moins de 0,02 de ce point, sur l'anneau du modèle ?
        j0, i0 = int(round(float(iv(p15[1])))), int(round(float(iu(p15[0]))))
        n2 = int(round(0.02 / G))
        voisin = hcord[max(0, j0 - n2) : j0 + n2 + 1, max(0, i0 - n2) : i0 + n2 + 1] > 0.006
        if voisin.any():
            continue
        k0 = int(np.argmax(d_am[jj, ii] > 0.0)) - int(round(0.03 / G))  # départ dans le pli
        p0 = pts[max(k0, 0)]
        # arrivée : chair de cordon la plus proche entre 0,22 et 0,32 du bord de la lèvre, à moins de 0,10 de la direction
        cand = (hcord > 0.008) & (d_mod > 0.22) & (d_mod < 0.32)
        yy_, xx_ = np.nonzero(cand)
        if len(yy_):
            cu, cv = UU[yy_, xx_], VV[yy_, xx_]
            dist = np.hypot(cu - p15[0], cv - p15[1])
            kk = int(np.argmin(dist))
            p2 = np.array([cu[kk], cv[kk]]) if dist[kk] < 0.12 else p15 + dr * 0.08
        else:
            p2 = p15 + dr * 0.08
        tt = np.linspace(0, 1, 40)[:, None]
        q = (1 - tt) ** 2 * p0 + 2 * (1 - tt) * tt * p15 + tt**2 * p2  # passe près du segment relevé
        x = tt[:, 0]
        w = 0.026 + 0.012 * (1 - x) + 0.03 * np.exp(-x * 0.2 / L_EVASE)
        coul = C_COL * (1 - x[:, None] * 0.6) + C_BORD * x[:, None] * 0.6
        cordon(hcord, acord, q, w / 2, (0.45 + 0.1 * x) * w, coul, PROFIL_C, 0.25)
        ajout += 1
    return ajout


# Cette méthode permet de mailler la lèvre par balayage : le long de chaque gros cordon (gauche, droit), une section
# en dôme asymétrique (versant intérieur abrupt qui plonge dans la gouttière, versant extérieur doux), avec zones
# jaune-orangé sur la crête et brun-rouge dans les creux. Elle s'arrête avant les pointes, où le cordon du champ de
# hauteur prend le relais (les deux côtés y fusionnent) ; ses bouts s'y enfoncent.
def balayer(levres):
    verts, faces, atts = [], [], []
    for sg in (-1, 1):
        L = levres[sg]
        p = L["p"]
        tg = np.gradient(p, axis=0)
        courb = np.abs(np.gradient(np.unwrap(np.arctan2(tg[:, 1], tg[:, 0]))))
        poids = np.cumsum(1 + 125 * ndi.gaussian_filter1d(courb, 6))
        ks = np.unique(np.searchsorted(poids, np.linspace(poids[0], poids[-1], N_BALAYAGE)).clip(0, len(p) - 1))
        lg = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
        jaune = variation(lg, 11 + sg)
        rug = variation(lg, 23 + sg, 0.05)
        base = len(verts)
        nsec = 0
        for k in ks:
            c, w, H = p[k], L["w"][k], L["H"][k]
            f = float(np.clip(min(lg[k] - lg[ks[0]], lg[ks[-1]] - lg[k]) / 0.04, 0, 1))
            f = 0.6 + 0.4 * f * f * (3 - 2 * f)
            ri, ro, H = F_INT * w * (0.5 + 0.5 * f), (1 - F_INT) * w * (0.5 + 0.5 * f), H * f
            tk = tg[k] / (np.linalg.norm(tg[k]) + 1e-12)
            n = sg * np.array([tk[1], -tk[0]])
            crete = C_LEVRE * (1 - 0.7 * lisse((jaune[k] - 0.45) / 0.35)) + C_CRETE * 0.7 * lisse((jaune[k] - 0.45) / 0.35)
            g = 0.55 + 0.06 * rug[k]  # crête mate
            sec = [(-ri - 0.004, -0.003, C_GOUT_FOND, 0.6), (-ri, 0.002, C_LISERE, 0.45)]
            for dd in (0.95, 0.8, 0.55, 0.3, 0.12):  # versant intérieur : abrupt, liseré rouge à son pied
                hh = H * (1 - dd**2.4) ** 0.85
                k_l = lisse((dd - 0.05) / 0.3)  # versant intérieur rouge presque jusqu'à la crête
                cc = C_LISERE * k_l + crete * (1 - k_l)
                sec.append((-dd * ri, hh, cc, 0.4 * dd + g * (1 - dd)))
            sec.append((0.0, H, crete, g))  # crête pincée : les points voisins sont à ±0,12 × largeur
            for dd in (0.12, 0.3, 0.5, 0.7, 0.88):  # versant extérieur : concave, doux
                hh = H * (1 - dd) ** 1.5
                sec.append((dd * ro, hh, crete * (1 - dd) + C_LEVRE * 0.8 * dd + C_CREUX * 0.2 * dd, g * (1 - dd) + 0.42 * dd))
            sec.append((ro, 0.002, C_CREUX, 0.45))
            sec.append((ro + 0.006, -0.004, C_SILLON, 0.6))
            for dd, hh, cc, gg in sec:
                q = c + n * dd
                verts.append((max(sg * q[0], 0.0) * sg, q[1], hh))  # rien ne traverse l'axe
                atts.append([*cc, gg, dd, lg[k]])
            nsec = len(sec)
        for a in range(len(ks) - 1):
            for j in range(nsec - 1):
                q = [base + a * nsec + j, base + a * nsec + j + 1, base + (a + 1) * nsec + j + 1, base + (a + 1) * nsec + j]
                if sg < 0:
                    q = q[::-1]
                faces += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    a = np.array(atts)
    a[:, :3] = np.clip(a[:, :3], 0, 1)
    return np.array(verts), np.array(faces), a


# Cette méthode permet de mailler le champ de hauteur (deux triangles par case, jupe enfoncée dans la pierre au bord).
def mailler(h, att):
    dom = h > 0.002
    large = ndi.binary_dilation(dom, structure=np.ones((3, 3)))
    hh = np.where(dom, h, -0.006)
    idx = -np.ones(h.shape, int)
    idx[large] = np.arange(large.sum())
    verts = np.c_[UU[large], VV[large], hh[large]]
    _, ind = ndi.distance_transform_edt(~dom, return_indices=True)
    a = att[ind[0][large], ind[1][large]]
    q = large[:-1, :-1] & large[1:, :-1] & large[:-1, 1:] & large[1:, 1:] & (dom[:-1, :-1] | dom[1:, :-1] | dom[:-1, 1:] | dom[1:, 1:])
    i0, i1, i2, i3 = idx[:-1, :-1][q], idx[:-1, 1:][q], idx[1:, 1:][q], idx[1:, :-1][q]
    faces = np.r_[np.c_[i0, i1, i2], np.c_[i0, i2, i3]]
    return verts, faces, a


# Cette méthode permet de rendre un aperçu ombré du relief (lumière en haut à gauche) à côté de l'image, au même cadrage.
def apercu(h, col):
    gy, gx = np.gradient(h, G)
    n = np.dstack([-gx, -gy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    lum = np.array([-0.55, 0.55, 0.62])
    lum /= np.linalg.norm(lum)
    omb = np.clip(n @ lum, 0, 1)
    spec = np.clip(n @ (lum + [0, 0, 1]) / np.linalg.norm(lum + [0, 0, 1]), 0, 1) ** 60
    im = col * 2.0 * (0.25 + 1.1 * omb[..., None]) + 0.4 * spec[..., None]
    im[h <= 0.002] = (0.22, 0.20, 0.20)
    d = np.hypot(UU, VV)
    globe = (d < R) & (np.sqrt(np.clip(R * R - d * d, 0, None)) > h)
    im[globe] = (0.85, 0.75, 0.70)
    im[globe & (d > 0.30)] = (0.55, 0.2, 0.2)
    im[globe & (d < 0.165)] = (0.35, 0.28, 0.5)
    out = Image.fromarray((np.clip(im[::-1], 0, 1) * 255).astype(np.uint8))
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    s = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
    cg = rel["centre"]
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB").crop(
        (int(cg[0] + U0 / s), int(cg[1] - V1 / s), int(cg[0] + U1 / s), int(cg[1] - V0 / s))).resize(out.size, Image.LANCZOS)
    pl = Image.new("RGB", (out.width * 2 + 8, out.height))
    pl.paste(ref, (0, 0))
    pl.paste(out, (out.width + 8, 0))
    k = 1000 / pl.height
    pl.resize((int(pl.width * k), 1000), Image.LANCZOS).save(DOS / "apercu.png")


def main():
    r = construire()
    info, levres = r["info"], r["levres"]
    # champ de hauteur : sans l'empreinte de la lèvre (balayée à part), sauf un liseré glissé sous son pied, et sauf aux
    # pointes, où le cordon du champ de hauteur recouvre le bout de la lèvre balayée
    coeur = ndi.binary_erosion(r["pied"], iterations=2) & (np.abs(VV) < min(L["v_l"] for L in levres.values()) - 0.15)
    np.save(DOS / "zones.npy", r["zones"])
    np.save(DOS / "d_levre.npy", np.where(r["chair"], r["d_levre"], -1).astype(np.float32))
    verts, faces, att = mailler(np.where(coeur, 0, r["hc"]), r["ac"])
    vl, fl, al = balayer(levres)
    np.savez_compressed(DOS / "bourrelet_dense.npz", verts=verts.astype(np.float32), faces=faces.astype(np.int32), att=att.astype(np.float32),
                        verts_l=vl.astype(np.float32), faces_l=fl.astype(np.int32), att_l=al.astype(np.float32))
    h = r["h"]
    np.save(DOS / "hauteur.npy", h.astype(np.float32))
    jc, ic = int(round(float(iv(0)))), int(round(float(iu(0))))
    info["contour_int"] = np.round(contour_int(200), 4).tolist()  # bord intérieur de la lèvre (moitié droite)
    info.update({"triangles_levre": int(len(fl)), "triangles_dense": int(len(faces)), "h_max": round(float(h.max()), 4),
                 "h_levre": round(float(max(L["H"].max() for L in levres.values())), 4),
                 "grille": {"u0": U0, "v0": V0, "pas": G, "nx": NX, "ny": NY},
                 "coupe_u": {"u": us.round(4).tolist(), "h": h[jc].round(4).tolist()},
                 "coupe_v": {"v": vs.round(4).tolist(), "h": h[:, ic].round(4).tolist()},
                 "trous_liste": [{k: (round(v, 4) if isinstance(v, float) else [round(x, 4) for x in v]) for k, v in t.items()} for t in r["trous"]]})
    (DOS / "bourrelet.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")
    apercu(h, r["att"][..., :3])
    print("BOURRELET", NOM, {k: info.get(k) for k in ("variante", "ouverture", "levre", "trous", "cordons", "traces", "triangles_dense", "h_max")})


if __name__ == "__main__":
    main()
