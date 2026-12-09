# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 1 (#694) : bourrelet autour de l'œil (lèvre, pli, couronne de cordons, palmures, trous), sans veines.
# Construction : des cordons (courbes lissées, rayon et hauteur décroissants, section en dôme) posés sur un champ de
# hauteur au-dessus de la face ; soudures par fermeture morphologique (nappe concave entre deux cordons voisins).
#   uv run chair_bourrelet.py <P|M> [nom]
# Entrées : controle/chair0_releve.json, controle/chair0_masque.npy, controle/releve.json.
# Sorties : chair/<nom>/bourrelet_dense.npz (sommets locaux u, v, h ; faces ; couleurs), chair/<nom>/bourrelet.json
# (paramètres, trous, cordons, coupes), chair/<nom>/apercu.png (image | relief ombré, même cadrage).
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
G = E("CHAIR_PAS", 0.006)  # pas de la grille (studs)
U0, U1, V0, V1 = -1.20, 1.20, -1.30, 1.32
ETENDUE = E("CHAIR_ETENDUE", 0.36)  # distance au bord du cœur de l'amande (sans les tiges) où la couronne s'arrête
# (0,45 au-delà de l'amande de l'image, dont le pli finit à 0,46 sur les côtés, contre 0,55 ici)
W_EXT = E("CHAIR_COLLIER", 0.15)  # largeur du collier percé (palmures) autour de l'amande
H_WEB, R_BORD, SAG = E("CHAIR_H_COLLIER", 0.036), E("CHAIR_R_BORD", 0.020), E("CHAIR_CREUX", 0.45)
# lèvre : demi-largeurs gauche et droite (lèvre plus large à droite, relevé 0,03 à 0,09), hauteur de la crête
RL = {-1: E("CHAIR_RL_G", 0.030), 1: E("CHAIR_RL_D", 0.038)}
H_LEVRE = E("CHAIR_H_LEVRE", 0.125 if VAR == "M" else 0.095)
# P : bord intérieur de la lèvre à 0,40 sur les côtés (gouttière de 0,03 devant le globe de 0,37)
# M : la lèvre coupe le globe à 0,352 vu de face (72° de l'axe) ; sa crête doit dépasser 0,114 à cet endroit
RP, H_PLI, JEU = E("CHAIR_RP", 0.026), E("CHAIR_H_PLI", 0.040), E("CHAIR_SILLON", 0.014)
H_CORDON = E("CHAIR_H_CORDON", 0.050)
PROFIL_C = E("CHAIR_PROFIL_C", 0.85)  # cordons de la couronne : section plus plate que la lèvre
R_PALMURE = E("CHAIR_PALMURE", 0.045)  # rayon de fermeture : deux cordons plus proches que 2 × ce rayon se soudent
F_PALMURE = E("CHAIR_F_PALMURE", 0.45)  # hauteur du creux de la nappe par rapport aux cordons qu'elle relie

# couleurs d'albédo (sRVB), recalées pour que le rendu de face retombe sur les RVB mesurés sur l'image
C_LEVRE = np.array([166, 118, 105]) / 255
C_PLI = np.array([80, 40, 38]) / 255
C_GOUT = np.array([112, 30, 34]) / 255
C_SILLON = np.array([70, 26, 26]) / 255
C_BASE = np.array([96, 52, 60]) / 255  # cordon à la base : rose rouge (beige seulement contre la lèvre)
C_BORD = np.array([42, 23, 30]) / 255  # cordon au loin : bordeaux

PROFIL = E("CHAIR_PROFIL", 0.62)  # exposant du dôme : 0,5 = demi-ellipse (bords verticaux), plus haut = bords en pente
N_BALAYAGE = int(E("CHAIR_N_BALAYAGE", 34))  # sections le long de chaque moitié de lèvre

us = np.arange(U0, U1 + G / 2, G)
vs = np.arange(V0, V1 + G / 2, G)
NX, NY = len(us), len(vs)
UU, VV = np.meshgrid(us, vs)
iu = lambda u: (np.asarray(u) - U0) / G
iv = lambda v: (np.asarray(v) - V0) / G


# Cette méthode permet de rééchantillonner une courbe (points, valeurs associées) à pas constant le long de son tracé.
def reech(pts, vals, pas):
    pts = np.asarray(pts, float)
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(pts, axis=0).T))]
    n = max(2, int(d[-1] / pas) + 1)
    t = np.linspace(0, d[-1], n)
    p = np.c_[np.interp(t, d, pts[:, 0]), np.interp(t, d, pts[:, 1])]
    return p, [np.interp(t, d, np.asarray(v, float)) if np.ndim(v) == 1 else np.c_[[np.interp(t, d, np.asarray(v)[:, k]) for k in range(3)]].T for v in vals], t


