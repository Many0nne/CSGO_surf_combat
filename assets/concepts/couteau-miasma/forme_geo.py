# /// script
# dependencies = ["numpy", "scipy", "scikit-image", "triangle"]
# ///
# Étape 1 (#694) : géométrie du couteau MIASMA (lame, poignée, bande, pommeau) calculée hors de Blender.
# Repère (studs) : X = droite de l'image (tranchant), Z = haut (pommeau), -Y = face vue sur l'image (face de l'œil).
# Origine : axe de la poignée, à la hauteur de la jonction relevée à l'étape 0.
# Entrées : controle/releve.json, controle/masque_redresse.npy. Sortie : forme_mesh.json (lu par forme_blender.py).
import json
import math
from pathlib import Path

import numpy as np
import triangle
from scipy import ndimage as ndi
from skimage import measure

ICI = Path(__file__).parent
REL = json.loads((ICI / "controle" / "releve.json").read_text(encoding="utf-8"))
RP = REL["repere"]
TR = REL["traces_redresses"]
S, XA, YJ = RP["s"], RP["x_axe"], RP["y_jonction"]
mask = np.load(ICI / "controle" / "masque_redresse.npy")
H, W = mask.shape
rng = np.random.default_rng(694)

# reprise 1 : l'image est un 3/4 (yaw 33,4°) : sa face est raccourcie de cos 33,4° = 0,84. On élargit la lame en X
# autour de l'axe (×1/0,84) pour que le 3/4 rendu ait la largeur de l'image ; longueurs inchangées. Le travail se
# fait sur le masque et les tracés élargis (pixels isotropes ensuite).
# Le facteur théorique (1/0,84 = 1,19) laissait le 3/4 rendu 7 à 10 % plus étroit que l'image sur toute la hauteur
# (mesuré rangée par rangée sur etape1_34_recale.png : dos plan derrière l'axe et perspective de l'image) : 1,28.
KX = 1.28


# Cette méthode permet d'élargir des abscisses (pixels de l'image redressée) autour de l'axe de la poignée.
def elargit(x):
    return XA + (np.asarray(x, float) - XA) * KX


_yy, _xx = np.mgrid[0:H, 0:W].astype(float)
mask = ndi.map_coordinates(mask.astype(float), [_yy, XA + (_xx - XA) / KX], order=1) > 0.5
TR = {k: ({kk: [float(elargit(vv[0])), vv[1]] for kk, vv in v.items()} if isinstance(v, dict)
          else [[float(elargit(q[0])), q[1]] for q in v]) for k, v in TR.items()}

# ── Décisions du relecteur (étape 0) ──
T_DOS = 0.50  # épaisseur au pli des pans du dos ; les pans (0,08-0,13) ramènent le bord du dos à ~0,40 (décision)
T_BISEAU = 0.17  # épaisseur au départ du biseau du fil (bande droite)
T_FIL = 0.03  # épaisseur au fil
LARG_BISEAU_FIL = 0.26  # largeur du biseau du fil sur la face (reprise 1 : plus large et plus visible)
PANS_DOS = (0.18, 0.26)  # largeur des pans du côté du dos, sur la face
PANS_DOS_PROF = (0.08, 0.13)  # enfoncement de ces pans au bord du dos
CHANF_POINTE = 0.32  # enfoncement du grand plan de la corne gauche au bord supérieur (reprise 2)
LARG_CORNE = 0.45  # largeur du plan de la corne à sa base, depuis le coin rentrant (reprise 2)
EP_EPAULE_D = 0.36  # épaisseur au bord de l'épaulement droit (reprise 2 : ≥ 0,35)
MARCHES = ((0.17, 0.08), (0.38, 0.07))  # bout cassé : (distance au bout, hauteur de marche) en studs
# alvéole de l'œil (correction de l'utilisateur) : ronde, à la taille du globe, rien autour (bourrelet et veines
# viendront par-dessus) ; profondeur limitée par l'épaisseur, dos plan intact
R_GLOBE = 0.37
JEU = 0.01
CREUX_MAX = 0.25  # profondeur visée au centre
FOND_MIN = 0.03  # pierre laissée partout sous l'alvéole (côté fil compris)
CHANF_L, CHANF_P = 0.03, 0.02  # chanfrein de l'arête : largeur, profondeur
ARETE_HAUT = 0.12  # saillie de l'arête basse au bout de la lame (reprise 1 : lisible au 3/4)
ARETE_DEMI = 0.24  # demi-largeur des facettes de l'arête (studs)


# Cette méthode permet de convertir des pixels de l'image redressée en studs (X, Z) du repère de l'arme.
def px2st(x, y):
    return (np.asarray(x) - XA) * S, (YJ - np.asarray(y)) * S


# Cette méthode permet de lire une polyligne en x fonction de y (tracé quasi vertical) lorsqu'on suit un bord.
def x_de_y(pts, y):
    p = sorted(pts, key=lambda q: q[1])
    return np.interp(y, [q[1] for q in p], [q[0] for q in p])


