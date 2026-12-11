# Manche (#694), bandage, arrêt A bis : une bande épaisse enroulée à la main à la place des anneaux réguliers. Base :
# l'arme validée (jonction J12 + cassures R2B). Le bas du bandage actuel (sous Z 0,40), qui porte les veines de la
# jonction, est gardé tel quel ; au-dessus, la bande est refaite :
# - une lanière principale : un tour de départ à plat, puis cinq tours qui montent surtout sur la face (biais raide
#   devant, presque à plat au dos), pas et raideur propres à chaque tour, largeur et bords irréguliers ;
# - chaque lanière repose sur l'âme plus l'épaisseur exacte des tours déjà posés dessous (empilement vrai, tranche
#   franche à chaque recouvrement) ;
# - deux lanières de croisement en sens inverse (une sous PriseBasse, une au-dessus de PriseHaute) : deux X sur la face ;
# - un bout libre sous le pommeau ;
# - A : toile, franges et fils qui dépassent, accrocs, bande froncée ; B : cuir épais, entailles en V et déchirures,
#   une vrille, bout coupé en biais (même tracé).
#   blender -b --factory-startup --python bandage_blender.py -- <dossier> <A|B>
#   → bandage/<V>/miasma_jonction.blend, bandage/<V>/mesures.json
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector


ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, VAR = Path(ARGS[0]), ARGS[1]
SORTIE = ICI / "bandage" / VAR
SORTIE.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(ICI / "cassures" / "R2B" / "miasma_jonction.blend"))
sc = bpy.context.scene
FORME = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
Z_PB = FORME["empties"]["PriseBasse"]["loc"][2]
Z_PH = FORME["empties"]["PriseHaute"]["loc"][2]
R_AME = 0.148  # rayon de l'âme (poignée)
Z_GARDE = 0.40  # bas du bandage actuel gardé (les veines de la jonction y reposent, jusqu'à Z 0,34)
Z_HAUT = 1.425  # haut du bandage (pommeau à 1,428)
PARAM = {"A": {"t": 0.013, "bord": "toile"}, "B": {"t": 0.0145, "bord": "cuir"}}[VAR]
T, W = PARAM["t"], 0.22
TOILE = PARAM["bord"] == "toile"

# ── coin haut gauche de la lame : les deux minuscules facettes entre les pans de la cassure ──
lame = sc.objects["Lame"]
bm = bmesh.new()
bm.from_mesh(lame.data)
coin = Vector((-1.21, 0.0, 0.58))
pres = [e for e in bm.edges if (Vector(((e.verts[0].co + e.verts[1].co) / 2).to_tuple()) - coin).length < 0.25]
bmesh.ops.dissolve_degenerate(bm, edges=pres, dist=0.004)
nm_lame = sum(1 for e in bm.edges if not e.is_manifold)
if nm_lame == 0:
    bm.to_mesh(lame.data)
bm.free()

# ── bande actuelle : âme et carte de hauteur du bas gardé ──
bande = sc.objects["Bande"]
mw = bande.matrix_world
assert mw == mw.Identity(4)
NT, DZ = 720, 0.004
TH = np.linspace(-math.pi, math.pi, NT, endpoint=False)
ZG = np.arange(0.0, 1.50, DZ)
H = np.full((len(ZG), NT), R_AME)


# Cette méthode permet d'indexer la carte de hauteur (angle, hauteur) en cases (périodique en angle).
def case(th, z):
    i = np.round((np.asarray(th) + math.pi) / (2 * math.pi) * NT).astype(int) % NT
    j = np.clip(np.round(np.asarray(z) / DZ).astype(int), 0, len(ZG) - 1)
    return j, i


