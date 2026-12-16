# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 4 (#694) : chairs affinées, tendues, fibreuses ; bras effilés jusqu'aux micro-veines.
# - Les bras sont refaits comme des cordons le long des axes du dessin 3A (lissés, transposés), rayon = celui de l'image,
#   rendu monotone depuis la paupière (aucune remontée le long d'un bras), effilé sur la fin de chaque branche (largeur et
#   hauteur → 0) et prolongé d'une dernière ramification fine. Hauteur ≤ K_HW × largeur.
# - La masse de 3B reprise 1 (dessin plein, vrais trous seuls) reste une seule pièce : entre les cordons de la
#   collerette et dans les fentes fermées, une palmure basse (K_WEB × la hauteur des cordons voisins).
# - Fibres : une texture de relief dans le plan de la face (pas 0,002), sillons longitudinaux suivant chaque cordon
#   (3 à 6 en travers d'un bras à sa base, qui se resserrent et fusionnent quand il s'amincit) et concentriques sur la
#   paupière ; grain fin plus serré. La géométrie garde le volume, la texture porte les sillons.
# - Bouts : position et direction de la fin de chaque bras (bouts.json), prolongés par chair4_microveines.py.
# Utilisé par chair_paupiere.py (CHAIR_4=1) ; variante par CHAIR4_VAR (A, ou B : bras 25 % plus larges sur 0,5).
import json
import os
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, dijkstra
from skimage import morphology

import chair3b

ICI = Path(__file__).parent
OUT = ICI / "controle"
E = lambda k, d: float(os.environ.get(k, d))
lisse = chair3b.lisse

VAR = os.environ.get("CHAIR4_VAR", "A")
K_BASE = E("CHAIR4_K_BASE", 1.25 if VAR == "B" else 1.0)  # B : bras plus larges sur le premier D_BASE
D_BASE = E("CHAIR4_D_BASE", 0.5)
K_HW = E("CHAIR4_K_HW", 0.6)  # hauteur ≤ K_HW × largeur locale
H_CAP = E("CHAIR4_H_CAP", 0.034)  # hauteur maximale d'un cordon (lobes larges de la collerette)
SECTION = E("CHAIR4_SECTION", 0.6)  # section h = H (1 − s²)^SECTION : dessus tendu, flancs nets
L_TAPER = E("CHAIR4_L_TAPER", 0.13)  # effilement sur la fin de chaque branche (longueur restante jusqu'au bout)
P_TAPER = E("CHAIR4_P_TAPER", 0.75)
L_EXT = E("CHAIR4_L_EXT", 0.05)  # dernière ramification ajoutée au bout de chaque bras
D_EXT = E("CHAIR4_D_EXT", 0.25)  # seulement au-delà de cette distance à la paupière
D_WEB, K_WEB = E("CHAIR4_D_WEB", 0.30), E("CHAIR4_K_WEB", 0.6)  # palmure de la collerette
N_LISSE_R = int(E("CHAIR4_LISSE_R", 6))  # passes de lissage du rayon le long des axes
FIB_PAS = E("CHAIR4_FIB_PAS", 0.010)  # largeur d'une fibre (studs)
FIB_MAX = E("CHAIR4_FIB_MAX", 6.5)
G_T = 0.002  # pas de la texture de fibres et de micro-veines
FONTE = E("CHAIR4_FONTE", 0.025)  # fondu rose → rouge depuis le bord de la paupière
RUG_COLL, RUG_BRAS = E("CHAIR4_RUG_COLL", 0.48), E("CHAIR4_RUG_BRAS", 0.52)
CIBLE = [0.048, 0.051, 0.043, 0.045, 0.032, 0.024]  # largeur de la référence transposée (3A) à 0 / 0,2 / 0,5 / 1 / 1,5 / 2

# étape 5 (CHAIR_5=1) : section en toit (crête au milieu), faisceau vertical, radicelles, bras plus clairs et plus violets
C5 = os.environ.get("CHAIR_5", "0") == "1"
TOIT = E("CHAIR5_TOIT", 1.0 if C5 else 0.0)  # 1 : h = H (1 − s)^P_TOIT, crête nette au milieu, flancs vers la pierre
P_TOIT = E("CHAIR5_P_TOIT", 1.1)
FAISC_BAS_U, FAISC_BAS_L = (-0.06, -0.02, 0.02, 0.06), (0.7, 1.15, 0.85, 0.65)
FAISC_HAUT_U, FAISC_HAUT_L = (-0.035, 0.0, 0.035), (0.6, 0.6, 0.6)
FAISC_R = E("CHAIR5_FAISC_R", 0.012)
RADIC_PAR_Q = int(E("CHAIR5_RADIC_PAR_Q", 4))  # radicelles par quadrant
RADIC_W0, RADIC_W1 = E("CHAIR5_RADIC_W0", 0.013), E("CHAIR5_RADIC_W1", 0.007)  # largeur aux attaches, au milieu
# jonction (#694, étape 2 reprise 3) : CHAIR_JONCTION = chemin de jonction/J3/axes.json. Dans le couloir entre l'œil et
# le manche, les bras du dessin et le faisceau du haut sont remplacés par l'élément continu (tige, bords de F1, arcades,
# côtes, branches) ; les bras qui sortent du couloir sont rattachés à l'arcade la plus proche.
JONC = os.environ.get("CHAIR_JONCTION", "")
if JONC:
    FAISC_HAUT_U, FAISC_HAUT_L = (), ()
K_COLL, K_BRAS = E("CHAIR4_K_COLL", 0.78), E("CHAIR4_K_BRAS", 0.62 if C5 else 0.48)  # les couleurs passent par le gain de la pose (× 2,4) : palette assombrie
C_ROSE = np.array([104, 48, 46]) / 255  # pied de la paupière : rose rouge, sans halo clair
C_COLL = K_COLL * np.array([84, 36, 36]) / 255
C_WEB = K_COLL * np.array([70, 30, 32]) / 255  # palmure un peu plus sombre que les cordons
C_BORD = K_BRAS * (np.array([60, 26, 44]) if C5 else np.array([62, 20, 40])) / 255  # bordeaux (5 : vers le violet de l'image)
C_VIOL = K_BRAS * (np.array([52, 30, 56]) if C5 else np.array([52, 22, 50])) / 255  # bordeaux-violet
C_BOUT = K_BRAS * np.array([34, 22, 32]) / 255