# Cette méthode permet de calculer la distance de points à une polyligne (vectorisé).
def dist_poly(px, py, pts):
    pts = np.asarray(pts, float)
    d = np.full(np.shape(px), np.inf)
    for (x1, y1), (x2, y2) in zip(pts[:-1], pts[1:]):
        vx, vy = x2 - x1, y2 - y1
        L2 = vx * vx + vy * vy or 1e-9
        t = np.clip(((px - x1) * vx + (py - y1) * vy) / L2, 0, 1)
        d = np.minimum(d, np.hypot(px - (x1 + t * vx), py - (y1 + t * vy)))
    return d


# ── 1. Face avant (raster, pixels de l'image redressée) ──
yy, xx = np.mgrid[0:H, 0:W].astype(float)
lame = mask.copy()
demi_poignee = RP["w_poignee_px"] / 2 * KX + 2
lame[(yy < YJ) & (np.abs(xx - XA) < demi_poignee)] = False
# bord gauche = ligne intérieure de la bande (la bande est la tranche du dos)
bg = TR["bande_gauche"]
xl = x_de_y(bg, yy)
lame &= xx > xl
# bord haut = silhouette moins la face supérieure (bande de ~6 px vue d'en haut, tangage ~12°). Les arêtes relevées
# (triangle clair de la pointe gauche, arête du haut de l'épaulement droit) sont des chanfreins de la face avant,
# traités dans l'épaisseur (le triangle fait 54 px de haut : trop pour une face du dessus de 0,40 vue à 12°).
FACE_SUP_PX = 6
haut = TR["arete_epaule_g"] + TR["arete_epaule_d"]
hx = [q[0] for q in haut]
hy = [q[1] for q in haut]
y_haut = np.interp(xx, hx, hy, left=-1e9, right=-1e9)
# bord supérieur : net et rectiligne sur l'image, retracé à l'œil (le masque y porte les racines et la fumée) :
# pointe gauche → coin rentrant gauche → coin rentrant droit (sous les racines) → coin de l'épaulement droit
BORD_SUP = [TR["arete_epaule_g"][0], TR["jonction"][0], TR["jonction"][1], TR["arete_epaule_d"][-1]]
haut_col = np.interp(np.arange(W), [q[0] for q in BORD_SUP], [q[1] for q in BORD_SUP], left=-1e9, right=-1e9)
lame &= yy > haut_col[None, :] + FACE_SUP_PX
# sous ce trait, la matière est pleine (le masque, rongé par la fumée et les racines, y faisait un escalier)
_coin_x = TR["arete_epaule_d"][-1][0]
lame |= (yy > haut_col[None, :] + FACE_SUP_PX) & (yy < haut_col[None, :] + FACE_SUP_PX + 45) & (xx > xl) & (
    xx < _coin_x)
lame[(yy < YJ) & (np.abs(xx - XA) < demi_poignee)] = False
# reprise 2 : l'épaulement droit montre sur l'image une face du dessus éclairée sur toute sa longueur (l'épaisseur
# vue d'en haut), puis le pan à 45° du coin. Le bord avant de la face suit donc l'arête relevée (coin rentrant →
# arête → coin) ; le bord arrière reste sur la silhouette (BORD_SUP) : le flanc entre les deux est la face du dessus.
JD = TR["jonction"][1]
AVANT_D = [[JD[0], JD[1] + FACE_SUP_PX]] + [q for q in TR["arete_epaule_d"] if q[0] > JD[0] + 4]
_av = np.interp(np.arange(W), [q[0] for q in AVANT_D], [q[1] for q in AVANT_D], left=-1e9, right=-1e9)
lame &= yy > _av[None, :]
# entailles du bord gauche (dos) : les plus marquées de la silhouette, reportées sur la ligne du dos, en V
# dissymétrique à travers toute l'épaisseur (flanc long en haut, court en bas, comme un éclat arraché)
ENTAILLES_DOS = []
for ex, ey in TR["entailles"]:
    if ex < XA:
        x0 = float(x_de_y(bg, ey))
        prof, haut_v, bas_v = rng.uniform(6, 15), rng.uniform(6, 17), rng.uniform(3, 8)
        dy = yy - ey
        frac = np.where(dy < 0, 1 + dy / haut_v, 1 - dy / bas_v)
        v = (dy > -haut_v) & (dy < bas_v) & (xx < x0 + prof * frac)
        lame &= ~v
        # côté dos plan, l'entaille ne traverse qu'en partie (rainure de profondeur variable sur la tranche)
        ENTAILLES_DOS.append((ey, haut_v, bas_v, rng.uniform(0.15, 0.85)))