bm = bmesh.new()
bm.from_mesh(bande.data)
bm.faces.ensure_lookup_table()
suppr = [f for f in bm.faces if f.calc_center_median().z >= Z_GARDE]
for f in bm.faces:
    if f in suppr:
        continue
    for v in f.verts:  # rayon du bas gardé, posé dans la carte (pour que le premier tour repose dessus)
        th = math.atan2(v.co.x, -v.co.y)
        r = math.hypot(v.co.x, v.co.y)
        for dz in (-0.006, -0.003, 0.0, 0.003, 0.006):
            j, i = case(th, v.co.z + dz)
            for di in (-2, -1, 0, 1, 2):
                H[j, (i + di) % NT] = max(H[j, (i + di) % NT], r)
bmesh.ops.delete(bm, geom=suppr, context="FACES")
bm.to_mesh(bande.data)
bm.free()
tri_garde = sum(len(p.vertices) - 2 for p in bande.data.polygons)


# Cette méthode permet de lire le rayon de l'âme ou du bas gardé aux points (angle, hauteur), lissé sur un voisinage.
def lire(th, z):
    j, i = case(th, z)
    acc = np.zeros(np.shape(j), float)
    for dj in (-1, 0, 1):
        for di in (-2, -1, 0, 1, 2):
            acc = np.maximum(acc, H[np.clip(j + dj, 0, len(ZG) - 1), (i + di) % NT])
    return acc


RU = 0.158  # rayon de déroulé (s = RU θ)
POSES = []  # lanières posées, dans l'ordre de pose


# Cette méthode permet de compter l'épaisseur des lanières posées qui couvrent un point (θ, z) : chaque passage ajoute
# son épaisseur, avec une rampe courte au bord ; filtre(P, s_passage) dit si un passage compte.
def couches(th, z, filtre, liste=None):
    tot = 0.0
    for P in POSES if liste is None else liste:
        thu = P["th"]
        for kk in range(-8, 9):
            t = th + 2 * math.pi * kk
            if t < thu[0] or t > thu[-1]:
                continue
            if not filtre(P, float(np.interp(t, thu, P["s"]))):
                continue
            nz = max(float(np.interp(t, thu, P["nz"])), 0.3)
            d = float(np.interp(t, thu, P["w"])) / (2 * nz) - abs(z - float(np.interp(t, thu, P["zc"])))
            c = min(max((d + 0.003) / 0.006, 0.0), 1.0)
            tot += P["t"] * c * c * (3 - 2 * c)
    return tot