# Cette méthode permet de poser un cordon sur le champ de hauteur : le long de la courbe, un dôme de rayon et de hauteur
# donnés (section en demi-ellipse) ; la couleur du cordon le plus haut l'emporte.
def cordon(h, col, pts, rad, haut, coul, profil=None):
    profil = PROFIL if profil is None else profil
    p, (r_, h_, c_), _ = reech(pts, [rad, haut, coul], 0.003)
    for (u, v), r, hh, c in zip(p, r_, h_, c_):
        if r <= 0 or hh <= 0:
            continue
        i0, i1 = max(0, int(iu(u - r)) - 1), min(NX, int(iu(u + r)) + 3)
        j0, j1 = max(0, int(iv(v - r)) - 1), min(NY, int(iv(v + r)) + 3)
        if i1 <= i0 or j1 <= j0:
            continue
        d2 = ((UU[j0:j1, i0:i1] - u) ** 2 + (VV[j0:j1, i0:i1] - v) ** 2) / (r * r)
        val = hh * np.clip(1 - d2, 0, 1) ** profil
        z = val > h[j0:j1, i0:i1]
        h[j0:j1, i0:i1][z] = val[z]
        col[j0:j1, i0:i1][z] = c


# Bord intérieur de la lèvre (côté droit, moitié haute) : moyenne du contour relevé à droite et à gauche (miroir),
# redressée sur l'axe et mise à 0,40 sur les côtés (P) ; ogive régulière à partir de v = 0,2, pointe à 0,55.
INT = [(0.400, 0.0), (0.395, 0.10), (0.362, 0.20), (0.310, 0.30), (0.257, 0.35), (0.190, 0.40), (0.121, 0.45), (0.065, 0.50), (0.0, 0.55)]