lab = measure.label(lame)
lame = lab == max(measure.regionprops(lab), key=lambda r: r.area).label
lame = ndi.binary_fill_holes(lame)
# fil (bord droit) presque droit : bord du masque lissé sous le coin de l'épaulement, puis 3 petites encoches
_coin = TR["arete_epaule_d"][-1]
_y0 = int(math.ceil(_coin[1])) + 18
_xr = np.array([np.nonzero(lame[y])[0].max() if lame[y].any() else np.nan for y in range(H)])
_ok = ~np.isnan(_xr)
_xr_l = np.interp(np.arange(H), np.nonzero(_ok)[0], _xr[_ok])
# lissage limité au fil proprement dit : au-dessus du coin bas droit (sinon le bout cassé en biais rogne le bas)
_y1 = int(min(q[1] for q in TR["pointe_cassee"] if q[0] > XA + 40)) - 3
_seg = ndi.uniform_filter1d(ndi.median_filter(_xr_l[_y0:_y1], size=61, mode="nearest"), 25, mode="nearest")
_xr_l[_y0:_y1] = _seg
for y in range(_y0, _y1):
    lame[y, int(math.ceil(_xr_l[y])) + 1 :] = False
if __import__("os").environ.get("MIASMA_DEBUG"):
    print("FIL", [(y, _xr[y], round(_xr_l[y], 1)) for y in range(400, 1000, 60)])
ent_d = sorted([q for q in TR["entailles"] if q[0] > XA], key=lambda q: q[1])
encoches = [ent_d[1][1], ent_d[-1][1], 0.5 * (ent_d[-1][1] + RP["y_bot"])]
for ey in encoches:
    prof, demi = rng.uniform(3, 5), rng.uniform(3, 5)
    x0 = _xr_l[int(ey)]
    v = (np.abs(yy - ey) < demi) & (xx > x0 - prof * (1 - np.abs(yy - ey) / demi))
    lame &= ~v

# bord droit (fil) par rangée
# bord droit (fil) par rangée ; au-dessus du coin de l'épaulement droit, le fil reste à l'aplomb du coin (sinon le haut
# de l'épaulement gauche, coupé par la poignée, serait pris pour un fil)
lignes = np.arange(H)
xr_rang = np.array([np.nonzero(lame[y])[0].max() if lame[y].any() else np.nan for y in lignes])
coin = TR["arete_epaule_d"][-1]
xr_rang[: int(math.ceil(coin[1])) + 1] = coin[0]


# Cette méthode permet de calculer l'épaisseur de base (coin de couperet + biseau du fil) en des points de la face
# lorsqu'on prépare l'alvéole ou la face avant (avant arête, chanfreins et éclats).
def epaisseur_coin(px, py):
    rang = np.clip(np.round(py).astype(int), 0, H - 1)
    xr = np.where(np.isnan(xr_rang[rang]), px, xr_rang[rang]) + 0.5
    xl_v = x_de_y(bg, py)
    xb = xr - LARG_BISEAU_FIL / S
    u = np.clip((px - xl_v) / np.maximum(xb - xl_v, 1), 0, 1)
    t = T_DOS - (T_DOS - T_BISEAU) * u
    v = np.clip((px - xb) / np.maximum(xr - xb, 1), 0, 1)
    t = np.where(px > xb, T_BISEAU - (T_BISEAU - T_FIL) * v, t)
    # sous l'épaulement droit : bloc pleine épaisseur (≥ 0,35 jusqu'au bord), qui rejoint le coin + biseau plus bas
    t_haut = T_DOS - (T_DOS - EP_EPAULE_D) * np.clip((px - xl_v) / np.maximum(xr - xl_v, 1), 0, 1)
    h = np.clip((py - (Y_COIN_D + 30)) / 70, 0, 1)
    return t_haut * (1 - h) + t * h


Y_COIN_D = TR["arete_epaule_d"][-1][1]

# ── Alvéole de l'œil, préparée sur l'image avant la triangulation (anneaux du maillage posés sur le vrai bord) ──
IC = np.array(RP["iris_c"], float)
IC[0] = float(elargit(IC[0]))
Rs = R_GLOBE + JEU
yd, xd = np.mgrid[int(IC[1] - 70) : int(IC[1] + 71), int(IC[0] - 70) : int(IC[0] + 71)].astype(float)
rd = np.hypot(xd - IC[0], yd - IC[1]) * S
td = epaisseur_coin(xd, yd)
t0 = float(epaisseur_coin(np.array([IC[0]]), np.array([IC[1]]))[0])


# Cette méthode permet de mesurer la pierre restante sous une alvéole de profondeur donnée (minimum sur le disque).
def reste_min(prof):
    ro = math.sqrt(Rs**2 - (Rs - prof) ** 2)
    coupe = np.maximum(prof - Rs + np.sqrt(np.clip(Rs**2 - rd**2, 0, None)), 0)
    ch = np.where(rd < ro + CHANF_L, CHANF_P * (1 - (rd - ro) / CHANF_L), 0)
    coupe = np.maximum(np.where(rd < Rs, coupe, 0), ch)
    return float((td - coupe)[rd < ro + CHANF_L].min()), ro


# la profondeur descend jusqu'à laisser FOND_MIN de pierre partout sous l'alvéole (côté fil, la lame est plus fine)
prof_creux = min(CREUX_MAX, t0 - FOND_MIN)
while reste_min(prof_creux)[0] < FOND_MIN and prof_creux > 0.08:
    prof_creux -= 0.002
r_ouv = reste_min(prof_creux)[1]