# Cette méthode permet de lire le squelette du dessin 3A (grille doublée) comme un graphe : points lissés (px image),
# rayon inscrit (px image) et arêtes entre pixels voisins.
def graphe():
    m = np.load(OUT / "chair3a_dessin.npy")
    ys, xs = np.nonzero(m)
    y0, x0 = ys.min() - 3, xs.min() - 3
    sub = m[y0 : ys.max() + 4, x0 : xs.max() + 4]
    m2 = ndi.zoom(ndi.gaussian_filter(sub.astype(float), 0.6), 2, order=1) > 0.5
    dt = ndi.distance_transform_edt(m2) / 2
    sk = morphology.skeletonize(m2)
    yy, xx = np.nonzero(sk)
    idx = -np.ones(sk.shape, int)
    idx[yy, xx] = np.arange(len(yy))
    vois = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dy or dx:
                q = np.full(len(yy), -1)
                ok = (yy + dy >= 0) & (yy + dy < sk.shape[0]) & (xx + dx >= 0) & (xx + dx < sk.shape[1])
                q[ok] = idx[yy[ok] + dy, xx[ok] + dx]
                vois.append(q)
    vois = np.array(vois)
    deg = (vois >= 0).sum(0)
    P = np.c_[xx, yy].astype(float)
    libre = deg == 2
    for _ in range(chair3b.N_LISSE_AXE):  # mêmes axes lissés que 3B reprise 1
        somme = np.zeros_like(P)
        for q in vois:
            somme += np.where((q >= 0)[:, None], P[np.maximum(q, 0)], 0)
        P[libre] = 0.5 * P[libre] + 0.5 * (somme / np.maximum(deg, 1)[:, None])[libre]
    i, k = np.nonzero(vois.T >= 0)
    j = vois.T[i, k]
    ar = np.unique(np.sort(np.c_[i, j], axis=1), axis=0)
    return np.c_[x0 + (P[:, 0] + 0.5) / 2, y0 + (P[:, 1] + 0.5) / 2], dt[yy, xx], ar


# Cette méthode permet d'échantillonner un champ de la grille (u, v) aux points uv (interpolation bilinéaire).
def echant(f, uv, U0, V0, G):
    return ndi.map_coordinates(f, [(uv[:, 1] - V0) / G, (uv[:, 0] - U0) / G], order=1, mode="nearest")


# Cette méthode permet de construire les listes de voisins d'un graphe à partir de ses arêtes.
def voisins(n, ar):
    v = [[] for _ in range(n)]
    for a, b in ar:
        v[a].append(b)
        v[b].append(a)
    return v


# Cette méthode permet d'ajouter au graphe le faisceau vertical (étape 5) : sous la pointe basse de la paupière, des
# cordons serrés presque parallèles qui convergent puis s'écartent doucement ; au-dessus, quelques-uns jusqu'à la garde.
def faisceau(uv, r_s, ar, dp, faisc, UU, VV, G, d_pau, ok_lame):
    U0, V0 = UU[0, 0], VV[0, 0]
    pau = (d_pau <= 0) & (np.abs(UU) < 0.1)
    v_b, v_h = VV[pau].min(), VV[pau].max()
    rng = np.random.default_rng(6945)
    nu, nr, na = [], [], []
    n0 = len(uv)
    specs = [(-1, u0, L) for u0, L in zip(FAISC_BAS_U, FAISC_BAS_L)] + [(1, u0, L) for u0, L in zip(FAISC_HAUT_U, FAISC_HAUT_L)]
    for sg, u0, L in specs:
        ph = rng.uniform(0, 6.3)
        prev = None
        for t in np.arange(0, L, 0.003):
            conv = 0.7 + 0.3 * abs(1 - min(t / 0.45, 2.0))  # se resserre vers 0,45 puis s'écarte
            u = u0 * conv + 0.008 * np.sin(t * 7 + ph)
            v = (v_b - t + 0.02) if sg < 0 else (v_h + t - 0.02)
            p = np.array([u, v])
            if echant(ok_lame, p[None], U0, V0, G)[0] < 0.5 and t > 0.05:
                break
            nu.append(p)
            nr.append(FAISC_R * (1 - 0.25 * min(t / L, 1)))
            k = n0 + len(nu) - 1
            if prev is not None:
                na.append((prev, k))
            prev = k
    nu = np.array(nu)
    return (np.r_[uv, nu], np.r_[r_s, nr], np.r_[ar, np.array(na)], np.r_[dp, echant(d_pau, nu, U0, V0, G)],
            np.r_[faisc, np.ones(len(nu), bool)])


# Cette méthode permet de lire le couloir de la jonction (polygone u, v entre les deux arcades, du bas des épaules au-
# dessus du manche) et les éléments de jonction/J3/axes.json.
def jonction_lire():
    J = json.loads(Path(JONC).read_text(encoding="utf-8"))
    if "couloir" in J:  # reprise 8 : couloir donné tel quel (polygone u, v), pas d'arcades
        return J, np.array(J["couloir"], float)
    ag = [p[:2] for p in J["elements"]["arcade gauche"]]
    ad = [p[:2] for p in J["elements"]["arcade droite"]]
    haut = max(p[1] for p in ag + ad) + 0.25
    poly = np.array(ag + [[ag[-1][0], haut], [ad[-1][0], haut]] + ad[::-1])
    return J, poly


# Cette méthode permet de tester si des points (u, v) sont dans un polygone (règle pair-impair).
def dans_poly(p, poly):
    x, y = p[:, 0], p[:, 1]
    ins = np.zeros(len(p), bool)
    for (x0, y0), (x1, y1) in zip(poly, np.roll(poly, -1, axis=0)):
        c = ((y0 > y) != (y1 > y)) & (x < (x1 - x0) * (y - y0) / (y1 - y0 + 1e-12) + x0)
        ins ^= c
    return ins


# Cette méthode permet de donner, pour chaque u du plan de la chair, le v du haut de la lame sous le manche (ligne
# relevée de jonction/J3/manche.json, prolongée en ligne droite) lorsque la jonction le demande (« haut_lame »), sinon None.
def haut_lame_v(UU):
    if not JONC:
        return None
    J = json.loads(Path(JONC).read_text(encoding="utf-8"))
    if "haut_lame" not in J:
        return None
    hl = json.loads(Path(J["haut_lame"]).read_text(encoding="utf-8"))["haut_lame"]
    X, Z = np.array(hl["X"]), np.array(hl["Z"])
    oc = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
    x = UU + oc[0]
    pg, pd = np.polyfit(X[:4], Z[:4], 1), np.polyfit(X[-4:], Z[-4:], 1)
    z = np.where(x < X[0], np.polyval(pg, x), np.where(x > X[-1], np.polyval(pd, x), np.interp(x, X, Z)))
    return z - oc[2]


