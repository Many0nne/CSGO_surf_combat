# /// script
# dependencies = ["numpy", "scipy", "scikit-image", "triangle", "shapely"]
# ///
# Étape 1, reprise 7 (#694) : lame entière jusqu'à sa pointe virtuelle, tous les bords affûtés, biseaux plans.
# - Bord gauche : enveloppe convexe des points de la silhouette (aucune inflexion, renflement gardé, entailles
#   ignorées), simplifiée en segments ; son dernier segment est prolongé jusqu'au bord droit = pointe virtuelle.
# - Bord droit : droite ajustée sur la silhouette. Haut : corne (pointe → creux → coin rentrant), jonction de poignée,
#   épaulement, pan à 45°.
# - Section : plateau plan (épaisseur T) = contour décalé vers l'intérieur de la largeur du biseau de chaque segment
#   (lignes parallèles au fil) ; biseaux plans du plateau jusqu'au fil (TF). Seul le passage sous la poignée garde T.
# - La coupe du bout (à la hauteur de l'image) est faite ensuite dans Blender par booléen (forme_blender.py).
# Sortie : forme_mesh.json complété ("lame_biseaux", demi-sphère de l'œil, repères).
import json
import math
from pathlib import Path

import numpy as np
import triangle
from scipy.ndimage import median_filter
from scipy.spatial import ConvexHull
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import unary_union
from skimage.measure import approximate_polygon