# ── 2. Contour et triangulation contrainte ──
c = max(measure.find_contours(np.pad(lame, 1).astype(float), 0.5), key=len) - 1  # (y, x)
c = measure.approximate_polygon(c, tolerance=1.4)[:-1]  # redresse l'escalier des bords en biais du raster


# Cette méthode permet de rééchantillonner un contour fermé avec un pas maximal (px) sans perdre ses coins.
def reechantillonne(pts, pas, ferme=True):
    out = []
    n = len(pts)
    for i in range(n if ferme else n - 1):
        a, b = pts[i], pts[(i + 1) % n]
        k = max(1, int(math.ceil(np.hypot(*(b - a)) / pas)))
        for j in range(k):
            out.append(a + (b - a) * j / k)
    if not ferme:
        out.append(pts[-1])
    return np.array(out)


contour = reechantillonne(c[:, ::-1], 8.0)  # (x, y)
if measure.points_in_poly([[0, 0]], contour).any():
    pass
# orientation antihoraire dans le repère (x, -y) : aire signée
aire = 0.5 * np.sum(contour[:, 0] * np.roll(contour[:, 1], -1) - np.roll(contour[:, 0], -1) * contour[:, 1])
if aire > 0:  # y vers le bas : aire > 0 = horaire à l'écran ; on veut antihoraire en (X, Z)
    contour = contour[::-1]
N = len(contour)
print("contour face avant :", N, "points")


# Cette méthode permet de garder les points d'une polyligne à l'intérieur de la face avant (marge en px).
def dans_face(pts, marge=3):
    pts = np.asarray(pts, float)
    ok = measure.points_in_poly(pts, contour)
    d = dist_poly(pts[:, 0], pts[:, 1], np.vstack([contour, contour[:1]]))
    return pts[ok & (d > marge)]


segments_int = []
sommets = [p for p in contour]
segs = [(i, (i + 1) % N) for i in range(N)]


# Cette méthode permet d'ajouter une polyligne intérieure (pli, rebord) comme contrainte de la triangulation.
def ajoute_ligne(pts, pas=6.0, ferme=False):
    pts = reechantillonne(np.asarray(pts, float), pas, ferme)
    pts = dans_face(pts)
    if len(pts) < 2:
        return
    i0 = len(sommets)
    sommets.extend(pts)
    n = len(pts)
    for i in range(n - 1 + (1 if ferme else 0)):
        a, b = i0 + i, i0 + (i + 1) % n
        if np.hypot(*(sommets[a] - sommets[b])) < 3 * pas:  # pas de segment par-dessus un trou de découpe
            segs.append((a, b))


# alvéole : cercles concentriques autour du centre de l'iris (bord net, sphère régulière)
for rr_st, n_ in ((r_ouv + CHANF_L, 40), (r_ouv, 40), (0.8 * r_ouv, 30), (0.55 * r_ouv, 20), (0.3 * r_ouv, 10)):
    a_ = np.linspace(0, 2 * math.pi, n_, endpoint=False)
    ajoute_ligne(IC + np.c_[np.cos(a_), np.sin(a_)] * rr_st / S, 4.0, ferme=True)
sommets.append(IC.copy())
_yb = np.arange(int(_coin[1]) + 4, RP["y_bot"] - 4, 6.0)
ajoute_ligne(np.c_[xr_rang[_yb.astype(int)] + 0.5 - LARG_BISEAU_FIL / S, _yb], 11.0)  # pli du biseau du fil
# pans plats du côté du dos : entre deux entailles, un pan de largeur et d'inclinaison propres (pli net)
_bornes = sorted([bg[0][1] + 4] + [e[0] for e in ENTAILLES_DOS] + [RP["y_bot"] - 30])
PANS = []
for ya, yb_ in zip(_bornes[:-1], _bornes[1:]):
    w0, w1 = rng.uniform(*PANS_DOS), rng.uniform(*PANS_DOS)
    PANS.append((ya, yb_, w0, w1, rng.uniform(*PANS_DOS_PROF)))
    ys_ = np.linspace(ya + 2, yb_ - 2, max(3, int((yb_ - ya) / 10)))
    ws_ = w0 + (w1 - w0) * (ys_ - ya) / max(yb_ - ya, 1)
    ajoute_ligne(np.c_[x_de_y(bg, ys_) + ws_ / S, ys_], 10.0)
# arête basse : de sous l'amande au bout
med = TR["arete_mediane"]
ajoute_ligne(med, 10.0)
# arêtes des chanfreins du haut (pointe gauche, haut de l'épaulement droit)
POINTE_G = TR["arete_epaule_g"][0]
JG = TR["jonction"][0]
PLI_CORNE = [POINTE_G, [JG[0] - LARG_CORNE / S, JG[1] + 30]]
ajoute_ligne(PLI_CORNE, 5.0)
cf = np.vstack([contour, contour[:1]])
# marches du bout cassé : deux paliers dont le bord est doublé (rampe de 1,5 px = marche franche)
bout = np.array(TR["pointe_cassee"])
paliers = []
for d0 in [m[0] / S for m in MARCHES]:
    xs = np.linspace(bout[:, 0].min() - 15, bout[:, 0].max() + 5, 24)
    base = np.interp(xs, bout[:, 0], bout[:, 1])
    bruit = np.cumsum(rng.normal(0, 1.6, len(xs)))
    bruit -= bruit.mean()
    ligne = np.c_[xs, base - d0 + bruit]
    paliers.append(ligne)
    ajoute_ligne(ligne, 8.0)
    ajoute_ligne(ligne + [0, -1.5], 8.0)