# Cette méthode permet de donner la zone du plan au-dessus du haut de la lame près du manche (|X| < 0,35), où la chair
# ne doit rien poser lorsque la jonction le demande, sinon None.
def coupe_haut_lame(UU, VV):
    vt = haut_lame_v(UU)
    if vt is None:
        return None
    oc = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))["globe"]["centre"]
    return (VV > vt) & (np.abs(UU + oc[0]) < 0.35)


# Cette méthode permet de remplacer, dans le couloir œil → manche, les bras du dessin par l'élément continu : retire les
# points du couloir, ajoute tige, bords de F1, arcades, côtes et branches (rééchantillonnés tous les 0,004, rayon et
# relief visés), soude les extrémités communes, rattache à l'arcade la plus proche les bras coupés par le couloir.
def jonction(uv, r_s, ar, dp, faisc, UU, VV, G, d_pau):
    U0, V0 = UU[0, 0], VV[0, 0]
    J, poly = jonction_lire()
    dedans = dans_poly(uv, poly) & (uv[:, 1] > J.get("couloir_v_min", 0.30))
    garde = ~dedans
    if J.get("moignon_max"):  # reprise 8 : un bras coupé par le couloir dont il ne reste qu'un moignon est retiré
        vk = [[] for _ in range(len(uv))]
        for a, b in ar:
            if garde[a] and garde[b]:
                vk[a].append(b)
                vk[b].append(a)
        for a, b in ar:
            if garde[a] == garde[b]:
                continue
            c = a if garde[a] else b
            chemin, prec, cur, long_ = [c], -1, c, 0.0
            while len(vk[cur]) == 1 or (len(vk[cur]) == 2 and prec >= 0):
                suiv = [q for q in vk[cur] if q != prec]
                if not suiv:
                    break
                prec, cur = cur, suiv[0]
                long_ += float(np.hypot(*(uv[cur] - uv[prec])))
                if len(vk[cur]) != 2:
                    break
                chemin.append(cur)
            if long_ < J["moignon_max"]:
                garde[chemin] = False
    nouv = -np.ones(len(uv), int)
    nouv[garde] = np.arange(garde.sum())
    coupes = [int(nouv[a] if garde[a] else nouv[b]) for a, b in ar if garde[a] != garde[b]]
    ar = np.array([[nouv[a], nouv[b]] for a, b in ar if garde[a] and garde[b]])
    uv, r_s, dp, faisc = uv[garde], r_s[garde], dp[garde], faisc[garde]
    n0 = len(uv)
    P, R, Hj, A = [], [], [], []
    cle = {}

    # Cette méthode permet d'ajouter un point (ou de retrouver un point soudé au même endroit).
    def point(u, v, r, h):
        k = (round(u, 4), round(v, 4))
        if k in cle:
            return cle[k]
        P.append((u, v))
        R.append(r)
        Hj.append(h)
        cle[k] = n0 + len(P) - 1
        return cle[k]

    # Cette méthode permet d'ajouter une polyligne (u, v, largeur, relief) rééchantillonnée et chaînée.
    def chaine(pts):
        pts = np.array(pts, float)
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(pts[:, :2], axis=0).T))]
        n = max(2, int(np.ceil(s[-1] / 0.004)) + 1)
        t = np.linspace(0, s[-1], n)
        q = np.c_[[np.interp(t, s, pts[:, j]) for j in range(4)]].T
        q[0], q[-1] = pts[0], pts[-1]
        idx = [point(a, b, w / 2, h) for a, b, w, h in q]
        A.extend(zip(idx[:-1], idx[1:]))
        return idx

    par_nom = {}
    for nom, pts in J["elements"].items():
        par_nom[nom] = chaine(pts)
    nouveaux_bouts = []
    for nom, b in J["branches"].items():
        nd = J["noeuds"][b["depuis"]]
        pts = [[nd[0], nd[1], nd[2], b["pts"][0][3]]] + b["pts"]
        idx_b = chaine(pts)
        if b.get("bout"):  # reprise 8 : pointe d'une branche (prolongée par les micro-veines comme les autres bouts)
            d_ = np.array(pts[-1][:2]) - np.array(pts[-2][:2])
            nouveaux_bouts.append((idx_b[-1], (d_ / max(np.linalg.norm(d_), 1e-9)).tolist()))
    P, R, Hj = np.array(P), np.array(R), np.array(Hj)
    # côtes : leur bout rejoint le point de tige / bord de F1 le plus proche
    toutes = np.r_[uv, P]
    for nom in [k for k in J["elements"] if k.startswith("cote")]:
        bout = par_nom[nom][-1]
        cand = [cle[k] for k in cle if cle[k] != bout]
        d = np.hypot(*(toutes[cand] - toutes[bout]).T)
        A.append((bout, cand[int(np.argmin(d))]))
    # bras coupés : rattachés au point d'arcade le plus proche (≤ 0,08) ; reprise 8 : aux éléments nommés dans
    # « rattache », les plus proches d'abord, au plus « rattache_max » (les autres finissent effilés au bord du couloir)
    noms_r = J.get("rattache", ["arcade gauche", "arcade droite"])
    arc = sorted(set().union(*[set(par_nom[n_]) for n_ in noms_r])) if noms_r else []
    attaches = 0
    cands = []
    for c in set(coupes):
        if arc:
            d = np.hypot(*(toutes[arc] - uv[c]).T)
            if d.min() < 0.08:
                cands.append((float(d.min()), c, arc[int(np.argmin(d))]))
    for _, c, a_ in sorted(cands)[: int(J.get("rattache_max", 10 ** 6))]:
        A.append((c, a_))
        attaches += 1
    uv = np.r_[uv, P]
    r_s = np.r_[r_s, R]
    ar = np.r_[ar.reshape(-1, 2), np.array(A)]
    dp_n = echant(d_pau, P, U0, V0, G)
    if J.get("h_veine"):  # reprise 8 : un élément qui naît dans la paupière n'a qu'une racine, son premier point
        dp_n = np.maximum(dp_n, 0.031)
    for nom, idx in par_nom.items():  # le départ de chaque élément (sur la paupière) est une racine : pas un bout effilé
        dp_n[idx[0] - n0] = 0.0
    dp = np.r_[dp, dp_n]
    faisc = np.r_[faisc, np.ones(len(P), bool)]
    h_j = np.r_[np.full(n0, np.inf), Hj]
    neuf = np.r_[np.zeros(n0, bool), np.ones(len(P), bool)]
    # reprise 4 : drapeaux par élément (« dome » : section bombée pleine ; « param » : couleur réglée par la position le
    # long de l'élément, rouge-brun du liseré → bordeaux, au lieu de la distance à la paupière)
    global DOME, LPARAM
    DOME, LPARAM = np.zeros(len(uv), bool), np.full(len(uv), -1.0)
    for nom, dr in J.get("drapeaux", {}).items():
        idx = par_nom[nom]
        for k_, i in enumerate(idx):
            DOME[i] = bool(dr.get("dome"))
            if dr.get("param"):
                LPARAM[i] = k_ / max(len(idx) - 1, 1)
    print("JONCTION retires", int(dedans.sum()), "ajoutes", len(P), "bras rattaches", attaches, "/", len(set(coupes)))
    global JONC_NOUV, JONC_BOUTS
    JONC_NOUV, JONC_BOUTS = nouv, nouveaux_bouts  # renumérotation des points gardés, pointes des nouvelles branches
    return uv, r_s, ar, dp, faisc, h_j, neuf