ICI = Path(__file__).parent
REL = json.loads((ICI / "controle" / "releve.json").read_text(encoding="utf-8"))
MESH = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
RP = REL["repere"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
mask = np.load(ICI / "controle" / "masque_redresse.npy")
KXG, KXD = 1.155, 1.19
T, TF = 0.20, 0.02  # reprise 8 : plateau 0,30 → 0,20
W_G, W_D, W_CORNE, W_HAUT = 0.26, 0.15, 0.23, 0.15  # largeurs de biseau (reprise 9 : -24 %, calées sur l'image)
R_POIGNEE = 0.17
TIP, CORNE_MID, JG, JD = (289, 237), (343, 273), (398, 295), (472, 340)
A45, B45 = (574, 364.7), (592, 392)
Y_COUPE_G, Y_COUPE_D = 981, 966  # hauteur de la coupe du bout, à gauche et à droite (image)


# Cette méthode permet de convertir un point de l'image redressée (px) en coordonnées de face (X, Z), studs.
def m(p):
    x, y = p
    k = KXG if x < XA else KXD
    return np.array([(x - XA) * k * S, (YJ - y) * S])


# Cette méthode permet de calculer l'intersection de deux droites (point + direction).
def inter(p, u, q, v):
    A = np.array([[u[0], -v[0]], [u[1], -v[1]]])
    s_, _ = np.linalg.solve(A, q - p)
    return p + s_ * u


# ── bord gauche : enveloppe convexe de la silhouette, chaîne gauche, simplifiée ──
ys = np.arange(TIP[1], 946)
xg = median_filter(np.array([np.nonzero(mask[y])[0].min() for y in ys], float), 9, mode="nearest")
pts = np.c_[xg, ys]
pts = np.vstack([pts, [TIP]])
h = ConvexHull(pts)
hv = pts[h.vertices]
gauche = hv[hv[:, 0] <= np.interp(hv[:, 1], ys, xg) + 0.5]  # sommets de la chaîne gauche
gauche = gauche[np.argsort(gauche[:, 1])]
gauche = gauche[gauche[:, 1] >= TIP[1]]
gauche[0] = TIP
gauche = approximate_polygon(gauche, tolerance=2.0)
# ── bord droit : droite ajustée ──
yd = np.arange(410, 961)
xd = median_filter(np.array([np.nonzero(mask[y])[0].max() for y in yd], float), 61, mode="nearest")
cd = np.polyfit(yd, xd, 1)
D1 = np.array([np.polyval(cd, B45[1] + 30), B45[1] + 30.0])
ud = np.array([cd[0], 1.0]) / math.hypot(cd[0], 1.0)
# ── pointe virtuelle : dernier segment gauche prolongé ∩ bord droit (en px ; mêmes droites en face après échelle) ──
g1, g2 = gauche[-2], gauche[-1]
ug = (g2 - g1) / np.linalg.norm(g2 - g1)
PV = inter(g2, ug, D1, ud)
# coupe : points des deux bords aux hauteurs de l'image
C_G = g2 + ug * (Y_COUPE_G - g2[1]) / ug[1]
C_D = D1 + ud * (Y_COUPE_D - D1[1]) / ud[1]
# le contour descend un peu sous la coupe (retiré ensuite par le booléen)
L_G = g2 + ug * (Y_COUPE_G + 35 - g2[1]) / ug[1]
L_D = D1 + ud * (Y_COUPE_D + 35 - D1[1]) / ud[1]
print("bord gauche :", len(gauche) - 1, "segments ; pointe virtuelle (px)", PV.round(1), "; coupe", C_G.round(1),
      C_D.round(1))

# ── contour (face), sens antihoraire en (X, Z) ; largeur de biseau du segment qui part de chaque sommet ──
jg, jd = m(JG), m(JD)
ujj = (jd - jg) / np.linalg.norm(jd - jg)
H1 = jg + ujj * ((-R_POIGNEE - jg[0]) / ujj[0])
H2 = jg + ujj * ((R_POIGNEE - jg[0]) / ujj[0])
# parcours : pointe de la corne → bord gauche (bas) → bas → bord droit (haut) → pan → épaulement → poignée → corne
P, Wd, Tf = [], [], []


# Cette méthode permet d'ajouter un sommet du contour avec la largeur de biseau du segment suivant et l'épaisseur au bord.
def ajoute(p, w, tf=TF):
    P.append(np.asarray(p, float))
    Wd.append(w)
    Tf.append(tf)


for q in gauche[:-1]:  # le dernier point est aligné avec son prolongement : remplacé par L_G
    ajoute(m(q), W_G)
ajoute(m(PV), W_D)  # reprise 8 : pointe complète (la pointe virtuelle), pas de coupe
# reprise 13 : plus de pan à 45°. Le bord droit monte jusqu'à une pointe vive TR (relevée sur l'image), puis le bord
# supérieur droit revient vers la poignée en courbe creuse (Bézier quadratique calée sur le masque : passe par
# (526, 366) et (559, 370)). Biseau de largeur constante W_HAUT le long de ce bord.
# calé en 3/4 recalé : relevé sur la face (596, 369) puis corrigé de (-6, -24) px, l'écart mesuré en 3/4 (le même
# que celui de l'ancien pan à 45°)
TR = np.array([590.0, 345.0])
X_HD = XA + 0.164 / (S * KXD)  # bord droit de la poignée (px) : la courbe y aboutit, sans coude au coin rentrant
P0D = np.array([X_HD, 343.0])
CTRL_D = 2 * np.array([524.0, 344.0]) - 0.5 * (P0D + TR)
COURBE_D = [(1 - u) ** 2 * TR + 2 * u * (1 - u) * CTRL_D + u ** 2 * P0D for u in np.linspace(0, 1, 9)[:-1]]
# reprise 14 : le coin haut droit suit la ligne claire de l'image (arête plat/tranchant du dessus, relevée en 3/4 sur
# l'image redressée), ramenée en coordonnées de face par DELTA_COIN (écart 3/4 → face, ajusté par mesure de l'arête
# rendue). V1 : la silhouette suit cette ligne (biseau constant W_HAUT). V2 : silhouette en arc léger (flèche
# FLECHE_V2), l'arête plat/tranchant suit la ligne (biseau de largeur variable, nulle à la pointe : croissant).
import os as _os  # noqa: E402

COIN = _os.environ.get("MIASMA_COIN", "V2")
LIGNE_3Q = np.array([[463, 371], [481, 375], [501, 381], [521, 387], [535, 389], [551, 388], [567, 385],
                     [583, 379], [596, 369.6]], float)
DELTA_COIN = np.array([float(v) for v in _os.environ.get("MIASMA_DELTA_COIN", "-7,-24").split(",")])
CORR_Y = np.array([float(v) for v in _os.environ.get("MIASMA_CORR_Y", "-2,-2,-2,-2,-2,-4,-4,-6,0").split(",")])  # V2 : écart mesuré de l'arête rendue
LIGNE_F = LIGNE_3Q + DELTA_COIN + (np.c_[np.zeros(9), CORR_Y] if COIN == "V2" else 0)
LIGNE_F[-1] = TR  # la pointe ne bouge pas (validée en reprise 13)
FLECHE_V2 = float(_os.environ.get("MIASMA_FLECHE_V2", "0.08"))  # studs ; V4 retenue (reprise 17) ; V2 = 0,045, V3 = 0,061


# Cette méthode permet d'échantillonner une courbe lisse (spline paramétrique) passant par des points, de a à b.
def lisse(pts, n_):
    from scipy.interpolate import make_interp_spline
    d_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
    sp = make_interp_spline(d_ / d_[-1], pts, k=3, bc_type="natural")
    return sp(np.linspace(0, 1, n_))


if COIN in ("V1", "V2"):
    # départ au bord droit de la poignée, dans le prolongement de la ligne
    lf = LIGNE_F[LIGNE_F[:, 0] > X_HD + 3]  # les points sous la poignée sont écartés
    l0 = lf[0] + (lf[0] - lf[1]) * (lf[0][0] - X_HD) / (lf[1][0] - lf[0][0])
    ligne = np.vstack([l0, lf])
    N_ARC = 18
    if COIN == "V1":
        sil = lisse(ligne, N_ARC + 1)  # poignée → pointe
        largeurs = [W_HAUT] * N_ARC
    else:
        P0 = np.array([X_HD, ligne[0][1] - W_HAUT / S - 1.0])  # bord haut à la poignée
        # reprise 16 : arc symétrique (parabole) sur tout le segment visible, creux au milieu (u = 0,5), flèche
        # FLECHE_V2 (V2 : 0,045 ; V3 : voir MIASMA_FLECHE_V2). Segments réguliers (moins de petits segments près de la
        # pointe, donc moins de facettes en éventail).
        u_ = np.linspace(0, 1, N_ARC + 1)
        corde_ = TR - P0
        nor_ = np.array([-corde_[1], corde_[0]]) / np.linalg.norm(corde_)
        if nor_[1] < 0:
            nor_ = -nor_
        FLECHE_BASE = 0.045

        # Cette méthode permet de donner le point de l'arc (px) au paramètre u pour une flèche donnée (studs).
        def arc_d(u, fl):
            u = np.asarray(u, float)
            return P0 + np.outer(u, corde_) + np.outer(4 * u * (1 - u) * fl / S, nor_)

        sil_base = arc_d(u_, FLECHE_BASE)
        sil = arc_d(u_, FLECHE_V2)
        TG_D = np.array(m(arc_d([1e-4], FLECHE_V2)[0])) - np.array(m(P0))  # tangente de sortie du manche
        arete = lisse(ligne, 200)
        largeurs = []
        for i in range(N_ARC):  # largeurs du croissant de V2 (distance de la silhouette de V2 à l'arête relevée)
            mi = (sil_base[i] + sil_base[i + 1]) / 2
            mm = m(mi)
            dd = min(np.linalg.norm(np.array(m(q)) - mm) for q in arete)
            largeurs.append(max(dd, 0.012))
        SIL_D = sil
    P0D = sil[0]
    COURBE_D = list(sil[::-1][:-1])  # de la pointe vers la poignée (sans le point de la poignée)
    W_COURBE = largeurs[::-1]
    print("coin", COIN, "largeurs (pointe → poignée)", [round(w, 3) for w in W_COURBE])
    for q, w in zip(COURBE_D, W_COURBE):
        ajoute(m(q), w)
else:
    for q in COURBE_D:  # de la pointe vers la poignée
        ajoute(m(q), W_HAUT)
# reprise 9 : le coin rentrant relevé à l'étape 0 (JG) tombait sur les racines de chair et faisait un cran. Le haut
# de la corne est maintenant une courbe régulière creusée (Bézier quadratique) de la pointe jusqu'au bord gauche de la
# poignée, creusée de 6,5 px sous la corde comme le bord de l'image (relevé : CORNE_MID).
X_HG = XA - 0.164 / (S * KXG)  # bord gauche de la poignée, en px
HG = np.array([X_HG, JG[1] + (X_HG - JG[0]) * (JD[1] - JG[1]) / (JD[0] - JG[0])])
tip_ = np.array(TIP, float)
corde = HG - tip_
nrm_ = np.array([-corde[1], corde[0]]) / np.linalg.norm(corde)
if nrm_[1] < 0:
    nrm_ = -nrm_  # vers le bas de l'image (creusé)
CTRL = (tip_ + HG) / 2 + nrm_ * 2 * 6.5
if COIN == "V2":
    # alignement : angle entre la tangente du bord gauche (corne) à son arrivée au manche et celle du bord droit à sa
    # sortie du manche (coordonnées de la pièce, studs), et écart de hauteur (bord gauche prolongé droit)
    tg_g = np.array(m(HG)) - np.array(m(HG + 1e-3 * (CTRL - HG)))  # sens gauche → droite
    ang = math.degrees(math.atan2(TG_D[1], TG_D[0]) - math.atan2(tg_g[1], tg_g[0]))
    pg, pd = np.array(m(HG)), np.array(m(P0D))
    z_prol = pg[1] + tg_g[1] / tg_g[0] * (pd[0] - pg[0])
    print(f"ALIGNEMENT angle {ang:+.2f}° ; écart de hauteur {pd[1] - z_prol:+.3f} stud ; flèche {FLECHE_V2}")
ARC = [(1 - u) ** 2 * HG + 2 * u * (1 - u) * CTRL + u ** 2 * tip_ for u in np.linspace(0, 1, 8)[:-1]]
ajoute(m(P0D), W_HAUT)  # bord droit de la poignée → bord gauche de la poignée (sous la poignée : la soie et la bague portent l'épaisseur)
if COIN == "V2":
    # reprise 16 : transition cachée sous le manche (Hermite cubique, en px) du bord droit (tangente de sortie de
    # l'arc) au bord gauche (tangente de la corne) : la ligne est continue (C1) sous la soie et la bague
    tg_d_px = arc_d([1e-4], FLECHE_V2)[0] - P0D
    tg_d_px = tg_d_px / np.linalg.norm(tg_d_px)
    tg_g_px = -(CTRL - HG) / np.linalg.norm(CTRL - HG)
    lg_ = np.linalg.norm(P0D - HG)
    for s_ in (0.25, 0.5, 0.75):  # de P0D vers HG
        h00, h10 = 2 * s_ ** 3 - 3 * s_ ** 2 + 1, s_ ** 3 - 2 * s_ ** 2 + s_
        h01, h11 = -2 * s_ ** 3 + 3 * s_ ** 2, s_ ** 3 - s_ ** 2
        q = h00 * P0D + h10 * (-tg_d_px) * lg_ + h01 * HG + h11 * (-tg_g_px) * lg_
        ajoute(m(q), W_HAUT)
for q in ARC:  # courbe du haut de la corne, de la poignée vers la pointe
    ajoute(m(q), W_CORNE)
P = np.array(P)
aire = 0.5 * np.sum(P[:, 0] * np.roll(P[:, 1], -1) - np.roll(P[:, 0], -1) * P[:, 1])
assert aire > 0, "contour attendu antihoraire"
n = len(P)
# ── surface : épaisseur = min(T, plans de biseau) ; plan du segment i = TF au fil, T à la distance W_i du fil ──
SEG = [(P[i], P[(i + 1) % n], Wd[i]) for i in range(n) if Wd[i] > 0]


# Cette méthode permet de calculer la distance d'un point à un segment.
def dseg(p, a, b):
    ab = b - a
    u_ = np.clip((p - a) @ ab / (ab @ ab), 0, 1)
    return float(np.linalg.norm(p - (a + u_ * ab)))


# Cette méthode permet de donner l'épaisseur de la lame en un point de la face (min du plateau et des biseaux).
def epaisseur(p, exclus=()):
    h = T
    for k_, (a_, b_, w_) in enumerate(SEG):
        if k_ not in exclus:
            h = min(h, TF + (T - TF) * dseg(p, a_, b_) / w_)
    return h


poly = Polygon(P)
bandes = unary_union([LineString([a_, b_]).buffer(w_, cap_style="round") for a_, b_, w_ in SEG])
plat = poly.difference(bandes)
plat = max(plat.geoms, key=lambda g_: g_.area) if plat.geom_type == "MultiPolygon" else plat
plat = plat.simplify(1e-4)
# arêtes entre deux biseaux voisins : depuis chaque sommet convexe, droite où les deux plans sont égaux, jusqu'au
# plateau ou jusqu'à la rencontre d'un troisième plan
aretes = []
idx = {i: k_ for k_, i in enumerate([i for i in range(n) if Wd[i] > 0])}
for i in range(n):
    a_, b_, c_ = P[i - 1], P[i], P[(i + 1) % n]
    u1, u2 = (b_ - a_) / np.linalg.norm(b_ - a_), (c_ - b_) / np.linalg.norm(c_ - b_)
    if u1[0] * u2[1] - u1[1] * u2[0] <= 0 or Wd[i - 1] <= 0 or Wd[i] <= 0:
        continue  # sommet rentrant ou sans biseau
    n1, n2 = np.array([-u1[1], u1[0]]), np.array([-u2[1], u2[0]])
    g_ = n1 / Wd[i - 1] - n2 / Wd[i]
    r = np.array([-g_[1], g_[0]])
    r = r / np.linalg.norm(r)
    if n1 @ r < 0:
        r = -r
    paire = (idx[(i - 1) % n], idx[i])
    fin = b_
    for s_ in np.linspace(0.002, 3.0, 1500):
        q = b_ + r * s_
        h2 = TF + (T - TF) * (n1 @ (q - b_)) / Wd[i - 1]
        if h2 >= epaisseur(q, exclus=paire) - 1e-6 or not poly.contains(Point(q)):
            break
        fin = q
    aretes.append((b_, fin))
# triangulation contrainte : contour, bord du plateau, arêtes
pts, segs = [], []


# Cette méthode permet d'ajouter une polyligne (fermée ou non) aux contraintes de la triangulation.
def contrainte(coords, ferme):
    i0 = len(pts)
    pts.extend([list(map(float, c)) for c in coords])
    k = len(coords)
    for j in range(k - 1 + (1 if ferme else 0)):
        segs.append((i0 + j, i0 + (j + 1) % k))


PL = np.array(plat.exterior.coords)[:-1]
contrainte(P, True)
contrainte(PL, True)
for a_, b_ in aretes:
    k_ = int(np.argmin(np.linalg.norm(PL - b_, axis=1)))
    if np.linalg.norm(PL[k_] - b_) < 0.03:
        b_ = PL[k_]  # fin d'arête accrochée au sommet du plateau
    if np.linalg.norm(b_ - a_) > 1e-3:
        contrainte([a_, b_], False)
# fusion des points en double (sinon triangle plante)
pts = np.array(pts)
uniq, remap = [], []
for q in pts:
    for k_, u_ in enumerate(uniq):
        if np.linalg.norm(q - u_) < 1e-5:
            remap.append(k_)
            break
    else:
        remap.append(len(uniq))
        uniq.append(q)
segs = sorted({tuple(sorted((remap[a_], remap[b_]))) for a_, b_ in segs if remap[a_] != remap[b_]})
tri = triangle.triangulate({"vertices": np.array(uniq), "segments": np.array(segs)}, "pq20a0.02")
TV, TT = tri["vertices"], tri["triangles"]
TT = TT[[poly.contains(Point(TV[f].mean(axis=0))) for f in TT]]
hv = np.array([epaisseur(q) for q in TV])
nv = len(TV)
V = [[q[0], -h / 2, q[1]] for q, h in zip(TV, hv)] + [[q[0], h / 2, q[1]] for q, h in zip(TV, hv)]
faces = []
for a_, b_, c_ in TT:
    a_, b_, c_ = int(a_), int(b_), int(c_)
    faces.append([a_, c_, b_])
    faces.append([nv + a_, nv + b_, nv + c_])
# flancs du fil : arêtes de bord de la triangulation
compte = {}
for f in TT:
    for j in range(3):
        e = tuple(sorted((int(f[j]), int(f[(j + 1) % 3]))))
        compte[e] = compte.get(e, 0) + 1
for (a_, b_), k_ in compte.items():
    if k_ == 1:
        faces.append([a_, b_, nv + b_, nv + a_])
I = np.array(plat.exterior.coords)
print("plateau :", len(I) - 1, "sommets ; arêtes entre biseaux :", len(aretes), "; triangles face :", len(TT))

# ── œil : demi-sphère sur le plateau avant ; repères ──
ic = m(RP["iris_c"])
# X de l'œil (choix de l'utilisateur, œil étape 3 reprise 1) : −0,066, pupille sur l'axe du manche en vue 3/4
# (parallaxe de la face en Y = −0,1) et marges plus égales à gauche et à droite ; 0 = axe en vue de face (iris relevé
# sur l'image : +0,009). MIASMA_OEIL_X le surcharge.
oeil = [float(_os.environ.get("MIASMA_OEIL_X", "-0.066")), -T / 2, float(ic[1])]
emp = MESH["empties"]
emp["OeilCentre"]["loc"] = oeil
cc = m(PV)
emp["Pointe"]["loc"] = [float(cc[0]), 0.0, float(cc[1])]
MESH["globe"] = {"centre": oeil, "rayon": 0.37, "demi": True}
V = [[float(x) for x in v] for v in V]
MESH["lame_biseaux"] = {"verts": V, "faces": faces, "coupe": None, "coupe_ref": [m(C_G).tolist(), m(C_D).tolist()],
                        "pointe_virtuelle": m(PV).tolist(), "contour": P.tolist(), "plateau": I.tolist()}
for k_ in ("lame_simple", "lame_plans"):
    MESH.pop(k_, None)
MESH["info"].update({"KXG": KXG, "KXD": KXD, "T_centre": T, "T_fil": TF, "biseaux": [W_G, W_D, W_CORNE, W_HAUT],
                     "B_dos": 0.0})
Z_TOP = MESH["info"]["Z_top"]
MESH["info"]["longueur_totale"] = float(Z_TOP - m(PV)[1])
MESH["info"]["Z_bas"] = float(m(PV)[1])
(ICI / "forme_mesh.json").write_text(json.dumps(MESH), encoding="utf-8")
print("longueur totale (pommeau → pointe) :", round(MESH["info"]["longueur_totale"], 3), "stud")
print(f"lame : {n} sommets de contour, {sum(len(f) - 2 for f in faces)} triangles avant la coupe")