V = np.array(sommets)
tri = triangle.triangulate({"vertices": V, "segments": np.array(segs)}, "pq25a420")
TV, TF = tri["vertices"], tri["triangles"]
# garder les triangles dans la face (les trous des entailles ne sont pas déclarés)
cent = TV[TF].mean(axis=1)
TF = TF[measure.points_in_poly(cent, contour)]
print("face avant :", len(TV), "sommets,", len(TF), "triangles")
assert np.allclose(TV[:N], contour), "les points du contour doivent rester en tête"

# ── 3. Épaisseur de la face avant (studs, vers -Y) ──
px, py = TV[:, 0], TV[:, 1]
t = epaisseur_coin(px, py)
t_coin = t.copy()

# arête basse : bosse en tente le long du pli, croissante vers le bout
am_bas = TR["amande_ext_points"]["bas"][1]
y_bot = RP["y_bot"]
d_med = dist_poly(px, py, med) * S
monte = np.clip((py - am_bas) / (y_bot - am_bas), 0, 1)
y_med = np.array([q[1] for q in med])
dans_med = (py > y_med.min()) & (py < y_med.max() + 20)
t = t + np.where(dans_med, ARETE_HAUT * monte**0.7 * np.clip(1 - d_med / ARETE_DEMI, 0, 1), 0)

# chanfreins du haut : au-dessus des arêtes relevées, la face descend vers le bord supérieur (plan incliné)
yh = np.interp(px, [q[0] for q in PLI_CORNE] + [JG[0]], [q[1] for q in PLI_CORNE] + [JG[1] + 30],
               left=-1e9, right=-1e9)
hc = haut_col[np.clip(np.round(px).astype(int), 0, W - 1)] + FACE_SUP_PX
# (là où l'arête passe au-dessus du bord supérieur, pas de chanfrein : sinon marche brutale de 0 à 1)
f_ch = np.where(yh - hc > 3, np.clip((yh - py) / np.maximum(yh - hc, 1), 0, 1), 0)
t = t - np.where(px < JG[0], CHANF_POINTE, 0) * f_ch
# corne : la tranche du dos s'amincit vers la pointe (sinon une dalle sombre se lit au bord de la corne au 3/4)
_y_e1 = min(e[0] for e in ENTAILLES_DOS)
_vers_pointe = np.clip((_y_e1 - py) / max(_y_e1 - POINTE_G[1], 1), 0, 1)
_dl = (px - x_de_y(bg, py)) * S
t = t - 0.22 * _vers_pointe * np.clip(1 - _dl / 0.3, 0, 1)

# pans plats du côté du dos (sur la face) : enfoncement linéaire depuis le pli jusqu'au bord du dos
for ya, yb_, w0, w1, prof in PANS:
    dans = (py >= ya) & (py <= yb_)
    w = w0 + (w1 - w0) * (py - ya) / max(yb_ - ya, 1)
    dl = (px - x_de_y(bg, py)) * S
    t = t - np.where(dans & (dl < w), prof * (1 - np.clip(dl, 0, None) / w), 0)

# bout cassé en marches
for k, ligne in enumerate(paliers):
    sous = py > np.interp(px, ligne[:, 0], ligne[:, 1])
    t = t - np.where(sous, MARCHES[k][1], 0)
t = np.maximum(t, 0.03)

# dos plan à Y = B ; B tel que l'axe de la poignée tombe au milieu de l'épaisseur au haut de la lame
i_axe = np.argmin(np.hypot(px - XA, py - (YJ + 25)))
B = float(t_coin[i_axe]) / 2
Yf = B - t
# alvéole sphérique : centre devant la face, sur l'axe de l'iris ; surface = calotte arrière de la sphère R+jeu
r_px = np.hypot(px - IC[0], py - IC[1])
r_st = r_px * S
j_eye = int(np.argmin(r_px))
t_oeil = t0
y_face_oeil = float(Yf[j_eye])
cy = y_face_oeil + prof_creux - Rs  # centre de la sphère (et du globe)
# la calotte suit la pente locale de la face (coin de couperet) : bord exactement rond, à r_ouv
Ys = Yf + np.maximum(prof_creux - Rs + np.sqrt(np.clip(Rs**2 - r_st**2, 0, None)), 0)
chanf = Yf + CHANF_P * (1 - (r_st - r_ouv) / CHANF_L)
Yf = np.maximum(Yf, np.where(r_st < Rs, Ys, -9))
Yf = np.maximum(Yf, np.where(r_st < r_ouv + CHANF_L, chanf, -9))
X, Z = px2st(px, py)
dedans = r_st < r_ouv + CHANF_L
reste = (B - Yf)[dedans]
print(f"alvéole : épaisseur au centre {t_oeil:.3f}, profondeur {prof_creux:.3f}, ouverture Ø {2 * r_ouv:.3f} "
      f"(chanfrein compris Ø {2 * (r_ouv + CHANF_L):.3f})")