# Cette méthode permet de poser des radicelles (étape 5) : ponts très fins entre deux bras voisins séparés par de la
# pierre (la ligne droite qui les joint ne touche aucune chair), légèrement courbes, plus fins au milieu ; ils ferment
# des mailles. Renvoie hauteur et largeur sur la grille fine, et la liste des ponts.
def radicelles(prep, Hf, UF, VF, G_):
    uv, r, dp = prep["uv"], prep["r"], prep["dp"]
    U0, V0 = UF[0, 0], VF[0, 0]
    ok = (2 * r > 0.012) & (2 * r < 0.05) & (dp > 0.25) & (dp < 2.3) & ~prep["faisc"]
    idx = np.nonzero(ok)[0]
    rng = np.random.default_rng(6946)
    rng.shuffle(idx)
    occ = lambda q: ndi.map_coordinates((Hf > 0).astype(float), [[(q[1] - V0) / G_], [(q[0] - U0) / G_]], order=0)[0] > 0.5
    ponts = []
    par_q = {}
    from scipy.spatial import cKDTree

    arbre = cKDTree(uv[idx])
    for i in idx:
        qd = ("h" if uv[i, 1] > 0 else "b") + ("d" if uv[i, 0] > 0 else "g")
        if par_q.get(qd, 0) >= RADIC_PAR_Q:
            continue
        for j in arbre.query_ball_point(uv[i], 0.17):
            j = idx[j]
            d = np.hypot(*(uv[j] - uv[i]))
            if d < 0.06:
                continue
            mil = (uv[i] + uv[j]) / 2
            if any(np.hypot(*(mil - (a + b) / 2)) < 0.12 for a, b in ponts):
                continue
            ts = np.linspace(0.0, 1.0, 24)
            pts = uv[i] + ts[:, None] * (uv[j] - uv[i])
            dedans = [occ(q) for q in pts]
            # pierre entre les deux : on sort de la chair, puis on y rentre une seule fois
            k1 = next((k for k, o in enumerate(dedans) if not o), None)
            k2 = next((k for k in range(len(dedans) - 1, -1, -1) if not dedans[k]), None)
            if k1 is None or k2 - k1 < 6 or not all(not o for o in dedans[k1 : k2 + 1]):
                continue
            ponts.append((uv[i].copy(), uv[j].copy()))
            par_q[qd] = par_q.get(qd, 0) + 1
            break
    Hr, Wr = np.zeros(UF.shape), np.zeros(UF.shape)
    for a, b in ponts:
        nrm = np.array([-(b - a)[1], (b - a)[0]])
        cb = rng.uniform(-0.2, 0.2)
        for t in np.linspace(0, 1, int(np.hypot(*(b - a)) / 0.0015) + 2):
            p = a + t * (b - a) + nrm * cb * 4 * t * (1 - t)
            w = RADIC_W1 + (RADIC_W0 - RADIC_W1) * abs(2 * t - 1) ** 1.5
            rr = w / 2
            kk = int(np.ceil(rr / G_)) + 1
            i, j = int(round((p[0] - U0) / G_)), int(round((p[1] - V0) / G_))
            sl = (slice(max(j - kk, 0), j + kk + 1), slice(max(i - kk, 0), i + kk + 1))
            s_ = np.hypot(UF[sl] - p[0], VF[sl] - p[1]) / rr
            hd = K_HW * w * np.clip(1 - s_, 0, 1)
            m_ = hd > Hr[sl]
            Hr[sl] = np.where(m_, hd, Hr[sl])
            Wr[sl] = np.where(m_, w, Wr[sl])
    return Hr, Wr, ponts


