# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Étape 1, reprise 3 (#694) : lame construite par PLANS EXPLICITES (plus d'épaisseur interpolée point par point).
# - Solide des faces F = intersection de demi-espaces : dos plan (Y ≤ B) et, pour chaque facette de la face avant,
#   « épaisseur ≤ plan_i(X, Z) ». Toute facette est donc exactement plane et les plis sont les intersections des plans
#   (surface convexe : chaque pli est une arête saillante).
# - Contour C = prisme du contour de face (polygone à quelques points relevés), traversant en Y.
# - Lame = F ∩ C, puis découpes par booléens Blender (solveur Exact) : face du dessus de l'épaulement droit, entailles,
#   encoches du fil, marche du bout, alvéole de l'œil (sphère + chanfrein conique).
# Repère : X vers le fil, Z vers le pommeau, -Y = face de l'œil. Coordonnées image : image redressée, non élargie.
# Entrées : controle/releve.json, forme_mesh.json (forme_geo.py). Sortie : ajoute "lame_plans" à forme_mesh.json.
import json
import math
from pathlib import Path

import numpy as np
from scipy.spatial import ConvexHull, HalfspaceIntersection

ICI = Path(__file__).parent
REL = json.loads((ICI / "controle" / "releve.json").read_text(encoding="utf-8"))
MESH = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
RP, TR = REL["repere"], REL["traces_redresses"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
KX = MESH["info"]["KX"]


# Cette méthode permet de convertir un point de l'image redressée (px) en coordonnées de face (X, Z) en studs,
# lame élargie de KX autour de l'axe.
def m(x, y):
    return np.array([(x - XA) * KX * S, (YJ - y) * S])


# ── Contour de face (px, image redressée) : quelques points relevés, pans longs ──
TIP, JG, JD, COIN = (289, 237), (398, 295), (472, 340), (596, 370)
A45 = (574, 364.7)  # début du pan à 45° sur le haut de l'épaulement
B45 = (592, 392)  # fin du pan à 45° sur le fil
FIL = [(585, 440), (573, 500), (559, 560), (545, 620), (532, 710), (522, 800), (509, 890), (500, 950)]
BAS = [(496, 966), (481, 972), (472, 967), (463, 977), (442, 981)]  # bout cassé, petite encoche au milieu
CORNE_MID = (343, 273)  # bord supérieur de la corne légèrement creusé (7 px sous la droite pointe → coin rentrant)
# ligne du dos : les points relevés à l'étape 0 (bande gauche), plus un point intermédiaire décalé de ±2,5 px sur les
# segments longs → ~19 segments irréguliers (bas → haut)
_rng_c = np.random.default_rng(1694)
_bg = [tuple(q) for q in TR["bande_gauche"]][1:-1][::-1]
DOS = []
for a_, b_ in zip(_bg, _bg[1:] + [None]):
    DOS.append(a_)
    if b_ is not None and math.dist(a_, b_) > 45:
        mx, my = (a_[0] + b_[0]) / 2, (a_[1] + b_[1]) / 2
        DOS.append((mx + _rng_c.uniform(-2.5, 2.5), my + _rng_c.uniform(-4, 4)))
CONTOUR_PX = [TIP, CORNE_MID, JG, JD, A45, B45] + FIL + BAS + DOS
CONTOUR = np.array([m(*p) for p in CONTOUR_PX])

# ── Plans de la face avant : épaisseur t(X, Z) = a X + c Z + d ──
T_DOS_EDGE = 0.40


# Cette méthode permet de calculer le plan t = aX + cZ + d passant par trois points (X, Z, t).
def plan3(p1, p2, p3):
    A = np.array([[p[0], p[1], 1.0] for p in (p1, p2, p3)])
    return np.linalg.solve(A, np.array([p[2] for p in (p1, p2, p3)]))


# Cette méthode permet d'évaluer un plan (a, c, d) en (X, Z).
def ev(pl, X, Z):
    return pl[0] * X + pl[1] * Z + pl[2]


PLANS = {}
# haut de lame : un seul plan, du dos (0,48) vers l'épaulement droit (0,38), sans pente en Z
PLANS["haut"] = np.array([-0.04, 0.0, 0.48 - 0.04 * 1.2])
# l'arête centrale basse commence ~0,3 sous le bas de l'alvéole (Z_R1) ; au-dessus, le plan « haut » seul. Sous Z_R1,
# un plan « bas » de même pente en X (pli horizontal, pas de chevron) qui amincit la lame vers le bout.
_ic = m(*RP["iris_c"])
Z_R1 = float(_ic[1] - 0.357 - 0.03 - 0.3)
_am = [m(*q) for q in TR["arete_mediane"]]
R1 = np.array([float(np.interp(Z_R1, [q[1] for q in _am[::-1]], [q[0] for q in _am[::-1]])), Z_R1])
R2 = _am[-1]
t1 = ev(PLANS["haut"], *R1)
C_BAS = 0.10  # amincissement vers le bout (crête : 0,43 sous l'œil → 0,18 au bout)
PLANS["bas"] = np.array([PLANS["haut"][0], C_BAS, PLANS["haut"][2] - C_BAS * Z_R1])
# arête saillante : deux plans qui contiennent la crête (R1 → R2) et retombent de part et d'autre. Surface convexe :
# leurs plis avec « haut » partent de R1 en V, de pente α / C_BAS. Saillie faible (α 0,05 et 0,08) pour garder ce V
# presque à plat, sous l'alvéole.
A_G, A_D = 0.07, -0.10
_tb1, _tb2 = ev(PLANS["bas"], *R1), ev(PLANS["bas"], *R2)
for _nom, _a in (("bas_gauche", A_G), ("bas_droit", A_D)):
    PLANS[_nom] = plan3((*R1, _tb1), (*R2, _tb2), (R1[0] + 1.0, R1[1], _tb1 + PLANS["bas"][0] + _a))
del PLANS["bas"]
# biseau du fil : nul au fil en bas, s'efface vers le haut (le haut de l'épaulement garde sa pleine épaisseur)
f0, f1 = m(*FIL[1]), m(*FIL[-1])
u = (f1 - f0) / np.linalg.norm(f1 - f0)
n_in = np.array([-u[1], u[0]])
if n_in[0] > 0:
    n_in = -n_in  # vers l'intérieur (vers -X)
Z_BAS = f1[1]
G_BISEAU, H_BISEAU, T_FIL = 0.5, 0.08, 0.03
# t = T_FIL + G * n_in·(P - f1) + H * (Z - Z_BAS)
PLANS["biseau_fil"] = np.array([G_BISEAU * n_in[0], G_BISEAU * n_in[1] + H_BISEAU,
                                T_FIL - G_BISEAU * (n_in @ f1) - H_BISEAU * Z_BAS])
rng = np.random.default_rng(694)
# pans du dos (reprise 5) : un plan par arête de l'enveloppe convexe de la ligne du dos (19 segments relevés) ; tous
# passent par le bord à 0,40 → pans voisins jointifs sur une arête commune, sans marche ; enveloppe convexe → aucun pan
# prolongé ne passe sous un autre segment
_ld = np.array([m(*q) for q in [BAS[-1]] + DOS])
_hv = ConvexHull(_ld).vertices
CHAINE = _ld[sorted(_hv, key=lambda i: _ld[i][1])]
for i, (p_, q_) in enumerate(zip(CHAINE[:-1], CHAINE[1:])):
    d = (q_ - p_) / np.linalg.norm(q_ - p_)
    nin = np.array([d[1], -d[0]])
    if nin[0] < 0:
        nin = -nin
    s_ = rng.uniform(0.40, 0.55)
    PLANS[f"pan_dos_{i}"] = np.array([s_ * nin[0], s_ * nin[1], 0.40 - s_ * (nin @ p_)])
# corne gauche : grand plan, nul sur la base (P → coin rentrant), enfoncé de 0,40 à la pointe
jg, tip = m(*JG), m(*TIP)
P = jg + np.array([-0.45, -30 * S])
bd = (jg - P) / np.linalg.norm(jg - P)
nb = np.array([-bd[1], bd[0]])
if nb @ (tip - P) < 0:
    nb = -nb
lam_tip = nb @ (tip - P)
k = 0.40 / lam_tip  # reprise 4 : enfoncé de 0,40 à la pointe
PLANS["corne"] = PLANS["haut"] - np.array([k * nb[0], k * nb[1], -k * (nb @ P)])

# dos à Y = B : l'axe de la poignée au milieu de l'épaisseur du haut de lame
B = float(ev(PLANS["haut"], 0.0, 0.0)) / 2

# ── Solide F par intersection de demi-espaces : A·(X, Y, Z) + b ≤ 0 ──
hs = [[0, 1, 0, -B]]  # Y ≤ B
for pl in PLANS.values():  # B - Y ≤ aX + cZ + d  ⇔  -aX - Y - cZ + (B - d) ≤ 0
    hs.append([-pl[0], -1, -pl[1], B - pl[2]])
for ax, lo, hi in ((0, -3.0, 3.0), (2, -6.0, 1.5)):
    v = [0, 0, 0]
    v[ax] = -1
    hs.append(v + [lo])
    v = [0, 0, 0]
    v[ax] = 1
    hs.append(v + [-hi])
hs = np.array(hs, float)
inter = np.array([0.0, B - 0.05, -2.0])
assert np.all(hs[:, :3] @ inter + hs[:, 3] < 0), "point intérieur hors d'un demi-espace"
hsi = HalfspaceIntersection(hs, inter)
V = hsi.intersections
hull = ConvexHull(V)
# regroupe les triangles de l'enveloppe par plan → facettes (polygones ordonnés)
cles = {}
for simp, eq in zip(hull.simplices, hull.equations):
    cle = tuple(np.round(eq, 6))
    cles.setdefault(cle, set()).update(simp.tolist())
faces = []
for cle, idx in cles.items():
    idx = list(idx)
    nrm = np.array(cle[:3])
    c = V[idx].mean(axis=0)
    e1 = np.cross(nrm, [0, 0, 1] if abs(nrm[2]) < 0.9 else [1, 0, 0])
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(nrm, e1)
    ang = [math.atan2((V[i] - c) @ e2, (V[i] - c) @ e1) for i in idx]
    o = [i for _, i in sorted(zip(ang, idx))]
    # orientation : normale sortante
    if np.cross(V[o[1]] - V[o[0]], V[o[2]] - V[o[0]]) @ nrm < 0:
        o = o[::-1]
    faces.append(o)
F = {"verts": V.tolist(), "faces": faces}

# ── Contour C : prisme du contour, traversant en Y ──
Yf, Yb = B - 1.2, B + 0.15
n = len(CONTOUR)
aire = 0.5 * np.sum(CONTOUR[:, 0] * np.roll(CONTOUR[:, 1], -1) - np.roll(CONTOUR[:, 0], -1) * CONTOUR[:, 1])
cont = CONTOUR if aire > 0 else CONTOUR[::-1]  # antihoraire en (X, Z)
cv = [[x, Yf, z] for x, z in cont] + [[x, Yb, z] for x, z in cont]
# (X, Z) antihoraire vu depuis -Y : normale -Y → face avant dans l'ordre inverse
cf = [list(range(n))[::-1] if False else list(range(n)), list(range(2 * n - 1, n - 1, -1))]
# vérifie l'orientation de la face avant (normale vers -Y)
p0, p1, p2 = (np.array(cv[i]) for i in cf[0][:3])
if np.cross(p1 - p0, p2 - p0)[1] > 0:
    cf = [cf[0][::-1], cf[1][::-1]]
    flip = True
else:
    flip = False
for i in range(n):
    j = (i + 1) % n
    cf.append([i, n + i, n + j, j] if not flip else [i, j, n + j, n + i])
C = {"verts": cv, "faces": cf}


# Cette méthode permet de construire un solide convexe (sommets, facettes ordonnées) à partir de points.
def convexe(points):
    pts = np.asarray(points, float)
    h = ConvexHull(pts)
    grp = {}
    for simp, eq in zip(h.simplices, h.equations):
        grp.setdefault(tuple(np.round(eq, 6)), set()).update(simp.tolist())
    fs = []
    for cle, idx in grp.items():
        idx = list(idx)
        nrm = np.array(cle[:3])
        c = pts[idx].mean(axis=0)
        e1 = np.cross(nrm, [0, 0, 1] if abs(nrm[2]) < 0.9 else [1, 0, 0])
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(nrm, e1)
        o = [i for _, i in sorted(zip([math.atan2((pts[i] - c) @ e2, (pts[i] - c) @ e1) for i in idx], idx))]
        if np.cross(pts[o[1]] - pts[o[0]], pts[o[2]] - pts[o[0]]) @ nrm < 0:
            o = o[::-1]
        fs.append(o)
    return {"verts": pts.tolist(), "faces": fs}


# Cette méthode permet de construire un solide convexe par intersection de demi-espaces (A·x + b ≤ 0).
def convexe_hs(hs_, inter_):
    return convexe(HalfspaceIntersection(np.array(hs_, float), np.array(inter_, float)).intersections)


coupes = []
# face du dessus de l'épaulement droit : plan qui passe par l'arête avant (silhouette abaissée de DZ à l'avant) et par
# la silhouette à l'arrière ; limité à X > JD (coin rentrant, sous les racines)
jd, a45 = m(*JD), m(*A45)
t_ep = float(ev(PLANS["haut"], *a45))
DZ = 0.075
Y_av, Y_ar = B - t_ep, B + 0.05
dir_s = (a45 - jd) / np.linalg.norm(a45 - jd)
pente = dir_s[1] / dir_s[0]  # dZ/dX de la silhouette
# plan : Z = jd_z + pente (X - jd_x) + (Y - Y_ar) * DZ / (Y_ar - Y_av)  → matière au-dessus enlevée
kY = DZ / (Y_ar - Y_av)
hs_ep = [[pente, kY, -1, jd[1] - pente * jd[0] - kY * Y_ar],  # Z ≥ plan  ⇔  plan - Z ≤ 0
         [-1, 0, 0, jd[0]], [1, 0, 0, -3.0], [0, 1, 0, -(B + 0.3)], [0, -1, 0, B - 1.5], [0, 0, 1, -1.5]]
coupes.append(("face_dessus_epaule", convexe_hs(hs_ep, [jd[0] + 0.5, B - 0.3, jd[1] + 0.3])))


# Cette méthode permet de donner l'épaisseur de la face (plans de F seulement) en un point (X, Z).
def t_face(X, Z):
    return min(float(ev(v, X, Z)) for v in PLANS.values())


# Cette méthode permet de construire un éclat du dos : V ouvert dont les deux parois traversent l'épaisseur en biais
# (large à l'avant, étroit au dos plan), plus une rampe d'arrachement qui part de la face et plonge vers le bord.
def eclat(bord, nin, ouv, prof, decal, ar=0.35, y_face=0.0):
    tg = np.array([-nin[1], nin[0]])
    if tg[1] < 0:
        tg = -tg
    e1, e2 = bord + tg * ouv / 2 - nin * 0.12, bord - tg * ouv / 2 - nin * 0.12
    a_ = bord + nin * prof + tg * decal * ouv
    cr = bord + nin * (prof + 0.10) + tg * decal * ouv * 0.5
    pts = [[*q, y_face - 0.3] for q in (e1, e2, a_, cr)]
    pts = [[q[0], q[2], q[1]] for q in pts]  # (X, Y, Z)
    pts.append([cr[0], y_face + 0.001, cr[1]])  # la rampe touche la face ici
    for q in (bord + tg * ouv * 0.6 - nin * 0.12, bord - tg * ouv * 0.6 - nin * 0.12):
        pts.append([q[0], y_face + 0.08, q[1]])  # 0,08 sous la face au bord
    c0 = bord - nin * 0.12
    for q in (e1, e2, a_):
        r = c0 + (q - c0) * ar
        pts.append([r[0], B + 0.02, r[1]])  # V étroit au dos plan
    return convexe(pts)


# Cette méthode permet de trouver le point de la ligne du dos à la hauteur y (px) et sa normale intérieure.
def bord_dos(y):
    pts = [BAS[-1]] + DOS + [TIP]
    xs = [q[0] for q in pts[::-1]]
    ys = [q[1] for q in pts[::-1]]
    b_ = m(float(np.interp(y, ys, xs)), y)
    seg = m(float(np.interp(y - 8, ys, xs)), y - 8) - m(float(np.interp(y + 8, ys, xs)), y + 8)
    tg = seg / np.linalg.norm(seg)
    nin = np.array([tg[1], -tg[0]])
    return b_, (nin if nin[0] > 0 else -nin)


# éclats aux positions relevées à l'étape 0 (bord gauche de la silhouette)
for ey in [327, 463, 518, 589, 858, 903]:
    b_, nin = bord_dos(ey)
    v_ = eclat(b_, nin, rng.uniform(0.12, 0.25), rng.uniform(0.06, 0.15), rng.uniform(-0.3, 0.3),
               rng.uniform(0.25, 0.5), B - t_face(*b_))
    coupes.append((f"eclat_dos_{ey}", v_))
for ey in [508, 780]:
    bx = float(np.interp(ey, [q[1] for q in FIL], [q[0] for q in FIL]))
    v_ = eclat(m(bx, ey), np.array([-1.0, 0.0]), 0.05, 0.03, 0.1, 0.6, B - t_face(*m(bx, ey)))
    coupes.append((f"encoche_fil_{ey}", v_))

# une seule marche, à gauche du bout, discrète. L'arête centrale aboutit au coin bas gauche : la marche est prise
# juste à droite de l'arête, sur le plan bas droit (enlève 0,07 sur 0,17 de haut et 0,2 de large).
bas_g = m(*BAS[-1])
pl = PLANS["bas_droit"]
z_bout = float(m(*BAS[1])[1])
hs_m = [[pl[0], 1, pl[1], pl[2] - B - 0.07],  # Y ≤ B - t_bd + 0,07 : matière devant ce plan enlevée
        [0, 0, 1, -(z_bout + 0.17)], [1, 0, 0, -(R2[0] + 0.2)], [-1, 0, 0, -3.0], [0, -1, 0, B - 1.5],
        [0, 0, -1, -6.0]]
coupes.append(("marche_bout", convexe_hs(hs_m, [R2[0] + 0.05, B - 0.6, z_bout])))

# ── Alvéole de l'œil : sphère R + jeu, chanfrein conique ──
R_GLOBE, JEU, FOND_MIN, PROF_MAX = 0.37, 0.01, 0.05, 0.25
ic = m(*RP["iris_c"])
plans_actifs = {k_: float(ev(v, *ic)) for k_, v in PLANS.items()}
t_oeil = min(plans_actifs.values())
Rs = R_GLOBE + JEU
prof = min(PROF_MAX, t_oeil - FOND_MIN)
y_face = B - t_oeil
cy = y_face + prof - Rs
r_ouv = math.sqrt(Rs**2 - (Rs - prof) ** 2)
CH_L, CH_P = 0.03, 0.02
r_ch = math.sqrt(Rs**2 - (Rs - prof + CH_P) ** 2)  # rayon de la sphère à la profondeur du chanfrein
alveole = {"centre": [float(ic[0]), cy, float(ic[1])], "rayon": Rs,
           "cone": {"y_haut": y_face - 0.3, "r_haut": r_ch + (CH_P + 0.3) * (r_ouv + CH_L - r_ch) / CH_P,
                    "y_bas": y_face + CH_P, "r_bas": r_ch}}

# repères mis à jour
emp = MESH["empties"]
emp["OeilCentre"]["loc"] = alveole["centre"]
pb = m(*((np.array(BAS[0]) + np.array(BAS[-1])) / 2))
emp["Pointe"]["loc"] = [float(pb[0]), B - 0.15, float(pb[1])]
MESH["globe"]["centre"] = alveole["centre"]
MESH["info"].update({"B_dos": B, "alveole_profondeur": prof, "alveole_ouverture": 2 * r_ouv,
                     "alveole_ouverture_chanfrein": 2 * (r_ouv + CH_L), "saillie_globe_devant_face": y_face - (cy - R_GLOBE),
                     "plans_a_l_oeil": plans_actifs})
MESH["lame_plans"] = {"F": F, "C": C, "coupes": [{"nom": k_, **v} for k_, v in coupes], "alveole": alveole,
                      "plans": {k_: v.tolist() for k_, v in PLANS.items()}, "B": B}
(ICI / "forme_mesh.json").write_text(json.dumps(MESH), encoding="utf-8")
print("F :", len(V), "sommets,", len(faces), "facettes ; plans actifs :",
      sorted({k_ for k_ in PLANS if any(abs(np.array(cle[:3]) @ [-PLANS[k_][0], -1, -PLANS[k_][1]] /
                                            np.linalg.norm([-PLANS[k_][0], -1, -PLANS[k_][1]]) - 1) < 1e-6
                                        for cle in cles)}))
print(f"B {B:.3f} ; œil : épaisseur {t_oeil:.3f}, profondeur {prof:.3f}, ouverture Ø {2 * r_ouv:.3f}, "
      f"saillie {y_face - (cy - R_GLOBE):.3f} ; épaisseur au coin de l'épaulement {t_ep:.3f}")