print("épaisseur restante sous la cuvette : min", round(float(reste.min()), 3), "stud")

# ── 4. Assemblage du solide de la lame : face avant, dos plan, flancs ──
nv = len(TV)
verts = [[float(a), float(b), float(c)] for a, b, c in zip(X, Yf, Z)]
cx_dos = contour[:, 0].copy()
for i in range(N):
    x_, y_ = contour[i]
    if x_ < XA:
        xl_ = float(x_de_y(bg, y_))
        for ey, hv, bv, remplit in ENTAILLES_DOS:
            if ey - hv - 1 <= y_ <= ey + bv + 1 and x_ > xl_ + 0.5:
                cx_dos[i] = x_ - remplit * (x_ - xl_)
cy_dos = contour[:, 1].copy()
_sil = np.interp(contour[:, 0], [JD[0], TR["arete_epaule_d"][-1][0]], [JD[1], TR["arete_epaule_d"][-1][1]])
_av_c = np.interp(contour[:, 0], [q[0] for q in AVANT_D], [q[1] for q in AVANT_D])
_haut_d = (contour[:, 0] > JD[0] + 3) & (contour[:, 0] < TR["arete_epaule_d"][-1][0] - 1) & (
    np.abs(contour[:, 1] - _av_c) < 3)
cy_dos[_haut_d] = np.minimum(cy_dos[_haut_d], _sil[_haut_d])
X_dos = (cx_dos - XA) * S
Z_dos = (YJ - cy_dos) * S
verts += [[float(a), B, float(c)] for a, c in zip(X_dos, Z_dos)]
faces = []
# face avant vue depuis -Y : l'orientation (X, Z) antihoraire donne une normale -Y si on inverse
for a, b, c_ in TF:
    faces.append([int(a), int(c_), int(b)])
# dos : triangulation du contour seul
dos = triangle.triangulate({"vertices": np.c_[cx_dos, cy_dos], "segments": np.array([(i, (i + 1) % N) for i in range(N)])}, "p")
for a, b, c_ in dos["triangles"]:
    faces.append([nv + int(a), nv + int(b), nv + int(c_)])
for i in range(N):
    j = (i + 1) % N
    faces.append([i, j, nv + j, nv + i])
lame_obj = {"verts": verts, "faces": faces}


# ── 5. Poignée, bague, bande en spirale, pommeau (pièces de révolution, axe Z) ──
# Cette méthode permet de construire une surface de révolution (anneaux de rayons) fermée en haut et en bas.
def revolution(anneaux, n=20, bruit=0.0, graine=0, fermer=True):
    g = np.random.default_rng(graine)
    vs, fs = [], []
    for z, r in anneaux:
        for k in range(n):
            a = 2 * math.pi * k / n
            rr_ = r * (1 + (g.normal(0, bruit) if bruit else 0))
            vs.append([rr_ * math.cos(a), rr_ * math.sin(a), z])
    m = len(anneaux)
    for i in range(m - 1):
        for k in range(n):
            a, b = i * n + k, i * n + (k + 1) % n
            fs.append([a, b, b + n, a + n])
    if fermer:
        vs.append([0, 0, anneaux[0][0]])
        vs.append([0, 0, anneaux[-1][0]])
        c0, c1 = len(vs) - 2, len(vs) - 1
        for k in range(n):
            fs.append([c0, (k + 1) % n, k])
            fs.append([c1, (m - 1) * n + k, (m - 1) * n + (k + 1) % n])
    return {"verts": vs, "faces": fs}


Z_POM = float(px2st(XA, RP["y_pom_fin"])[1])
Z_TOP = float(px2st(XA, RP["y_top"])[1])
# haut de la lame sur l'axe (bord des arêtes)
Z_LAME = float(px2st(XA, haut_col[int(round(XA))] + FACE_SUP_PX)[1])
R_POIGNEE = RP["w_poignee_px"] * S / 2
print("poignée : rayon", round(R_POIGNEE, 3), "haut de lame sur l'axe Z =", round(Z_LAME, 3), "pommeau", Z_POM, Z_TOP)

# âme de la poignée + soie dans la lame
R_AME = 0.148  # âme : avec les lanières (≈ 0,015), le diamètre extérieur fait 0,33 comme relevé
poignee = revolution([(Z_LAME - 0.25, R_AME), (Z_POM + 0.02, R_AME)], n=14)
# bague de jonction, sobre (les veines viendront dessus)
bague = revolution([(Z_LAME - 0.01, 0.17), (Z_LAME + 0.015, 0.2), (Z_LAME + 0.075, 0.2), (Z_LAME + 0.1, 0.165)],
                   n=20, bruit=0.03, graine=3)