# Cette méthode permet de tracer l'axe d'un des deux gros cordons de la lèvre (côté sg), ou de son pli : le bord
# intérieur décalé de d vers l'extérieur, puis une tige le long de l'axe de l'arme au-delà de chaque pointe.
def axe_levre(sg, d, e_tige, v_bas, v_haut, rentre=0.0):
    c = np.array([(x, -v) for x, v in INT[:0:-1]] + INT)
    tck, _ = interpolate.splprep([c[:, 0], c[:, 1]], s=0, k=3)
    p = np.array(interpolate.splev(np.linspace(0, 1, 240), tck)).T
    p[:, 0] -= rentre * np.clip(1 - (p[:, 1] / 0.42) ** 2, 0, 1)  # M : la lèvre rentre sur le globe, sur les côtés
    t = np.gradient(p, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    q = p + np.c_[t[:, 1], -t[:, 0]] * d
    q = q[q[:, 0] >= e_tige]
    bas = np.c_[np.full(20, e_tige), np.linspace(v_bas, q[0, 1] - 0.05, 20)]
    haut = np.c_[np.full(20, e_tige), np.linspace(q[-1, 1] + 0.05, v_haut, 20)]
    arc = q.copy()
    q, _, _ = reech(np.r_[bas, q, haut], [], 0.004)
    q = ndi.gaussian_filter1d(q, 3.5, axis=0, mode="nearest")
    q[:, 0] *= sg
    arc[:, 0] *= sg
    return q, arc


def construire():
    rel = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
    rep = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]
    masque = np.load(OUT / "chair0_masque.npy")
    s, cg = rep["s"], rel["centre"]
    loc = lambda x, y: ((np.asarray(x) - cg[0]) * s, -(np.asarray(y) - cg[1]) * s)  # px image → studs locaux
    img = lambda u, v: (cg[0] + np.asarray(u) / s, cg[1] - np.asarray(v) / s)
    info = {"variante": VAR, "h_levre": H_LEVRE, "pas": G}
    sous = np.hypot(UU, VV) < R + 0.016  # rien ne passe sous le globe : la cornée frôle la face à 49,5° (et la décimation déplace les sommets)

    # ── 1. lèvre : deux gros cordons, gauche et droit, qui s'écartent autour du globe et se ressoudent en tige ──
    h = np.zeros((NY, NX))  # lèvre et gouttière (aperçu et zones ; le maillage de la lèvre est balayé)
    col = np.zeros((NY, NX, 3))
    axes_l, axes_p, arcs_l, arcs_p, levres = {}, {}, {}, {}, {}
    for sg in (-1, 1):
        rl = RL[sg]
        rentre = 0.0
        if VAR == "M":  # crête placée pour que le dôme coupe le globe à 0,352 vu de face
            hs = math.sqrt(R * R - 0.352**2)
            rentre = (INT[0][0] + rl) - (0.352 + rl * math.sqrt(max(0.0, 1 - (hs / H_LEVRE) ** 2)))
        axes_l[sg], arcs_l[sg] = axe_levre(sg, rl, 0.5 * rl, -1.07, 1.12, rentre)
        axes_p[sg], arcs_p[sg] = axe_levre(sg, 2 * rl + JEU + RP, rl + 0.5 * RP, -0.80, 0.84, rentre)
        info[f"levre_centre_{'g' if sg < 0 else 'd'}"] = round(float(np.abs(arcs_l[sg][:, 0]).max()), 4)
    poly = np.r_[arcs_l[1], arcs_l[-1][::-1]]
    rr, cc = draw.polygon(iv(poly[:, 1]), iu(poly[:, 0]), (NY, NX))
    h[rr, cc], col[rr, cc] = 0.012, C_GOUT  # gouttière : chair rouge très sombre, jamais de pierre
    h[sous] = 0
    z_levre = np.zeros((NY, NX))
    z_pied = np.zeros((NY, NX))  # empreinte complète de la lèvre balayée
    for sg in (-1, 1):
        p, rl = axes_l[sg], RL[sg]
        v_l = np.abs(arcs_l[sg][:, 1]).max()
        # tige du haut épaisse (elle monte vers les racines), tige du bas effilée (elle finit en veine)
        y = np.clip((np.abs(p[:, 1]) - 0.30) / 0.25, 0, 1)
        rad = rl * (1 + 0.6 * y * y * (3 - 2 * y))  # la lèvre s'épaissit vers les pointes, où les deux côtés se soudent
        haut = H_LEVRE * (1 - 0.1 * y)
        # la lèvre balayée s'arrête avant les pointes ; pointes et tiges sont reprises dans le champ de hauteur (§ 2), où
        # les deux côtés fusionnent en un seul cordon à léger sillon
        garde = np.abs(p[:, 1]) <= v_l - 0.08
        cordon(h, col, p[garde], rad[garde], haut[garde], np.outer(np.ones(garde.sum()), C_LEVRE))
        cordon(z_levre, np.zeros((NY, NX, 3)), p[garde], 0.7 * rad[garde], np.ones(garde.sum()), np.zeros((garde.sum(), 3)))
        cordon(z_pied, np.zeros((NY, NX, 3)), p[garde], rad[garde], np.ones(garde.sum()), np.zeros((garde.sum(), 3)))
        levres[sg] = {"p": p[garde], "rad": rad[garde], "haut": haut[garde], "t": np.zeros(garde.sum()), "v_l": v_l,
                      "p_tout": p, "rad_tout": rad, "haut_tout": haut}
    zl = ndi.binary_fill_holes(h > 0)  # empreinte de la lèvre et de la gouttière

    # ── 2. couronne (champ de hauteur) : fond du sillon, pli extérieur, cordons, anneaux des trous, palmures ──
    hc = np.zeros((NY, NX))
    cc_ = np.zeros((NY, NX, 3))
    poly = np.r_[arcs_p[1], arcs_p[-1][::-1]]
    rr, cc = draw.polygon(iv(poly[:, 1]), iu(poly[:, 0]), (NY, NX))
    hc[rr, cc], cc_[rr, cc] = 0.016, C_SILLON  # fond du sillon entre lèvre et pli
    g_ = (h > 0) & (h <= 0.0121)
    hc[g_], cc_[g_] = 0.012, C_GOUT  # fond de la gouttière, pointes comprises (la lèvre balayée s'arrête avant)
    z_pli = np.zeros((NY, NX))
    for sg in (-1, 1):
        p = axes_p[sg]
        v_p = np.abs(arcs_p[sg][:, 1]).max()
        f = np.clip((np.abs(p[:, 1]) - (v_p - 0.04)) / 0.16, 0, 1)  # le pli s'éteint contre la tige de la lèvre
        cordon(hc, cc_, p, RP * (1 - 0.6 * f), H_PLI * (1 - f) ** 0.8, np.outer(np.ones(len(p)), C_PLI))
        arc = np.abs(p[:, 1]) <= v_p
        cordon(z_pli, np.zeros((NY, NX, 3)), p[arc], 0.7 * RP * np.ones(arc.sum()), np.ones(arc.sum()), np.zeros((arc.sum(), 3)))
    # tiges : au-delà de chaque pointe, les deux côtés de la lèvre continuent en un seul cordon épais sur l'axe,
    # beige puis bordeaux, qui s'effile (en haut vers les racines, en bas vers les veines)
    for sg in (-1, 1):
        L = levres[sg]
        p, v_l = L["p_tout"], L["v_l"]
        for sens, v_fin, r_fin, beige in ((1, E("CHAIR_TIGE_HAUT", 0.92), 0.020, 0.30), (-1, -E("CHAIR_TIGE_BAS", 0.90), 0.012, 0.15)):
            garde = (sens * p[:, 1] >= v_l - 0.14) & (sens * p[:, 1] <= abs(v_fin))
            q, rad, haut = p[garde], L["rad_tout"][garde] * 1.06, L["haut_tout"][garde] * 1.03
            x = np.clip((np.abs(q[:, 1]) - v_l) / (abs(v_fin) - v_l), 0, 1)
            rad = r_fin + (rad - r_fin) * (1 - x) ** 1.2
            haut = haut * (1 - 0.5 * x) * np.sqrt(np.clip((1 - x) / 0.06, 0, 1) * 0.6 + 0.4)
            t = np.clip((np.abs(q[:, 1]) - v_l - 0.05) / beige, 0, 1)[:, None] ** 0.8
            cordon(hc, cc_, q, rad, haut, C_LEVRE * (1 - t) + C_BORD * t)
    hc[sous] = 0
    amande = ndi.binary_fill_holes((hc > 0) | zl)
    coeur_am = ndi.binary_fill_holes(hc > 0.02) & (np.abs(VV) < 0.75)  # amande sans les tiges
    d_am = ndi.distance_transform_edt(~coeur_am) * G  # distance au bord extérieur du cœur de l'amande (pli compris)
    d_zl = ndi.distance_transform_edt(~zl) * G  # distance au bord extérieur de la lèvre

    # trous relevés : les gros (Ø > 0,10) et une douzaine de moyens (0,03 à 0,10) ; ils peuvent percer le pli, pas la lèvre
    lab, n = ndi.label(~masque)
    trous = []
    for k in range(1, n + 1):
        ys, xs = np.nonzero(lab == k)
        if not 12 <= len(xs) <= 1500:
            continue
        cu, cv = loc(xs.mean(), ys.mean())
        diam = 2 * math.sqrt(len(xs) / math.pi) * s
        j, i = int(round(float(iv(cv)))), int(round(float(iu(cu))))
        if not (0 <= j < NY and 0 <= i < NX) or diam < 0.03 or abs(cv) > 1.15:
            continue
        if d_zl[j, i] < 0.4 * diam or d_am[j, i] > ETENDUE - 0.02:
            continue
        cov = np.cov(np.c_[xs * s, -ys * s].T)
        w, vec = np.linalg.eigh(cov)
        a_, b_ = 2 * math.sqrt(max(w[1], 1e-6)), 2 * math.sqrt(max(w[0], 1e-6))
        if abs(cv) > 0.55 and abs(cu) - a_ < 0.07:  # le trou ne coupe pas la tige redressée sur l'axe : il passe à côté
            cu = math.copysign(0.07 + a_, cu if cu else 1.0)
        trous.append({"c": [float(cu), float(cv)], "a": a_, "b": max(b_, 0.014), "ang": math.atan2(vec[1, 1], vec[0, 1]),
                      "diam": diam, "da": float(d_am[j, i]), "dans_pli": bool(amande[j, i])})
    gros = [t for t in trous if t["diam"] >= 0.10]
    moyens = sorted([t for t in trous if t["diam"] < 0.10], key=lambda t: t["da"])[: int(E("CHAIR_N_MOYENS", 12))]
    trous = gros + moyens
    info["trous"] = {"gros": len(gros), "moyens": len(moyens), "dans_le_pli": sum(t["dans_pli"] for t in trous)}

    def dans_trou(t, k=1.0):
        du, dv = UU - t["c"][0], VV - t["c"][1]
        ca, sa = math.cos(t["ang"]), math.sin(t["ang"])
        return ((du * ca + dv * sa) / (t["a"] * k)) ** 2 + ((-du * sa + dv * ca) / (t["b"] * k)) ** 2 < 1

    # cordons : du pli jusqu'à la limite de la couronne, là où le plan fait partir les veines, et vers chaque trou
    H_, W_ = masque.shape
    yy, xx = np.mgrid[0:H_, 0:W_]
    lu, lv = loc(xx, yy)
    da_img = ndi.map_coordinates(d_am, [iv(lv), iu(lu)], order=1, mode="nearest")
    dedans_img = ndi.map_coordinates(amande.astype(float), [iv(lv), iu(lu)], order=0, mode="constant") > 0.5
    hors_grille = (lu < U0 + 0.02) | (lu > U1 - 0.02) | (lv < V0 + 0.02) | (lv > V1 - 0.02)
    arrivees = []
    for a in rel["axes"]:
        p = np.array(a["pts"])
        p, _, _ = reech(p, [], 1.0)
        d = ndi.map_coordinates(da_img, [p[:, 1], p[:, 0]], order=1)
        ok = ~ndi.map_coordinates(hors_grille.astype(float), [p[:, 1], p[:, 0]], order=0).astype(bool)
        for k in range(len(p) - 1):
            if ok[k] and (d[k] - ETENDUE) * (d[k + 1] - ETENDUE) <= 0 and d[k] != d[k + 1]:
                u, v = loc(*p[k])
                if abs(u) < 0.09 and abs(v) > 0.6:  # couloir des tiges de la lèvre
                    continue
                arrivees.append({"px": p[k].tolist(), "larg": float(np.clip(a["larg_px"][1] * s, 0.03, 0.06)), "trou": False})
    fus = []
    for a in arrivees:  # arrivées voisines (moins de 0,05) fondues en une
        if all(math.hypot(a["px"][0] - b["px"][0], a["px"][1] - b["px"][1]) * s > 0.05 for b in fus):
            fus.append(a)
    arrivees = fus + [{"px": list(map(float, img(*t["c"]))), "larg": 0.05, "trou": True} for t in trous if not t["dans_pli"]]
    edt = ndi.distance_transform_edt(masque)
    cout = np.where(masque, 1.0 / (edt + 0.7), 25.0)  # chemin par le cœur des cordons de l'image
    cout[dedans_img] = 1e4
    mcp = graph.MCP_Geometric(cout)
    mcp.find_costs(np.argwhere((da_img < 0.012) & ~dedans_img).tolist())
    cordons = []
    for a in arrivees:
        x, y = (int(round(c)) for c in a["px"])
        tr = np.array(mcp.traceback((y, x)))[:, ::-1].astype(float)  # (x, y), du bord vers l'arrivée
        if len(tr) < 8:
            continue
        p = np.c_[loc(tr[:, 0], tr[:, 1])][::3]
        if len(p) < 5:
            continue
        # spline lissée : le tracé garde la direction relevée, pas les coudes du squelette
        (tck, _) = interpolate.splprep([p[:, 0], p[:, 1]], s=len(p) * E("CHAIR_LISSAGE", 0.028) ** 2, k=3)
        q = np.array(interpolate.splev(np.linspace(0, 1, 80), tck)).T
        # départ enfoncé dans le pli ; bout effilé prolongé de 0,06 (vers la veine) ou arrêté dans l'anneau du trou
        gn = q[0] / (np.linalg.norm(q[0]) + 1e-9)
        t_fin = q[-1] - q[-4]
        t_fin /= np.linalg.norm(t_fin) + 1e-9
        q = np.r_[[q[0] - gn * RP * 1.2], q] if a["trou"] else np.r_[[q[0] - gn * RP * 1.2], q, [q[-1] + t_fin * 0.03, q[-1] + t_fin * 0.06]]
        q, _, t = reech(q, [], 0.004)
        q = ndi.gaussian_filter1d(q, 3, axis=0, mode="nearest")
        L = t[-1]
        r_fin = a["larg"] / 2
        if a["trou"]:  # cordon de liaison : épaisseur constante jusqu'à l'anneau
            x = np.clip(t / L, 0, 1) * 0.5
            rad, haut = 0.034 - 0.006 * x, H_CORDON * (1 - 0.3 * x)
        else:
            x = np.clip(t / (L - 0.06), 0, 1)
            rad = r_fin + (0.042 - r_fin) * (1 - x) ** 0.9
            haut = 1.2 * r_fin + (H_CORDON - 1.2 * r_fin) * (1 - x) ** 1.1
            bout = np.clip((t - (L - 0.06)) / 0.06, 0, 1)
            rad, haut = rad * (1 - bout) + 0.008 * bout, haut * (1 - bout) ** 1.2 + 0.004 * bout
        cordons.append({"pts": q, "rad": rad, "haut": haut, "x": x, "larg_fin": a["larg"], "trou": a["trou"]})
    info["cordons"] = {"vers_veines": sum(not c["trou"] for c in cordons), "vers_trous": sum(c["trou"] for c in cordons)}
    for c in cordons:
        # beige rosé au départ (sur 0,08), rose rouge, puis bordeaux vers la veine
        lg = np.r_[0, np.cumsum(np.hypot(*np.diff(c["pts"], axis=0).T))]
        tb = np.clip(lg / 0.035, 0, 1)[:, None]
        t = (c["x"] ** 0.8)[:, None]
        coul = (C_LEVRE * 0.85 * (1 - tb) + C_BASE * tb) * (1 - t) + C_BORD * t
        cordon(hc, cc_, c["pts"], c["rad"], c["haut"], coul, PROFIL_C)
    # bord épais et arrondi autour de chaque trou gardé (anneau de cordon)
    for t in trous:
        rr_ = float(np.clip(0.25 * math.sqrt(t["a"] * t["b"]) + 0.018, 0.024, 0.036))
        a = np.linspace(0, 2 * math.pi, 72)
        ca, sa = math.cos(t["ang"]), math.sin(t["ang"])
        ex, ey = (t["a"] + rr_ * 0.75) * np.cos(a), (t["b"] + rr_ * 0.75) * np.sin(a)
        p = np.c_[t["c"][0] + ex * ca - ey * sa, t["c"][1] + ex * sa + ey * ca]
        x = float(np.clip(t["da"] / ETENDUE, 0, 1)) ** 0.8
        cordon(hc, cc_, p, np.full(72, rr_), np.full(72, 1.0 * rr_), np.outer(np.ones(72), C_BASE * (1 - x) + C_BORD * x), PROFIL_C)

    # ── 3. collier percé : la chair de l'image autour de l'amande (lissée, petits trous refermés), moins les trous gardés ;
    # relief tiré de la distance au bord : bord arrondi épais autour de chaque trou, creux tendu au milieu des plages ──
    chair_img = ndi.map_coordinates(masque.astype(float), list(img(UU, VV))[::-1], order=1, mode="constant")
    chair_img = ndi.gaussian_filter(chair_img, 0.010 / G) > 0.45  # les trous de moins de ~0,03 se ferment
    web = chair_img & (d_am <= W_EXT + 0.05) & ~zl & ~sous
    for t in trous:
        web &= ~dans_trou(t, 1.0)
    web = ndi.binary_opening(web, structure=np.hypot(*np.mgrid[-2:3, -2:3]) <= 2.2)
    lab_w, _ = ndi.label(web | amande)
    web &= lab_w == lab_w[int(round(float(iv(0.0)))), int(round(float(iu(0.45))))]
    e = ndi.distance_transform_edt(web | amande) * G
    x = np.clip(e / R_BORD, 0, 1)
    creux = np.clip((e - 1.2 * R_BORD) / (1.5 * R_BORD), 0, 1)
    h_web = H_WEB * np.sqrt(1 - (1 - x) ** 2) * (1 - SAG * creux * creux * (3 - 2 * creux))
    h_web *= np.clip((W_EXT + 0.05 - d_am) / 0.10, 0, 1) ** 0.7  # le collier se fond dans les cordons au-delà
    h_web[~web] = 0
    tw = np.clip(d_am / W_EXT, 0, 1)[..., None] ** 0.8
    tb = np.clip(d_am / 0.07, 0, 1)[..., None]
    c_web = (C_PLI * (1 - tb) + C_BASE * 0.92 * tb) * (1 - tw) + C_BORD * tw
    zc = h_web > hc
    hc = np.where(zc, h_web, hc)
    cc_ = np.where(zc[..., None], c_web, cc_)

    # ── 4. palmures : nappe tendue entre cordons voisins, creusée au milieu (concave), là où l'image a de la chair ──
    n_ = int(round(R_PALMURE / G))
    disque = np.hypot(*np.mgrid[-n_ : n_ + 1, -n_ : n_ + 1]) <= n_
    pose = hc > 0.012
    ferme = ndi.grey_closing(np.where(zl, H_LEVRE * 0.5, hc), footprint=disque)
    d_c = ndi.distance_transform_edt(~pose) * G  # distance au cordon le plus proche
    nappe = ferme * (F_PALMURE + (1 - F_PALMURE) * np.exp(-d_c / E("CHAIR_CONGE", 0.012)))
    nappe[~chair_img | (d_am > ETENDUE + 0.01) | zl | sous] = 0
    hc = np.maximum(hc, nappe)
    hc = ndi.gaussian_filter(hc, E("CHAIR_FLOU", 0.9))  # congé des soudures
    hc[(hc < 0.004) | sous] = 0
    for t in trous:
        hc[dans_trou(t, 0.92)] = 0
    lab_c, _ = ndi.label((hc > 0) | zl)  # miettes détachées de l'amande retirées
    hc[(lab_c != lab_c[int(round(float(iv(0.0)))), int(round(float(iu(0.45))))])] = 0
    # couleur des nappes : celle du cordon le plus proche, un peu assombrie ; puis fondu doux
    sans = (hc > 0) & (cc_.sum(-1) == 0)
    _, ind = ndi.distance_transform_edt(cc_.sum(-1) == 0, return_indices=True)
    cc_[sans] = cc_[ind[0][sans], ind[1][sans]] * 0.85
    for k in range(3):
        cc_[..., k] = ndi.gaussian_filter(cc_[..., k] * (hc > 0), 1.2) / np.maximum(ndi.gaussian_filter((hc > 0).astype(float), 1.2), 1e-6)

    # zones de mesure des couleurs : 1 gouttière, 2 lèvre, 3 pli, 4 cordons (base)
    zones = np.zeros((NY, NX), np.int8)
    zones[zl & (h > 0) & (h <= 0.0121) & ~sous] = 1
    zones[(z_levre > 0)] = 2
    zones[(z_pli > 0) & (hc > 0.02) & ~zl] = 3
    zones[(hc > 0.03) & (d_am > 0.03) & (d_am < 0.22) & ~zl] = 4

    z = hc > h
    h_tout = np.where(z, hc, h)
    col_tout = np.where(z[..., None], cc_, col)
    return h_tout, col_tout, info, trous, cordons, z_pied > 0, levres, hc, cc_, zones