# Cette méthode permet de préparer les cordons : axes transposés, rayon lissé puis monotone depuis la paupière,
# dernière ramification ajoutée au bout des bras, effilement, hauteur, direction ; renvoie un dict de tableaux par point.
def preparer(UU, VV, G, d_pau, d_g, ok_lame):
    U0, V0 = UU[0, 0], VV[0, 0]
    pts, r_px, ar = graphe()
    uv, s = chair3b.transposer_uv(pts)
    r = r_px * s
    uv, part = chair3b.recourber(uv, r, UU, VV, d_g, G)
    n = len(uv)
    vs = voisins(n, ar)
    dp = echant(d_pau, uv, U0, V0, G)
    # rayon lissé le long des axes (bruit du squelette), fourches et bouts fixes
    r_s = r.copy()
    for _ in range(N_LISSE_R):
        r_n = np.array([np.mean(r_s[q]) if len(q) == 2 else r_s[i] for i, q in enumerate(vs)])
        r_s = 0.5 * r_s + 0.5 * r_n
    # dernière ramification : prolonge chaque bras (bout d'une branche d'au moins 0,03, loin de la paupière) dans sa
    # direction, avec une légère courbure, tant qu'il reste sur la face
    rng = np.random.default_rng(6944)
    nouv_uv, nouv_r, nouv_ar, bouts = [], [], [], []
    for i in range(n):
        if len(vs[i]) != 1 or dp[i] < D_EXT:
            continue
        chemin, prec, cur, long_ = [i], -1, i, 0.0
        while len(vs[cur]) <= 2 and long_ < 0.06:
            suiv = [q for q in vs[cur] if q != prec]
            if not suiv:
                break
            prec, cur = cur, suiv[0]
            long_ += float(np.hypot(*(uv[cur] - uv[prec])))
            chemin.append(cur)
            if len(vs[cur]) > 2:
                break
        if long_ < 0.03:
            continue  # barbe du squelette, pas un bras
        dirn = uv[i] - uv[chemin[min(len(chemin) - 1, 8)]]
        dirn = dirn / max(np.linalg.norm(dirn), 1e-9)
        courb = rng.uniform(-6, 6)  # rad/stud
        p, prev, k0 = uv[i].copy(), i, n + len(nouv_uv)
        nb = int(L_EXT / 0.003)
        for k in range(nb):
            a = courb * 0.003
            dirn = np.array([dirn[0] * np.cos(a) - dirn[1] * np.sin(a), dirn[0] * np.sin(a) + dirn[1] * np.cos(a)])
            p = p + dirn * 0.003
            if echant(ok_lame, p[None], U0, V0, G)[0] < 0.5:
                break
            nouv_uv.append(p.copy())
            nouv_r.append(r_s[i])
            nouv_ar.append((prev, n + len(nouv_uv) - 1))
            prev = n + len(nouv_uv) - 1
        bouts.append({"i": int(prev), "dir": dirn.tolist()})
    if nouv_uv:
        uv = np.r_[uv, np.array(nouv_uv)]
        r_s = np.r_[r_s, np.array(nouv_r)]
        ar = np.r_[ar, np.array(nouv_ar)]
        dp = np.r_[dp, echant(d_pau, np.array(nouv_uv), U0, V0, G)]
    faisc = np.zeros(len(uv), bool)
    if C5:  # étape 5 : faisceau vertical (« tendon central ») au départ des deux pointes de la paupière
        uv, r_s, ar, dp, faisc = faisceau(uv, r_s, ar, dp, faisc, UU, VV, G, d_pau, ok_lame)
    h_j, neuf = np.full(len(uv), np.inf), np.zeros(len(uv), bool)
    global DOME, LPARAM
    DOME, LPARAM = np.zeros(len(uv), bool), np.full(len(uv), -1.0)
    if JONC:  # jonction : l'élément continu remplace le haut du couloir œil → manche
        uv, r_s, ar, dp, faisc, h_j, neuf = jonction(uv, r_s, ar, dp, faisc, UU, VV, G, d_pau)
        # bouts : indices renumérotés (les points du couloir sont retirés), plus les pointes des nouvelles branches
        bouts = [{"i": int(JONC_NOUV[b["i"]]), "dir": b["dir"]} for b in bouts if JONC_NOUV[b["i"]] >= 0]
        bouts += [{"i": int(i_), "dir": d_} for i_, d_ in JONC_BOUTS]
    n = len(uv)
    vs = voisins(n, ar)
    L = np.maximum(np.hypot(*(uv[ar[:, 0]] - uv[ar[:, 1]]).T), 1e-5)
    A = coo_matrix((np.r_[L, L], (np.r_[ar[:, 0], ar[:, 1]], np.r_[ar[:, 1], ar[:, 0]])), shape=(n, n)).tocsr()
    # racines : points au bord de la paupière ; une composante sans racine part de son point le plus proche d'elle
    nc, lab = connected_components(A, directed=False)
    racines = set(np.nonzero(dp < 0.03)[0].tolist())
    for c in range(nc):
        mem = np.nonzero(lab == c)[0]
        if not racines.intersection(mem.tolist()):
            racines.add(int(mem[np.argmin(dp[mem])]))
    g = dijkstra(A, directed=False, indices=sorted(racines), min_only=True)
    g = np.where(np.isfinite(g), g, 0)
    # rayon monotone : un point n'est jamais plus large que le plus large de ses voisins plus proches de la racine
    r_m = r_s.copy()
    for i in np.argsort(g):
        dedans = [q for q in vs[i] if g[q] < g[i]]
        if dedans:
            r_m[i] = min(r_s[i], max(r_m[q] for q in dedans))
    # longueur restante jusqu'au bout le plus lointain vers l'extérieur (effilement sur la fin de chaque branche)
    reste = np.zeros(n)
    Ld = {}
    for (a, b), l in zip(ar, L):
        Ld[(a, b)] = Ld[(b, a)] = l
    for i in np.argsort(-g):
        dehors = [q for q in vs[i] if g[q] > g[i]]
        if dehors:
            reste[i] = max(reste[q] + Ld[(i, q)] for q in dehors)
    k = 1 + (K_BASE - 1) * (1 - lisse((dp - D_BASE) / 0.2))
    k[neuf] = 1.0  # l'élément de jonction garde ses largeurs relevées
    eff = np.clip(reste / L_TAPER, 0, 1) ** P_TAPER
    ordre = np.argsort(g)

    # Cette méthode permet de rendre un rayon monotone depuis la racine : jamais plus large que le plus large de ses
    # voisins plus proches d'elle.
    def mono(r_):
        r_ = r_.copy()
        for i in ordre:
            dedans = [q for q in vs[i] if g[q] < g[i]]
            if dedans:
                r_[i] = min(r_[i], max(r_[q] for q in dedans))
        return r_

    # recalage sur la référence transposée (3A) : la moitié du rayon est perdue par le minimum monotone et l'effilement
    # des branches courtes ; un facteur par distance (interpolé entre les bandes) ramène la médiane de chaque bande à la
    # cible, puis la monotonie est refaite
    k_cor = np.ones(n)
    centres = np.array([0.04, 0.2, 0.5, 1.0, 1.5, 2.0])
    for _ in range(3):
        r_f = mono(r_s * k_cor) * eff
        rap = []
        for c, cible in zip(centres, CIBLE):
            z = (np.abs(dp - c) < (0.04 if c < 0.1 else 0.06)) & (r_f > 0.002) & ~faisc
            rap.append(np.clip(cible / max(2 * np.median(r_f[z]), 1e-4), 0.5, 2.0) if z.sum() > 5 else 1.0)
        k_cor = k_cor * np.interp(dp, centres, rap)
        k_cor[faisc] = 1.0  # le faisceau garde sa largeur propre
    r_f = mono(r_s * k_cor * k) * eff
    r_f = mono(r_f)  # effilement compris : aucune remontée vers l'extérieur
    H = np.minimum(K_HW * 2 * r_f, H_CAP * k)
    if JONC:  # relief visé de l'élément de jonction, puis aucune remontée le long d'un chemin depuis la paupière
        if json.loads(Path(JONC).read_text(encoding="utf-8")).get("h_veine"):
            # reprise 8 : relief visé, plafonné par la règle des veines (≤ K_HW × largeur effilée) : pointes comprises
            H = mono(np.where(neuf, np.minimum(h_j, K_HW * 2 * r_f), H))
        else:
            H = mono(np.where(neuf, h_j, H))  # relief visé tel quel (pas de plafond des bras : la langue est plus haute)
    # direction de l'axe : axe principal des voisins à deux pas
    t = np.zeros((n, 2))
    for i in range(n):
        q = set(vs[i])
        for a in list(q):
            q.update(vs[a])
        q.discard(i)
        if not q:
            t[i] = (0, 1)
            continue
        d = uv[list(q)] - uv[i]
        _, _, vt = np.linalg.svd(d - d.mean(0) if len(q) > 2 else d, full_matrices=False)
        t[i] = vt[0]
    info = {"points_axe": int(n), "part_recourbee": round(part, 3), "bouts_prolonges": len(bouts),
            "racines": len(racines), "composantes": int(nc)}
    return {"uv": uv, "r_dessin": r_s, "r_mono": r_m, "r": r_f, "H": H, "t": t, "dp": dp, "g": g, "reste": reste,
            "ar": ar, "bouts": bouts, "k": k, "faisc": faisc, "dome": DOME, "lparam": LPARAM}, info