# Cette méthode permet de construire une lanière de cuir plate (ruban épais) qui suit une hélice z(θ) autour de l'âme,
# avec une largeur et un rayon qui varient le long du ruban (chevauchements, irrégularités).
def laniere(thetas, z_de, r_de, larg_de, ep=0.012, inclin=0.006):
    vs, fs = [], []
    for th in thetas:
        z, r, w = z_de(th), r_de(th), larg_de(th)
        c, s_ = math.cos(th), math.sin(th)
        # bord bas posé sur le tour précédent (un peu plus haut en rayon), bord haut sur l'âme
        for zz, rr in ((z - w / 2, r + inclin), (z + w / 2, r), (z + w / 2, r + ep), (z - w / 2, r + inclin + ep)):
            vs.append([rr * c, rr * s_, zz])
    n = len(thetas)
    for i in range(n - 1):
        a, b = 4 * i, 4 * (i + 1)
        fs += [[a + 3, a + 2, b + 2, b + 3],  # dessus (extérieur)
               [a + 0, b + 0, b + 1, a + 1],  # dessous
               [a + 1, b + 1, b + 2, a + 2],  # tranche haute
               [a + 0, a + 3, b + 3, b + 0]]  # tranche basse
    fs += [[0, 1, 2, 3], [4 * (n - 1) + 3, 4 * (n - 1) + 2, 4 * (n - 1) + 1, 4 * (n - 1)]]
    return {"verts": vs, "faces": fs}


# Cette méthode permet d'enrouler la bande de la poignée : une lanière principale à pas irrégulier (chevauchements et
# jours), et au milieu deux tours croisés par-dessus (le X de l'image).
def bande(z0, z1, r0, larg=0.10):
    g = np.random.default_rng(11)
    pas_ = lambda th: 0.094 + 0.016 * math.sin(0.9 * th + 0.4) + 0.009 * math.sin(2.3 * th)  # noqa: E731
    thetas, zs = [0.0], [z0 + larg / 2]
    while zs[-1] < z1 - larg / 2:
        d = 2 * math.pi / 22
        zs.append(zs[-1] + pas_(thetas[-1]) * d / (2 * math.pi))
        thetas.append(thetas[-1] + d)
    zs_a = np.array(zs)
    th_a = np.array(thetas)
    bruit_l = g.normal(0, 0.006, len(th_a))
    p1 = laniere(th_a, lambda th: float(np.interp(th, th_a, zs_a)),
                 lambda th: r0 + 0.002 * math.sin(3 * th), lambda th: larg + float(np.interp(th, th_a, bruit_l)))
    # tours croisés : sens inverse, posés par-dessus, au milieu de la poignée
    zc0, zc1 = z0 + 0.38 * (z1 - z0), z0 + 0.62 * (z1 - z0)
    th_c = np.linspace(0, 2 * 2 * math.pi, 44)
    p2 = laniere(th_c, lambda th: zc1 - (zc1 - zc0) * th / (4 * math.pi), lambda th: r0 + 0.014,
                 lambda th: larg * 0.95)
    o = len(p1["verts"])
    return {"verts": p1["verts"] + p2["verts"], "faces": p1["faces"] + [[i + o for i in f] for f in p2["faces"]]}


bande_obj = bande(Z_LAME + 0.1, Z_POM, R_AME)
# pommeau : col, collerette, boule irrégulière (pierre), profil relevé sur l'image (0,55 × 0,48)
hp = Z_TOP - Z_POM
# profil relevé sur le recadrage : col bas, collerette, boule large au-dessus et sommet presque plat
prof_pom = [(0.0, 0.16), (0.03, 0.17), (0.045, 0.2), (0.085, 0.2), (0.105, 0.165), (0.17, 0.17), (0.23, 0.2),
            (0.29, 0.232), (0.35, 0.242), (0.41, 0.24), (0.46, 0.225), (0.5, 0.2), (0.525, 0.16), (0.54, 0.09),
            (hp, 0.0)]
prof_pom = [(z, r) for z, r in prof_pom[:-1]]
pom = revolution([(Z_POM + z, r) for z, r in prof_pom], n=26, bruit=0.025, graine=5)
# boule : bosses de pierre taillée (facettes larges) en plus du bruit
for vtx in pom["verts"]:
    if vtx[2] > Z_POM + 0.2 and (vtx[0] or vtx[1]):
        a = math.atan2(vtx[1], vtx[0])
        f = 1 + 0.06 * math.cos(3 * a + 0.7) + 0.04 * math.cos(5 * a + 2.1) * math.sin(9 * (vtx[2] - Z_POM))
        vtx[0] *= f
        vtx[1] *= f
pom["verts"][-1][2] = Z_TOP
gp = np.random.default_rng(21)
zc_boule = Z_POM + 0.34
for _ in range(5):
    nz = gp.uniform(0.0, 0.9)
    a = gp.uniform(0, 2 * math.pi)
    nn = np.array([math.cos(a) * math.sqrt(1 - nz * nz), math.sin(a) * math.sqrt(1 - nz * nz), nz])
    dcoupe = gp.uniform(0.17, 0.215)
    for vtx in pom["verts"]:
        q = np.array(vtx) - [0, 0, zc_boule]
        if q[2] > -0.1 and q @ nn > dcoupe:
            q -= nn * (q @ nn - dcoupe)
            vtx[:] = list(q + [0, 0, zc_boule])