# Cette méthode permet de mailler la lèvre par balayage : le long de chaque gros cordon (gauche, droit), une section
# fond de gouttière → dôme de la lèvre → pied enfoui sous le fond du sillon ; topologie régulière, crête continue.
# Elle s'arrête avant les pointes, où le cordon du champ de hauteur prend le relais (les deux côtés y fusionnent).
def balayer(levres):
    verts, faces, cols = [], [], []
    for sg in (-1, 1):
        L = levres[sg]
        p = L["p"]
        tg = np.gradient(p, axis=0)
        courb = np.abs(np.gradient(np.unwrap(np.arctan2(tg[:, 1], tg[:, 0]))))
        poids = np.cumsum(1 + 125 * ndi.gaussian_filter1d(courb, 6))  # sections plus serrées aux pointes
        ks = np.unique(np.searchsorted(poids, np.linspace(poids[0], poids[-1], N_BALAYAGE)).clip(0, len(p) - 1))
        base = len(verts)
        nsec = 0
        lg = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
        for k in ks:
            c, rl, H, t = p[k], L["rad"][k], L["haut"][k], L["t"][k]
            # aux deux bouts, la lèvre s'enfonce dans le cordon des pointes (champ de hauteur) : pas de bout ouvert visible
            f = float(np.clip(min(lg[k] - lg[ks[0]], lg[ks[-1]] - lg[k]) / 0.04, 0, 1))
            f = 0.6 + 0.4 * f * f * (3 - 2 * f)
            rl, H = rl * (0.5 + 0.5 * f), H * f
            tk = tg[k] / (np.linalg.norm(tg[k]) + 1e-12)
            n = sg * np.array([tk[1], -tk[0]])
            cl = C_LEVRE * (1 - t) + C_BORD * t
            int_base = c - n * rl
            sec = [(int_base - n * 0.004, 0.004, C_GOUT), (int_base, 0.012, C_GOUT)]  # le fond est dans le champ de hauteur
            for a in (150, 120, 90, 60, 30):  # dôme de la lèvre
                ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
                sec.append((c + n * rl * ca, max(0.012, H * sa ** (2 * PROFIL)), cl * (0.82 + 0.18 * sa)))
            sec.append((c + n * rl, 0.006, cl * 0.8 + C_SILLON * 0.2))
            sec.append((c + n * (rl + 0.006), -0.004, C_SILLON))
            out = []
            for q, hh, cc in sec:
                x = max(sg * q[0], 0.0) * sg  # rien ne traverse l'axe : les deux moitiés s'y rejoignent
                out.append(((x, q[1], hh), cc))
            for v_, c_ in out:
                verts.append(v_)
                cols.append(c_)
            nsec = len(out)
        for a in range(len(ks) - 1):
            for j in range(nsec - 1):
                q = [base + a * nsec + j, base + a * nsec + j + 1, base + (a + 1) * nsec + j + 1, base + (a + 1) * nsec + j]
                if sg < 0:
                    q = q[::-1]
                faces += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    return np.array(verts), np.array(faces), np.clip(np.array(cols), 0, 1)