# Cette méthode permet de poser les cordons sur une grille (disques le long des axes, le plus haut gagne) : hauteur,
# coordonnée en travers (−1 à 1), largeur et distance à la paupière du cordon gagnant.
def cordons(prep, UU, VV, G):
    NY, NX = UU.shape
    U0, V0 = UU[0, 0], VV[0, 0]
    Hf, Ac, Wf = np.zeros((NY, NX)), np.zeros((NY, NX)), np.zeros((NY, NX))
    Tx, Ty = np.zeros((NY, NX)), np.zeros((NY, NX))
    Cu, Cv = np.zeros((NY, NX)), np.zeros((NY, NX))
    Df = np.full((NY, NX), 9.0)
    Lp = np.full((NY, NX), -1.0)
    dome_ = prep.get("dome", np.zeros(len(prep["uv"]), bool))
    lpar_ = prep.get("lparam", np.full(len(prep["uv"]), -1.0))
    for ((u, v), rr, hh, (tx, ty), dd), dm, lp in zip(zip(prep["uv"], prep["r"], prep["H"], prep["t"], prep["dp"]), dome_,
                                                     lpar_):
        if rr < 0.6 * G or hh <= 0:
            continue
        kk = int(np.ceil(rr / G)) + 1
        i, j = int(round((u - U0) / G)), int(round((v - V0) / G))
        ja, jb, ia, ib = max(j - kk, 0), min(j + kk + 1, NY), max(i - kk, 0), min(i + kk + 1, NX)
        if ja >= jb or ia >= ib:
            continue
        du, dv = UU[ja:jb, ia:ib] - u, VV[ja:jb, ia:ib] - v
        s2 = (du * du + dv * dv) / (rr * rr)
        if dm:  # langue (reprise 4) : section bombée pleine, bords qui retombent sur la pierre
            hd = hh * np.clip(1 - s2, 0, 1) ** 0.75
        elif TOIT:  # toit adouci : crête au milieu, flancs qui descendent jusqu'à la pierre
            hd = hh * np.clip(1 - np.sqrt(s2), 0, 1) ** P_TOIT
        else:
            hd = hh * np.clip(1 - s2, 0, 1) ** SECTION
        mieux = hd > Hf[ja:jb, ia:ib]
        if not mieux.any():
            continue
        Hf[ja:jb, ia:ib] = np.where(mieux, hd, Hf[ja:jb, ia:ib])
        Ac[ja:jb, ia:ib] = np.where(mieux, (-du * ty + dv * tx) / rr, Ac[ja:jb, ia:ib])
        Wf[ja:jb, ia:ib] = np.where(mieux, 2 * rr, Wf[ja:jb, ia:ib])
        Df[ja:jb, ia:ib] = np.where(mieux, dd, Df[ja:jb, ia:ib])
        Tx[ja:jb, ia:ib] = np.where(mieux, tx, Tx[ja:jb, ia:ib])
        Ty[ja:jb, ia:ib] = np.where(mieux, ty, Ty[ja:jb, ia:ib])
        Cu[ja:jb, ia:ib] = np.where(mieux, u, Cu[ja:jb, ia:ib])
        Cv[ja:jb, ia:ib] = np.where(mieux, v, Cv[ja:jb, ia:ib])
        Lp[ja:jb, ia:ib] = np.where(mieux, lp, Lp[ja:jb, ia:ib])
    global LP_GRILLE
    LP_GRILLE = Lp
    return Hf, Ac, Wf, Df, Tx, Ty, Cu, Cv


# Cette méthode permet de tirer un bruit lisse, centré réduit, à graine fixe, à l'échelle donnée (studs).
def bruit(shape, echelle, pas, graine):
    b = ndi.gaussian_filter(np.random.default_rng(graine).standard_normal(shape), echelle / pas)
    return b / (b.std() + 1e-9)


# Cette méthode permet de lisser un bruit blanc le long d'un champ de directions (convolution intégrale de ligne) sur
# les pixels d'une zone : des stries qui suivent la direction, se rejoignent quand les directions convergent.
def lic(tx, ty, b, zone, n=20, pas=1.0):
    jj, ii = np.nonzero(zone)
    acc = b[jj, ii].copy()
    for sg in (1.0, -1.0):
        y, x = jj.astype(float), ii.astype(float)
        px, py = sg * tx[jj, ii], sg * ty[jj, ii]
        for _ in range(n):
            vx = ndi.map_coordinates(tx, [y, x], order=1, mode="nearest")
            vy = ndi.map_coordinates(ty, [y, x], order=1, mode="nearest")
            f = np.where(vx * px + vy * py < 0, -1.0, 1.0)  # orientation (pas de sens) : on garde le sens du pas précédent
            vx, vy = vx * f, vy * f
            x, y = x + vx * pas, y + vy * pas
            acc += ndi.map_coordinates(b, [y, x], order=1, mode="nearest")
            px, py = vx, vy
    out = np.full(b.shape, np.nan)
    out[jj, ii] = acc / (2 * n + 1)
    return out


# Cette méthode permet de calculer le relief des fibres (0 sillon, 1 crête) dans une zone, à partir d'un champ de
# directions : stries longues (bruit de grain FIB_PAS / 2,5 lissé le long des directions), grain fin plus court.
def fibres(tx, ty, zone, pas, graine):
    rng = np.random.default_rng(graine)
    b1 = ndi.gaussian_filter(rng.standard_normal(tx.shape), FIB_PAS / 2.6 / pas)
    b2 = ndi.gaussian_filter(rng.standard_normal(tx.shape), 0.0016 / pas)
    l1 = lic(tx, ty, b1, zone, n=int(E("CHAIR4_LIC", 0.08) / pas))
    l2 = lic(tx, ty, b2, zone, n=int(0.014 / pas))
    z = zone
    l1 = (l1 - np.nanmean(l1[z])) / (np.nanstd(l1[z]) + 1e-9)
    l2 = (l2 - np.nanmean(l2[z])) / (np.nanstd(l2[z]) + 1e-9)
    amp = np.clip(0.8 + 0.2 * bruit(tx.shape, 0.06, pas, graine + 2), 0.4, 1.0)
    T = 0.5 + amp * (0.19 * np.tanh(1.3 * l1) + 0.035 * l2)
    return np.where(z, np.clip(T, 0, 1), 0.5)