# Cette méthode permet de lisser un passage de 0 à 1 (smoothstep borné).
def lisse(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de construire la ligne médiane d'une lanière tour par tour : chaque tour monte de son pas, une
# part a régulièrement et le reste dans une fenêtre raide centrée en fc (fraction du tour) ; ondulation propre au tour.
def mediane(th0, z0, tours, sens=1, n_par_tour=24):
    th, z = [], []
    n = int(len(tours) * n_par_tour)
    for k in range(n + 1):
        u = k / n_par_tour
        i = min(int(u), len(tours) - 1)
        f = u - i
        p, a, fc, (amp, ph) = tours[i]
        g = a * f + (1 - a) * lisse((f - fc + 0.2) / 0.4)
        zz = z0 + sum(t_[0] for t_ in tours[:i]) + p * g + amp * math.sin(2 * math.pi * f * 2 + ph) * math.sin(math.pi * f)
        th.append(th0 + sens * 2 * math.pi * u)
        z.append(zz)
    return np.array(th), np.array(z)


# Cette méthode permet de donner l'abscisse curviligne le long d'une ligne médiane (θ, z).
def abscisse(th, z):
    return np.r_[0, np.cumsum(np.hypot(np.diff(th) * RU, np.diff(z)))]


# Cette méthode permet de trouver l'abscisse où une ligne médiane passe au plus près d'un angle donné, dans une plage
# de hauteur (pour placer à la main une vrille ou un accroc à un endroit visible).
def s_ou(th, z, th_cible, z_min, z_max):
    s = abscisse(th, z)
    ok = (z > z_min) & (z < z_max)
    dth = np.abs((th - th_cible + math.pi) % (2 * math.pi) - math.pi)
    dth[~ok] = 9
    return float(s[int(np.argmin(dth))])


# Cette méthode permet de donner le retrait du bord d'une lanière à l'abscisse s (accrocs de la toile, entailles et
# déchirures du cuir), côté cote (−1 bas, +1 haut).
def bord(s, cote, L):
    d = 0.0
    for s0, cote0, prof, demi in L["entailles"]:
        if cote0 == cote and abs(s - s0) < demi:
            d = max(d, prof * (1 - abs(s - s0) / demi))
    return d


cols = []  # (sommets, faces) par pièce


# Cette méthode permet de poser une lanière (ligne médiane (θ, z), largeur w(s), centre décalé c(s) : bords non
# parallèles) : dessus à 4 points en travers, dessous, deux tranches, deux bouts ; elle repose sur l'âme plus les
# couches déjà posées dessous. L : réglages de la pièce (graine, entailles, plis, vrille, soulèvement, coupe en biais).
def laniere(th, z, L):
    if th[-1] < th[0]:  # sens inverse : même courbe, parcourue dans l'autre sens (θ croissant, normales cohérentes)
        th, z = th[::-1].copy(), z[::-1].copy()
    g = L["graine"]
    s = abscisse(th, z)
    n = len(th)
    ds = np.gradient(th * RU)
    dz = np.gradient(z)
    tg = np.c_[ds, dz] / np.hypot(ds, dz)[:, None]
    nrm = np.c_[-tg[:, 1], tg[:, 0]]  # en travers (s, z), vers le haut
    nrm[nrm[:, 1] < 0] *= -1
    w = L["w0"] * (1 + 0.11 * np.sin(2 * math.pi * s / 0.53 + g) + 0.07 * np.sin(2 * math.pi * s / 0.21 + 2 * g))
    c = 0.009 * np.sin(2 * math.pi * s / 0.29 + 3 * g)  # le centre ondule : les deux bords ne sont pas parallèles
    vr = np.zeros(n)
    if L.get("vrille") is not None:  # vrille : la lanière se tord sur elle-même (étroite, doublée, pli en biais)
        vr = np.exp(-((s - L["vrille"]) / 0.035) ** 2)
        w = w * (1 - 0.6 * vr)
    lev = np.array([L["soulev"](x) for x in s]) if L.get("soulev") else np.zeros(n)
    zc = z + c * nrm[:, 1]
    L.update(th=th, zc=zc, w=w, s=s, nz=nrm[:, 1], t=T * L.get("t_fac", 1.0))
    us = np.array([-1.0, -0.3, 0.3, 1.0])
    top = np.zeros((n, len(us), 3))
    bas = np.zeros((n, 2, 3))
    ep = L["t"]
    biais = L.get("biais", 0.0)
    for k in range(n):
        for m, u in enumerate(us):
            ret = bord(s[k], -1 if u < 0 else 1, L) if abs(u) == 1 else 0.0
            off = c[k] + u * (w[k] / 2 - ret)
            sk = (biais * u) if k == n - 1 else 0.0  # bout coupé en biais
            th_ = th[k] + (nrm[k, 0] * off + tg[k, 0] * sk) / RU
            z_ = max(z[k] + nrm[k, 1] * off + tg[k, 1] * sk, 0.366)  # rien sous Z 0,366 (veines de J12)
            sous = couches(th_, z_, lambda P, sp: P is not L or sp < s[k] - 0.45, POSES + [L])
            under = float(lire(th_, z_)) + 0.0003 + sous
            pli = sum(L["pli_h"] * math.exp(-((s[k] - p_) / L["pli_l"]) ** 2) for p_ in L["plis"])
            pli += ep * 0.9 * vr[k] * (1 - 0.5 * u)  # vrille : épaisseur doublée, plus forte d'un côté (pli en biais)
            r = under + ep + (pli + 0.0015) * (1 - u * u) * (1 if abs(u) < 1 else 0) + lev[k]
            if abs(u) == 1:
                r = under + ep + lev[k] + ep * 0.9 * vr[k] * (1 - 0.5 * u)
            top[k, m] = (r * math.sin(th_), -r * math.cos(th_), z_)
            if abs(u) == 1:
                rb = under + lev[k]
                bas[k, 0 if u < 0 else 1] = (rb * math.sin(th_), -rb * math.cos(th_), z_)
    POSES.append(L)
    L["top"], L["nrm"], L["tg"] = top, nrm, tg
    V = list(top.reshape(-1, 3)) + list(bas.reshape(-1, 3))
    nu = len(us)
    it = lambda k, m: k * nu + m
    ib = lambda k, c_: n * nu + k * 2 + c_
    F = []
    for k in range(n - 1):
        for m in range(nu - 1):
            F.append((it(k, m), it(k + 1, m), it(k + 1, m + 1), it(k, m + 1)))
        F.append((ib(k, 0), ib(k, 1), ib(k + 1, 1), ib(k + 1, 0)))  # dessous
        F.append((it(k, 0), ib(k, 0), ib(k + 1, 0), it(k + 1, 0)))  # tranche basse
        F.append((it(k, nu - 1), it(k + 1, nu - 1), ib(k + 1, 1), ib(k, 1)))  # tranche haute
    for k, sg in ((0, 1), (n - 1, -1)):  # bouts
        ring = [it(k, m) for m in range(nu)] + [ib(k, 1), ib(k, 0)]
        F.append(tuple(ring if sg < 0 else ring[::-1]))
    cols.append((np.array(V), F))
    return L


# Cette méthode permet de poser les franges de la toile sur les bords visibles d'une lanière : fils courts (0,010 à
# 0,020) qui sortent de la tranche et se couchent sur ce qui est dessous ; un bord recouvert par une pièce posée après
# n'en reçoit pas. sections : plages (s début, s fin) effilochées ; pas : écart entre fils.
def franges(L, sections, pas=0.018):
    top, nrm, tg, s = L["top"], L["nrm"], L["tg"], L["s"]
    n = len(s)
    nb = 0
    for s_a, s_b in sections:
        for j, sf in enumerate(np.arange(s_a, min(s_b, s[-1] - 0.01), pas)):
            k = int(np.searchsorted(s, sf)) - 1
            k = min(max(k, 0), n - 2)
            a = (sf - s[k]) / (s[k + 1] - s[k])
            for cote, m in ((-1, 0), (1, top.shape[1] - 1)):
                if (j + (cote > 0)) % 2:  # un fil sur deux de chaque côté, en quinconce
                    continue
                p = (1 - a) * top[k, m] + a * top[k + 1, m]
                th_e, z_e, r_e = math.atan2(p[0], -p[1]), p[2], math.hypot(p[0], p[1])
                ordre = POSES.index(L)
                cache = couches(th_e, z_e - cote * 0.003,
                                lambda P, sp: (P is L and sp > sf + 0.45) or POSES.index(P) > ordre)
                if cache > 0.5 * T:
                    continue
                lg = 0.010 + 0.010 * (0.5 + 0.5 * math.sin(sf * 311 + L["graine"] * 7 + cote))
                ang = 0.45 * math.sin(sf * 173 + 3 * cote + L["graine"])  # fils pas tous perpendiculaires au bord
                dn = cote * np.array(nrm[k]) * math.cos(ang) + np.array(tg[k]) * math.sin(ang)
                th_t = th_e + dn[0] * lg / RU
                z_t = max(z_e + dn[1] * lg, 0.366)
                r_t = float(lire(th_t, z_t)) + couches(th_t, z_t, lambda P, sp: True) + 0.0015
                r_t = min(r_t, r_e)
                lw = 0.0035
                pts = []
                for rr in (r_e - 0.3 * L["t"], r_e - 0.3 * L["t"] - 0.0025):
                    for d_ in (-lw, lw):
                        th_r = th_e + tg[k, 0] * d_ / RU
                        z_r = z_e + tg[k, 1] * d_
                        pts.append((rr * math.sin(th_r), -rr * math.cos(th_r), z_r))
                    rt_ = r_t if len(pts) == 2 else r_t - 0.0012
                    pts.append((rt_ * math.sin(th_t), -rt_ * math.cos(th_t), z_t))
                # 0,1 racine dessus, 2 pointe dessus, 3,4 racine dessous, 5 pointe dessous
                F = [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
                cols.append((np.array(pts), F))
                nb += 1
    return nb


# ── tracé posé à la main ──
# lanière principale : départ au dos (θ = π), un tour à plat (que le tour suivant recouvre presque entièrement), puis
# cinq tours ; chaque tour monte surtout dans une fenêtre raide sur la face (fc ≈ 0,5 = devant) : (pas, part régulière,
# centre de la fenêtre, (ondulation, phase))
TOURS = [(0.03, 1.0, 0.5, (0.004, 0.3)),
         (0.17, 0.20, 0.50, (0.008, 2.1)),
         (0.12, 0.35, 0.45, (0.006, 4.0)),
         (0.16, 0.15, 0.55, (0.010, 1.2)),
         (0.15, 0.30, 0.48, (0.007, 3.3)),
         (0.16, 0.25, 0.52, (0.006, 5.1))]
Z0 = 0.366 + 0.115
th_m, z_m = mediane(math.pi, Z0, TOURS, 1, 24)
z_m = np.minimum(z_m, Z_HAUT - W / 2 - 0.006)
if TOILE:
    PLIS_M = list(np.arange(0.12, abscisse(th_m, z_m)[-1], 0.19))  # toile froncée : crêtes serrées et nombreuses
    pli_h, pli_l = 0.0022, 0.010
else:
    PLIS_M = [0.62, 2.4, 4.3]
    pli_h, pli_l = 0.0015, 0.014
ent_m = []
if TOILE:  # deux accrocs : bord bas arraché, un de face dans la prise, un au dos
    ent_m = [(s_ou(th_m, z_m, 0.0, 0.8, 1.0), -1, 0.035, 0.03), (s_ou(th_m, z_m, math.pi, 0.95, 1.15), -1, 0.03, 0.025)]
else:  # cuir : entailles en V et petites déchirures (étroites, profondes)
    ent_m = [(s_ou(th_m, z_m, 0.4, 0.7, 0.9), -1, 0.018, 0.02), (s_ou(th_m, z_m, -0.9, 0.9, 1.1), -1, 0.016, 0.018),
             (s_ou(th_m, z_m, 2.4, 0.6, 0.8), -1, 0.02, 0.02), (s_ou(th_m, z_m, -2.0, 1.0, 1.2), -1, 0.03, 0.009),
             (s_ou(th_m, z_m, 1.2, 0.85, 1.05), -1, 0.028, 0.008), (s_ou(th_m, z_m, 0.0, 1.2, 1.32), 1, 0.018, 0.02)]
MAIN = laniere(th_m, z_m, {"graine": 0, "w0": W, "entailles": ent_m, "plis": PLIS_M, "pli_h": pli_h, "pli_l": pli_l,
                           "vrille": None})
# croisements : deux lanières plus étroites enroulées en sens inverse sur un tour, raides sur la face → deux X
CR_BAS = laniere(*mediane(math.pi, 0.42, [(0.17, 0.0, 0.5, (0.003, 1.0))], -1, 24),
                 {"graine": 1, "w0": 0.09, "t_fac": 0.8, "entailles": [], "plis": [], "pli_h": 0, "pli_l": 0.01})
CR_HAUT = laniere(*mediane(math.pi, Z_PH + 0.059, [(0.13, 0.0, 0.5, (0.003, 2.0))], -1, 24),
                  {"graine": 3, "w0": 0.08, "t_fac": 0.8, "entailles": [], "plis": [], "pli_h": 0, "pli_l": 0.01})
# bout libre : la fin de la lanière ressort au-dessus du dernier tour, couchée en biais vers le bas, et se décolle
th_b = th_m[-1] + np.linspace(0.10, 1.25, 14)
z_b = np.minimum(z_m[-1], Z_HAUT - 0.09) - np.linspace(0, 0.08, 14)
z_b = np.maximum(z_b, Z_PH + 0.075)
BOUT = laniere(th_b, z_b, {"graine": 2, "w0": 0.13, "entailles": [], "plis": [], "pli_h": 0, "pli_l": 0.01,
                           "soulev": lambda s: 0.016 * (s / 0.19) ** 2, "biais": 0.0 if TOILE else 0.05,
                           "vrille": None if TOILE else 0.10})  # cuir : le bout pendant vrille une fois
n_franges = 0
if TOILE:
    sm = MAIN["s"][-1]
    n_franges += franges(MAIN, [(0.3, 0.75), (1.4, 1.9), (2.5, 2.9), (3.5, 3.9), (4.5, 5.0), (5.6, sm)])
    n_franges += franges(CR_BAS, [(0.1, 0.5)])
    n_franges += franges(CR_HAUT, [(0.4, 0.8)])
    n_franges += franges(BOUT, [(0.0, BOUT["s"][-1])], pas=0.012)

# ── objet Bande : bas gardé + pièces ──
bm = bmesh.new()
bm.from_mesh(bande.data)
for V_, F_ in cols:
    vs = [bm.verts.new(tuple(map(float, p))) for p in V_]
    for f in F_:
        try:
            bm.faces.new([vs[i] for i in f])
        except ValueError:
            pass
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
# arêtes vives entre dessus et tranche (> 40°) : sans elles, le lissage des normales trace des traits clairs
for e in bm.edges:
    if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(40):
        e.smooth = False
bm.to_mesh(bande.data)
bm.free()
for p in bande.data.polygons:
    p.use_smooth = True
tri = sum(len(p.vertices) - 2 for p in bande.data.polygons)

# ── mesures ──
pts = np.concatenate([V_ for V_, _ in cols])
rr = np.hypot(pts[:, 0], pts[:, 1])
prise = (pts[:, 2] > Z_PB) & (pts[:, 2] < Z_PH)


# Cette méthode permet de donner les angles locaux (°) d'une ligne médiane par rapport à l'horizontale.
def angles(L):
    return np.degrees(np.arctan2(np.abs(np.diff(L["zc"])), np.abs(np.diff(L["th"])) * RU))


ang_m = angles(MAIN)
face = np.cos(0.5 * (MAIN["th"][1:] + MAIN["th"][:-1])) > 0.5  # θ proche de 0 : face
par_tour = [round(math.degrees(math.atan2(t_[0], 2 * math.pi * RU)), 1) for t_ in TOURS]
ws = np.concatenate([L["w"] for L in POSES])
info = {"variante": VAR, "tours_lanière_principale": f"1 à plat + {len(TOURS) - 1}",
        "pas_par_tour": [t_[0] for t_ in TOURS], "angle_moyen_par_tour_deg": par_tour,
        "angle_local_min_max_deg": [round(float(ang_m.min()), 1), round(float(ang_m.max()), 1)],
        "angle_face_max_par_tour_deg": [round(float(ang_m[(np.arange(len(ang_m)) // 24 == i) & face].max()), 1)
                                        for i in range(len(TOURS))],
        "croisements_en_X": 2, "largeur_min_max": [round(float(ws.min()), 3), round(float(ws.max()), 3)],
        "largeur_principale_min_max": [round(float(MAIN["w"].min()), 3), round(float(MAIN["w"].max()), 3)],
        "diametre_manche": 2 * 0.168, "epaisseur": T,
        "relief_max_zone_prise_sur_ame": round(float(rr[prise].max() - R_AME), 4),
        "z_min_nouvelles_pieces": round(float(pts[:, 2].min()), 3), "z_max": round(float(pts[:, 2].max()), 3),
        "franges": n_franges, "triangles_bande": tri, "triangles_bas_garde": tri_garde,
        "lame_coin_aretes_non_manifold": nm_lame}
(SORTIE / "mesures.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(SORTIE / "miasma_jonction.blend"))
print("BANDAGE", json.dumps(info, ensure_ascii=False))