# cavités (orbites et creux sombres de l'image) et arêtes saillantes entre elles, sur la boule
CAVITES = [(-118, 0.4, 0.09, 0.085), (-62, 0.4, 0.09, 0.085), (-90, 0.15, 0.06, 0.05), (40, 0.35, 0.085, 0.07),
           (150, 0.3, 0.085, 0.07), (-90, 0.68, 0.08, 0.05), (90, 0.6, 0.08, 0.05)]
ARETES = [-90, 15, 95, 200]
for vtx in pom["verts"]:
    q = np.array(vtx) - [0, 0, zc_boule]
    rq = np.linalg.norm(q)
    if rq < 1e-6 or vtx[2] < Z_POM + 0.15:
        continue
    u_ = q / rq
    enf = 0.0
    for az, el, rc, pc in CAVITES:
        a_, e_ = math.radians(az), math.asin(max(-1, min(1, el)))
        cdir = np.array([math.cos(a_) * math.cos(e_), math.sin(a_) * math.cos(e_), math.sin(e_)])
        dang = math.acos(max(-1, min(1, float(u_ @ cdir)))) * rq
        if dang < rc:
            enf = max(enf, pc * (1 - (dang / rc) ** 2))
    az_v = math.degrees(math.atan2(u_[1], u_[0]))
    rel = 0.0
    for az in ARETES:
        dd = abs((az_v - az + 180) % 360 - 180)
        if dd < 9:
            rel = max(rel, 0.018 * (1 - dd / 9))
    k_ = (rq - enf + rel) / rq
    vtx[:] = list(q * k_ + [0, 0, zc_boule])

# ── 6. Repères (empties) ──
ic = RP["iris_c"]
oX, oZ = px2st(ic[0], ic[1])
y_fond = float(Yf[j_eye])  # fond de l'alvéole au centre
oeil_c = [float(oX), cy, float(oZ)]
# pointe : milieu du bout cassé, à mi-épaisseur
bx, bz = px2st(bout[:, 0].mean(), bout[:, 1].mean())
j_b = np.argmin(np.hypot(px - bout[:, 0].mean(), py - bout[:, 1].mean() + 8))
pointe = [float(bx), float((B + Yf[j_b]) / 2), float(bz)]
# mains sur la bande visible (au-dessus des racines, Z > fin visible de la bande)
Z_FIN_BANDE = float(px2st(XA, RP["y_fin_bande"])[1])
z_basse = Z_FIN_BANDE + 0.25
z_haute = Z_POM - 0.25
empties = {
    "OeilCentre": {"loc": oeil_c, "rot": [90, 0, 0]},  # Z local = -Y (sort de la face de l'œil)
    "PriseHaute": {"loc": [0, 0, z_haute], "rot": [0, 0, 0]},
    "PriseBasse": {"loc": [0, 0, z_basse], "rot": [0, 0, 0]},
    "Pointe": {"loc": pointe, "rot": [180, 0, 0]},  # Z local vers le bas (direction de la lame)
}
out = {
    "objets": {"Lame": lame_obj, "Poignee": {"parts": [poignee, bague]}, "Bande": bande_obj, "Pommeau": pom},
    "empties": empties,
    "globe": {"centre": oeil_c, "rayon": R_GLOBE},
    "camera_face": {"x_axe_px": XA, "y_jonction_px": YJ, "s": S, "W": W, "H": H},
    "info": {"KX": KX, "B_dos": B, "Z_lame_axe": Z_LAME, "Z_pom": Z_POM, "Z_top": Z_TOP, "y_fond_cuvette": y_fond,
             "saillie_globe_devant_face": float(y_face_oeil - (cy - R_GLOBE)), "alveole_profondeur": prof_creux,
             "alveole_ouverture": 2 * r_ouv, "alveole_ouverture_chanfrein": 2 * (r_ouv + CHANF_L)},
}
(ICI / "forme_mesh.json").write_text(json.dumps(out), encoding="utf-8")


# Cette méthode permet de compter les triangles d'une liste de faces (quads = 2, n-gones = n-2).
def ntri(o):
    return sum(len(f) - 2 for f in o["faces"])


comptes = {"Lame": ntri(lame_obj), "Poignee": ntri(poignee) + ntri(bague), "Bande": ntri(bande_obj),
           "Pommeau": ntri(pom)}
print("triangles :", comptes, "total", sum(comptes.values()))
print("info :", out["info"])
print("empties :", empties)

if __import__("os").environ.get("MIASMA_DEBUG"):
    from PIL import Image, ImageDraw

    k = 3
    x0, y0 = 240, 220
    im = Image.new("RGB", (420 * k, 220 * k), (20, 20, 20))
    d = ImageDraw.Draw(im)
    for f in TF:
        pts = [((TV[i, 0] - x0) * k, (TV[i, 1] - y0) * k) for i in f]
        c = float(np.mean(t[f]))
        g_ = int(np.clip(c / 0.45 * 255, 0, 255))
        d.polygon(pts, fill=(g_, 80, 255 - g_), outline=(255, 255, 255))
    im.save(ICI / "controle" / "debug_alveole.png")