# Cette méthode permet de mailler le champ de hauteur (deux triangles par case, jupe enfoncée dans la pierre au bord).
def mailler(h, col):
    dom = h > 0.004
    large = ndi.binary_dilation(dom, structure=np.ones((3, 3)))
    hh = np.where(dom, h, -0.006)
    idx = -np.ones(h.shape, int)
    idx[large] = np.arange(large.sum())
    verts = np.c_[UU[large], VV[large], hh[large]]
    _, ind = ndi.distance_transform_edt(~dom, return_indices=True)
    cols = col[ind[0][large], ind[1][large]]
    q = large[:-1, :-1] & large[1:, :-1] & large[:-1, 1:] & large[1:, 1:] & (dom[:-1, :-1] | dom[1:, :-1] | dom[:-1, 1:] | dom[1:, 1:])
    a, b, c, d = idx[:-1, :-1][q], idx[:-1, 1:][q], idx[1:, 1:][q], idx[1:, :-1][q]
    faces = np.r_[np.c_[a, b, c], np.c_[a, c, d]]
    return verts, faces, cols


# Cette méthode permet de rendre un aperçu ombré du relief (lumière en haut à gauche) à côté de l'image, au même cadrage.
def apercu(h, col):
    gy, gx = np.gradient(h, G)
    n = np.dstack([-gx, -gy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    lum = np.array([-0.55, 0.55, 0.62])
    lum /= np.linalg.norm(lum)
    omb = np.clip(n @ lum, 0, 1)
    spec = np.clip(n @ (lum + [0, 0, 1]) / np.linalg.norm(lum + [0, 0, 1]), 0, 1) ** 60
    im = col * (0.25 + 1.1 * omb[..., None]) + 0.5 * spec[..., None]
    im[h <= 0.004] = (0.22, 0.20, 0.20)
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
    h, col, info, trous, cordons, pied, levres, hc, cc_, zones = construire()
    # couronne : champ de hauteur, sans l'empreinte de la lèvre (balayée à part), sauf un liseré glissé sous son pied
    # (sauf aux pointes, où le cordon du champ de hauteur recouvre le bout de la lèvre balayée)
    coeur = ndi.binary_erosion(pied, iterations=2) & (np.abs(VV) < min(L["v_l"] for L in levres.values()) - 0.15)
    np.save(DOS / "zones.npy", zones)
    verts, faces, cols = mailler(np.where(coeur, 0, hc), cc_)
    vl, fl, cl = balayer(levres)
    np.savez_compressed(DOS / "bourrelet_dense.npz", verts=verts.astype(np.float32), faces=faces.astype(np.int32), cols=cols.astype(np.float32),
                        verts_l=vl.astype(np.float32), faces_l=fl.astype(np.int32), cols_l=cl.astype(np.float32))
    info["triangles_levre"] = int(len(fl))
    np.save(DOS / "hauteur.npy", h.astype(np.float32))
    jc, ic = int(round(float(iv(0)))), int(round(float(iu(0))))
    info.update({"triangles_dense": int(len(faces)), "h_max": round(float(h.max()), 4),
                 "grille": {"u0": U0, "v0": V0, "pas": G, "nx": NX, "ny": NY},
                 "coupe_u": {"u": us.round(4).tolist(), "h": h[jc].round(4).tolist()},
                 "coupe_v": {"v": vs.round(4).tolist(), "h": h[:, ic].round(4).tolist()},
                 "trous_liste": [{k: (round(v, 4) if isinstance(v, float) else (v if isinstance(v, bool) else [round(x, 4) for x in v])) for k, v in t.items()} for t in trous],
                 "bouts": [[round(float(c["pts"][-1][0]), 4), round(float(c["pts"][-1][1]), 4), round(c["larg_fin"], 4)] for c in cordons if not c["trou"]]})
    (DOS / "bourrelet.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")
    apercu(h, col)
    print("BOURRELET", NOM, {k: info[k] for k in ("variante", "h_levre", "trous", "cordons", "triangles_dense", "h_max")})


if __name__ == "__main__":
    main()