# Cette méthode permet de poser la chair de l'étape 4 sur la grille de la paupière : cordons effilés et monotones,
# palmure basse dans la collerette, couleur fondue depuis la paupière ; écrit la texture de fibres (fibres.png,
# plan.json) et les bouts (bouts.json) dans dos. Renvoie hauteur, couleur, rugosité, distance, masque et infos.
def poser(UU, VV, G, m_out, m_in, d_pau, u_pau, pau, bw, dos):
    import chair_veines as cv

    ok_lame, d_g, _ = cv.masque_lame(UU, VV)
    if JONC:  # la face est ouverte jusqu'au haut de la lame, seulement près de l'élément de jonction
        J, _ = jonction_lire()
        pts = np.array([p[:2] for e in J["elements"].values() for p in e] + [p[:2] for b in J["branches"].values()
                                                                               for p in b["pts"]])
        from scipy.spatial import cKDTree

        d_j, _ = cKDTree(pts).query(np.c_[UU.ravel(), VV.ravel()])
        ok_haut, _, _ = cv.masque_lame(UU, VV, v_max=1.50)
        ok_lame = np.maximum(ok_lame, ok_haut * (d_j.reshape(UU.shape) < 0.12))
        coupe = coupe_haut_lame(UU, VV)
        if coupe is not None:  # reprise 8 : rien au-dessus du haut de la lame près du manche (le bandage prend le relais)
            ok_lame = ok_lame * ~coupe
    prep, info = preparer(UU, VV, G, d_pau, d_g, ok_lame)
    # cordons sur la grille fine (pas G_T, alignée : la grille grossière en est un point sur deux)
    NY, NX = UU.shape
    k2 = int(round(G / G_T))
    uf = UU[0, 0] + np.arange((NX - 1) * k2 + 1) * G_T
    vf = VV[0, 0] + np.arange((NY - 1) * k2 + 1) * G_T
    UF, VF = np.meshgrid(uf, vf)
    Hf, Ac, Wf, Df, Tx, Ty, Cu, Cv = cordons(prep, UF, VF, G_T)
    crete = np.where(Hf > 0, np.clip(1 - np.abs(Ac), 0, 1), 0.0)  # 1 sur la crête, 0 au pied (étape 5)
    radic = np.zeros(UF.shape, bool)
    if C5:  # radicelles : ponts fins entre bras voisins, plus bas que les cordons ; ils comptent comme bouts fins
        Hr, Wr, ponts = radicelles(prep, Hf, UF, VF, G_T)
        radic = (Hr > 0) & (Hr > Hf)
        Hf = np.where(radic, Hr, Hf)
        Wf = np.where(radic, Wr, Wf)
        Df = np.where(radic, 1.0, Df)
        info["radicelles"] = len(ponts)
    Hc = ndi.gaussian_filter(Hf, 0.7)[::k2, ::k2]
    Wc, Dc = Wf[::k2, ::k2], Df[::k2, ::k2]
    # masse (dessin plein de 3B reprise 1 sans élargissement, vrais trous seuls) et palmure
    phi0, _, _ = chair3b.reconstruire(UU, VV, G, d_g, elargir=False)
    F0 = (ndi.gaussian_filter(phi0, chair3b.LISSAGE / G) > 0) & ~m_in
    trous, n_trous = chair3b.vrais_trous(UU, VV, G, d_g, m_in)
    M = ndi.binary_fill_holes(F0 | m_out) & ~m_in & ~trous
    M = morphology.remove_small_objects(M, max_size=30)
    if JONC:  # reprise 8 : pas de palmure héritée du dessin dans le couloir (les bras retirés n'y laissent pas de nappe)
        J_, poly_ = jonction_lire()
        if "couloir" in J_:
            dc_ = dans_poly(np.c_[UU.ravel(), VV.ravel()], poly_).reshape(UU.shape) & (VV > J_.get("couloir_v_min", 0.30))
            M &= ~dc_
    ferme = M & ~F0 & ~m_out  # fentes et petits creux enfermés : comblés
    zone_web = (M & (d_pau < D_WEB + 0.08)) | ferme
    w_web = ndi.gaussian_filter(zone_web.astype(float), 1.5) * (1 - lisse((d_pau - D_WEB) / 0.08) * ~ferme)
    h_web = K_WEB * ndi.gaussian_filter(ndi.maximum_filter(Hc, size=int(0.05 / G) | 1), 2.0) * w_web
    h = np.maximum(Hc, h_web) * ~m_in
    h = ndi.gaussian_filter(h, 0.6)
    m_f = None
    if JONC:  # F1 : fente en amande pointue creusée dans la langue (fond = pierre)
        J_, _ = jonction_lire()
        if "F1_fente" in J_:
            fu, fv, fa, fb = J_["F1_fente"]
            vv_ = np.abs(VV - fv) / (fb / 2)
            lar = (fa / 2) * np.sqrt(np.clip(1 - vv_ ** 2, 0, 1)) ** 1.3  # pointue en haut et en bas
            dedans_f = (np.abs(UU - fu) < lar) & (vv_ < 1)
            m_f = ndi.gaussian_filter(dedans_f.astype(float), 0.6)
            h = h * (1 - m_f)
    F = ((Hc > 0.0015) | (h_web > 0.003)) & ~m_out & ~m_in
    cord = Hc > 0.0015
    if m_f is not None:  # fond de F1 : pas de peau, la pierre
        F &= ~(m_f > 0.5)
        cord &= ~(m_f > 0.5)
    # couleur : rose au pied de la paupière → rouge-brun sur FONTE → bordeaux → violet ; bouts sombres ; palmure plus
    # sombre
    t = np.clip(d_pau, 0, None)
    if JONC:  # langue : couleur du liseré (rouge-brun) qui glisse vers le bordeaux en montant, jamais violette
        lp_c = LP_GRILLE[::k2, ::k2]
        t = np.where(lp_c >= 0, FONTE + 0.5 * np.clip(lp_c, 0, 1), t)
    k1 = lisse(t / FONTE)[..., None]
    col = C_ROSE * (1 - k1) + C_COLL * k1
    c_bras = np.where((t < 0.6)[..., None], C_COLL + (C_BORD - C_COLL) * lisse((t - FONTE) / (0.6 - FONTE))[..., None],
                      C_BORD + (C_VIOL - C_BORD) * lisse((t - 0.6) / 0.6)[..., None])
    col = np.where((t < FONTE)[..., None], col, c_bras)
    _, ind = ndi.distance_transform_edt(~cord, return_indices=True)
    w_loc = np.where(cord, Wc, Wc[ind[0], ind[1]])
    k_bout = lisse((0.03 - w_loc) / 0.02)[..., None]
    col = col * (1 - k_bout) + C_BOUT * k_bout
    k_w = (np.clip(h_web / np.maximum(Hc + 1e-4, 1e-4), 0, 1) * (h_web > Hc) * lisse((t - FONTE) / 0.05))[..., None]
    col = col * (1 - 0.25 * k_w) + C_WEB * 0.25 * k_w  # palmure à peine plus sombre : la collerette reste une masse rouge
    rug = np.where(t < D_WEB, RUG_COLL, RUG_BRAS)

    # texture des fibres (grille fine) : champ de directions (le long de l'axe dans les cordons, rayonnant au départ de
    # la paupière, concentrique sur la paupière), lissé en angle double, puis stries tirées le long de ce champ
    sh = UF.shape
    zoom = lambda a, o=1: ndi.zoom(a.astype(float), k2, order=o)[: sh[0], : sh[1]]
    pau_f = zoom(pau) > 0.5
    u_f = zoom(np.clip(u_pau, 0, 1))
    dp_f = zoom(d_pau)
    gy, gx = np.gradient(dp_f)
    gyu, gxu = np.gradient(ndi.gaussian_filter(u_f, 2.0))
    nrm = lambda a, b: (a / np.maximum(np.hypot(a, b), 1e-9), b / np.maximum(np.hypot(a, b), 1e-9))
    rx, ry = nrm(gx, gy)
    cx_, cy_ = nrm(-gyu, gxu)
    w_a = (Hf > 0) * (1.0 + 2.0 * lisse((dp_f - 0.15) / 0.2))
    w_r = 1.2 * (1 - lisse((dp_f - 0.05) / 0.25)) * ~pau_f
    w_p = 4.0 * pau_f
    C = w_a * (Tx * Tx - Ty * Ty) + w_r * (rx * rx - ry * ry) + w_p * (cx_ * cx_ - cy_ * cy_)
    S = w_a * 2 * Tx * Ty + w_r * 2 * rx * ry + w_p * 2 * cx_ * cy_
    sig = 0.012 / G_T
    C, S = ndi.gaussian_filter(C, sig), ndi.gaussian_filter(S, sig)
    th = 0.5 * np.arctan2(S, C)
    zone_f = (Hf > 0) | pau_f | (zoom(h_web) > 0.002)
    T = fibres(np.cos(th), np.sin(th), zone_f, G_T, 11)
    # sur les bras (cordons plus étroits que 0,075, hors collerette) : sillons réguliers suivant l'axe, un par
    # SILLON_PAS de largeur (≈ 4 à la base), qui se resserrent et fusionnent quand le bras s'amincit ; ondulés
    n_s = np.clip(Wf / E("CHAIR4_SILLON_PAS", 0.011), 1.0, 6.5)
    # écart en travers : depuis le centre du disque gagnant, projeté sur la normale du champ lissé (pas de damier)
    a_s = ((UF - Cu) * -np.sin(th) + (VF - Cv) * np.cos(th)) / np.maximum(Wf / 2, 1e-4) + 0.08 * bruit(sh, 0.03, G_T, 31)
    f_s = 0.5 + 0.5 * np.cos(np.pi * n_s * a_s)
    w_s = ndi.gaussian_filter(((Hf > 0) & (Wf < 0.075) & (Wf > 0.008)).astype(float), 2.0) * lisse((dp_f - 0.03) / 0.08)
    k_s = E("CHAIR4_K_SILLON", 0.2 if C5 else 0.5)  # étape 5 : sillons discrets (« pas un dos plat strié »)
    T = np.where(Hf > 0, T + w_s * k_s * (0.30 * (f_s - 0.5) * 2 - (T - 0.5) * 0.4), T)
    k_p = E("CHAIR5_K_FIB_PAU", 1.6 if C5 else 0.6)  # étape 5 : liseré nettement strié
    T = np.where(pau_f, 0.5 + k_p * (T - 0.5) * lisse((u_f - 0.04) / 0.08), T)  # arête nette côté œil, sans strie
    # palmure (hors cordons et paupière) : stries atténuées, on lit les tendons, pas un pelage
    T = np.where(~(Hf > 0) & ~pau_f, 0.5 + (T - 0.5) * E("CHAIR4_K_FIB_WEB", 0.25), T)
    masque_f = ~(zoom(m_in) > 0.5)
    # B : crête des bras (étape 5 : plus claire et plus lisse dans la matière), nulle sur la paupière et les radicelles
    img = np.dstack([T, masque_f.astype(float), np.where(pau_f | radic, 0.0, crete) if C5 else np.zeros(sh)])
    Image.fromarray((np.clip(img[::-1], 0, 1) * 255).round().astype(np.uint8)).save(dos / "fibres.png")
    # emprise des bouts fins (largeur < 0,014) : peinte aussi sur la lame (relais si la décimation mange la pointe)
    np.save(dos / "bouts_fins.npy", ((Hf > 0) & (Wf < 0.014)).astype(np.uint8))
    plan = {"u_min": float(uf[0] - G_T / 2), "v_min": float(vf[0] - G_T / 2), "lu": float(len(uf) * G_T),
            "lv": float(len(vf) * G_T), "nx": len(uf), "ny": len(vf), "pas": G_T}
    (dos / "plan.json").write_text(json.dumps(plan, indent=1), encoding="utf-8")
    bouts = [{"uv": prep["uv"][b["i"]].round(5).tolist(), "dir": np.round(b["dir"], 4).tolist(),
              "d_pau": round(float(prep["dp"][b["i"]]), 3)} for b in prep["bouts"]]
    (dos / "bouts.json").write_text(json.dumps(bouts, indent=0), encoding="utf-8")
    # axes (mesures) : position, rayons, hauteur, distance, longueur restante
    np.savez_compressed(dos / "axes4.npz", uv=prep["uv"], r=prep["r"], r_mono=prep["r_mono"], r_dessin=prep["r_dessin"],
                        H=prep["H"], dp=prep["dp"], g=prep["g"], reste=prep["reste"], ar=prep["ar"])
    np.save(dos / "cordons.npy", cord & ~m_out)
    np.save(dos / "radicelles.npy", radic[::k2, ::k2])
    info.update({"vrais_trous": n_trous, "surface_studs2": round(float(F.sum() * G * G), 3), "variante": VAR,
                 "k_base": K_BASE, "h_cordon_max": round(float(Hc.max()), 4)})
    dist = np.where(F, d_pau, 9.0)
    return h, np.clip(col, 0, 1), rug, dist, F, info
