# Manche (#694), bandage, arrêt B : lanière de cuir épaisse enroulée à la main à la place des anneaux réguliers. Base :
# l'arme validée (jonction J12 + cassures R2B). Le bas du bandage actuel (sous Z 0,40), qui porte les veines de la
# jonction, est gardé tel quel ; au-dessus, la bande est refaite :
# - une lanière principale : un tour de départ presque à plat (bord bas irrégulier, une entaille), puis des montées
#   raides réparties tout autour du manche (face, dos, côtés, d'un tour à l'autre), presque à plat entre deux ;
#   largeur et bords irréguliers ;
# - chaque lanière repose sur l'âme plus l'épaisseur exacte des tours déjà posés dessous (tranche franche) ;
# - deux lanières de croisement en sens inverse (sous PriseBasse, au-dessus de PriseHaute) : deux X sur la face ;
#   tassées sur ce qui est dessous et effilées aux bouts, elles ne dépassent pas du contour du manche ;
# - un bout libre sous le pommeau, qui vrille une fois et finit coupé en biais ;
# - cuir : bords nets, entailles en V et petites déchirures.
# Attributs pour la matière : « tranche » (faces de tranche et de bout = 1), « pli » (crêtes de tension, 0 à 1).
#   blender -b --factory-startup --python bandage_blender.py -- <dossier> B
#   → bandage/B/miasma_jonction.blend, bandage/B/mesures.json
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
Z_BAS = 0.366  # rien de neuf sous cette hauteur (veines de J12)
T, W = 0.0145, 0.22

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
            tot += float(np.interp(t, thu, P["ep"])) * c * c * (3 - 2 * c)
    return tot


# Cette méthode permet de lisser un passage de 0 à 1 (smoothstep borné).
def lisse(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de construire la ligne médiane de la lanière principale en hélice franche : un ancrage de
# f_ancre tour qui monte de « plat », puis une montée continue dont l'angle (°) varie lentement selon angle_f(f) (f en
# tours depuis le départ) jusqu'à la hauteur z_fin, puis un dernier tour de tours_fin presque à plat (+0,01).
def helice(th0, z0, plat, angle_f, z_fin, n_par_tour=24, f_ancre=1.0, tours_fin=0.0):
    th, z = [th0], [z0]
    f = 0.0
    while z[-1] < z_fin:
        f += 1 / n_par_tour
        if f <= f_ancre:
            dz = plat * min(1.0, 1 / (n_par_tour * f_ancre))
        else:
            dz = math.tan(math.radians(angle_f(f))) * 2 * math.pi * RU / n_par_tour
        th.append(th0 + 2 * math.pi * f)
        z.append(min(z[-1] + dz, z_fin))
    for _ in range(int(tours_fin * n_par_tour)):
        f += 1 / n_par_tour
        th.append(th0 + 2 * math.pi * f)
        z.append(z[-1] + 0.01 / n_par_tour)
    return np.array(th), np.array(z)


# Cette méthode permet de construire une lanière de croisement : un trait d'hélice en sens inverse (θ décroissant), à
# angle constant, centré sur l'angle th_c à la hauteur z_c, sur une étendue (en tours) donnée.
def croisement(th_c, z_c, angle, etendue, n_par_tour=24):
    u = np.linspace(-etendue / 2, etendue / 2, int(etendue * n_par_tour) + 1)
    th = th_c - 2 * math.pi * u
    z = z_c + math.tan(math.radians(angle)) * 2 * math.pi * RU * u
    return th, z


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
# de hauteur (pour placer à la main une entaille à un endroit visible).
def s_ou(th, z, th_cible, z_min, z_max):
    s = abscisse(th, z)
    ok = (z > z_min) & (z < z_max)
    dth = np.abs((th - th_cible + math.pi) % (2 * math.pi) - math.pi)
    dth[~ok] = 9
    return float(s[int(np.argmin(dth))])


# Cette méthode permet de donner le retrait du bord d'une lanière à l'abscisse s (entailles en V et déchirures),
# côté cote (−1 bas, +1 haut).
def bord(s, cote, L):
    d = 0.0
    for s0, cote0, prof, demi in L["entailles"]:
        if cote0 == cote and abs(s - s0) < demi:
            d = max(d, prof * (1 - abs(s - s0) / demi))
    return d


cols = []  # (sommets, faces, tranche par face, pli par sommet, extérieur par face) par pièce


# Cette méthode permet de poser une lanière (ligne médiane (θ, z), largeur w(s), centre décalé c(s) : bords non
# parallèles) : dessus à 4 points en travers, dessous, deux tranches, deux bouts ; elle repose sur l'âme plus les
# couches déjà posées dessous. L : réglages de la pièce (graine, entailles, plis, vrille, soulèvement, coupe en biais,
# tassement « cap » au-dessus de l'âme, bouts effilés, bord bas relevé « bord_bas »).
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
    o_ = L.get("ond", 1.0)  # ondulation des bords (1 = arrêt B, 0,28 = reprise 1 : bords presque droits)
    w = L["w0"] * (1 + o_ * (0.11 * np.sin(2 * math.pi * s / 0.53 + g) + 0.07 * np.sin(2 * math.pi * s / 0.21 + 2 * g)))
    c = o_ * 0.009 * np.sin(2 * math.pi * s / 0.29 + 3 * g)  # le centre ondule : les bords ne sont pas parallèles
    vr = np.zeros(n)
    if L.get("vrille") is not None:  # vrille : la lanière se tord sur elle-même (étroite, doublée, pli en biais)
        vr = np.exp(-((s - L["vrille"]) / 0.035) ** 2)
        w = w * (1 - 0.35 * vr)
    ep = np.full(n, T * L.get("t_fac", 1.0))
    if L.get("effile"):  # bouts effilés : l'épaisseur et la largeur tombent aux deux bouts, plaqués
        e_ = L["effile"]
        e_ep, e_w = L.get("effile_min", (0.25, 0.7))  # épaisseur et largeur restantes au bout
        ep *= np.array([e_ep + (1 - e_ep) * lisse(min(x, s[-1] - x) / e_) for x in s])
        w *= np.array([e_w + (1 - e_w) * lisse(min(x, s[-1] - x) / e_) for x in s])
    if L.get("effile_fin"):  # fin effilée seule (la lanière principale passe sous le bout libre)
        ep *= np.array([0.2 + 0.8 * lisse((s[-1] - x) / L["effile_fin"]) for x in s])
    lev = np.array([L["soulev"](x) for x in s]) if L.get("soulev") else np.zeros(n)
    zc = z + c * nrm[:, 1]
    L.update(th=th, zc=zc, w=w, s=s, nz=nrm[:, 1], ep=ep)
    # dessus à 6 points en travers : un rang à 0,004 du bord porte le liseré d'usure (attribut « bord »)
    us = np.array([-1.0, -0.93, -0.3, 0.3, 0.93, 1.0])
    top = np.zeros((n, len(us), 3))
    bas = np.zeros((n, 2, 3))
    vpli = np.zeros((n, len(us)))
    vbord = np.zeros((n, len(us)))
    vexpo = np.zeros((n, len(us)))
    biais = L.get("biais", 0.0)
    for k in range(n):
        for m, u in enumerate(us):
            cote = -1 if u < 0 else 1
            bordu = abs(u) > 0.9  # bord ou rang du liseré
            ret = bord(s[k], cote, L) if bordu else 0.0
            if bordu:  # le rang du liseré suit le bord (entailles comprises) à 0,004 en dedans
                off = c[k] + cote * (w[k] / 2 - ret - (0.0 if abs(u) == 1 else 0.004))
            else:
                off = c[k] + u * (w[k] / 2)
            # bord légèrement relevé, posé à la main : (s, côté, hauteur, demi-longueur)
            rel = sum(h_ * max(0.0, 1 - abs(s[k] - s0) / dm) for s0, c0, h_, dm in L.get("releve", ()) if c0 == cote)
            rel = rel * (1.0 if abs(u) == 1 else 0.6) if bordu else 0.0
            sk = (biais * u) if k == n - 1 else 0.0  # bout coupé en biais
            th_ = th[k] + (nrm[k, 0] * off + tg[k, 0] * sk) / RU
            z_ = max(z[k] + nrm[k, 1] * off + tg[k, 1] * sk, Z_BAS)
            if u == -1 and L.get("bord_bas"):  # bord bas relevé (tour de départ : bord irrégulier, entaille)
                z_ += L["bord_bas"](s[k])
            base = float(lire(th_, z_)) + 0.0003
            sous = couches(th_, z_, lambda P, sp: P is not L or sp < s[k] - 0.45, POSES + [L])
            under = base + sous
            pli_n = sum(math.exp(-((s[k] - p_) / L["pli_l"]) ** 2) for p_ in L["plis"])
            pli = L["pli_h"] * pli_n + ep[k] * 0.9 * vr[k] * (1 - 0.5 * u)  # vrille : épaisseur doublée d'un côté
            r = under + ep[k] + lev[k] + rel + ((pli + 0.0015) * (1 - u * u) if abs(u) < 1
                                                 else ep[k] * 0.9 * vr[k] * (1 - 0.5 * u))
            rb = under + lev[k] + rel
            if L.get("cap") is not None:  # tassée : pas plus haut que le contour du manche, à peine au-dessus du dessous
                r = max(min(r, L["cap"](z_)), under + 0.0018)
                rb = min(rb, r - 0.0015)
            top[k, m] = (r * math.sin(th_), -r * math.cos(th_), z_)
            vpli[k, m] = min(pli_n, 1.0) * (1 - u * u) + vr[k]
            vbord[k, m] = 1.0 if bordu else 0.0
            # exposition : 1 sur les croisements, sinon de 0,5 (dos) à 1 (face, θ = 0)
            vexpo[k, m] = L.get("expo", 0.5 + 0.5 * max(0.0, math.cos(th_)))
            if abs(u) == 1:
                bas[k, 0 if u < 0 else 1] = (rb * math.sin(th_), -rb * math.cos(th_), z_)
    POSES.append(L)
    L["top"], L["nrm"], L["tg"] = top, nrm, tg
    V = list(top.reshape(-1, 3)) + list(bas.reshape(-1, 3))
    P_ = list(vpli.reshape(-1)) + [0.0] * (2 * n)
    B_ = list(vbord.reshape(-1)) + [1.0] * (2 * n)
    E_ = list(vexpo.reshape(-1)) + [0.5] * (2 * n)
    nu = len(us)
    it = lambda k, m: k * nu + m
    ib = lambda k, c_: n * nu + k * 2 + c_
    F, Tr, Out = [], [], []
    # directions vers l'extérieur (orientation des faces) : radiale, en travers (3D), le long (3D)
    eth = lambda k: np.array([math.cos(th[k]), math.sin(th[k]), 0.0])
    rad = lambda k: np.array([math.sin(th[k]), -math.cos(th[k]), 0.0])
    tra = lambda k: nrm[k, 0] * eth(k) + np.array([0, 0, nrm[k, 1]])
    lon = lambda k: tg[k, 0] * eth(k) + np.array([0, 0, tg[k, 1]])
    for k in range(n - 1):
        for m in range(nu - 1):
            F.append((it(k, m), it(k + 1, m), it(k + 1, m + 1), it(k, m + 1)))
            Tr.append(0.0)
            Out.append(rad(k))
        if L.get("dessous"):  # dessous : seulement là où il se voit (bout libre décollé) ; ailleurs il est caché et,
            # tendu en ligne droite d'un bord à l'autre, il percerait le dessus là où la lanière enjambe une marche
            F.append((ib(k, 0), ib(k, 1), ib(k + 1, 1), ib(k + 1, 0)))
            Tr.append(0.0)
            Out.append(-rad(k))
        F.append((it(k, 0), ib(k, 0), ib(k + 1, 0), it(k + 1, 0)))  # tranche basse
        F.append((it(k, nu - 1), it(k + 1, nu - 1), ib(k + 1, 1), ib(k, 1)))  # tranche haute
        Tr += [1.0, 1.0]
        Out += [-tra(k), tra(k)]
    for k, sg in ((0, 1), (n - 1, -1)):  # bouts
        ring = [it(k, m) for m in range(nu)] + [ib(k, 1), ib(k, 0)]
        F.append(tuple(ring if sg < 0 else ring[::-1]))
        Tr.append(1.0)
        Out.append(-sg * lon(k))
    cols.append((np.array(V), F, Tr, P_, Out, B_, E_))
    return L


# ── tracé posé à la main ──
# lanière principale (reprise 1) : départ au dos (θ = π), un tour d'ancrage presque à plat, puis une hélice franche dont
# l'angle varie lentement d'un tour à l'autre (11 à 21°) : diagonales longues et continues, recouvrement variable par
# le pas ; bords presque droits (ondulation divisée par 3,5).
W_M = 0.225
Z0 = Z_BAS + 0.115


# Cette méthode permet de donner l'angle (°) de l'hélice principale au tour f (variation lente, posée à la main).
def angle_main(f):
    return 16.0 + 5.0 * math.sin(2 * math.pi * (f - 1) / 2.4 + 0.3)


_hm = helice(math.pi, Z0, 0.03, angle_main, Z_HAUT - W_M / 2 - 0.022, f_ancre=0.5)[0]
# dernier tour à plat : prolongé pour finir de face-gauche (θ ≈ −0,9), d'où le bout libre ressort, visible de face et
# de profil gauche
_fin = ((-0.9 - _hm[-1]) % (2 * math.pi)) / (2 * math.pi)
_fin = _fin + 1 if _fin < 0.6 else _fin
th_m, z_m = helice(math.pi, Z0, 0.03, angle_main, Z_HAUT - W_M / 2 - 0.022, f_ancre=0.5, tours_fin=_fin)
# accidents posés à la main (6 à 8 en tout) : 3 entailles en V, 2 petites déchirures, 2 bords relevés (+ l'entaille du
# tour de départ)
ent_m = [(s_ou(th_m, z_m, 0.3, 0.70, 0.95), -1, 0.020, 0.022),  # entaille en V, face
         (s_ou(th_m, z_m, 2.6, 0.85, 1.10), -1, 0.018, 0.020),  # entaille en V, dos-droite
         (s_ou(th_m, z_m, -1.6, 1.00, 1.25), 1, 0.016, 0.018),  # entaille en V, gauche (bord haut)
         (s_ou(th_m, z_m, -0.6, 0.95, 1.20), -1, 0.030, 0.008),  # petite déchirure, face-gauche
         (s_ou(th_m, z_m, 0.6, 0.60, 0.85), -1, 0.026, 0.007)]  # petite déchirure, face-droite (finition)
rel_m = [(s_ou(th_m, z_m, 1.0, 1.05, 1.30), -1, 0.004, 0.05),  # bord relevé, face-droite
         (s_ou(th_m, z_m, -0.9, 0.55, 0.80), -1, 0.0035, 0.045)]  # bord relevé, face-gauche (finition : plus au dos)


# Cette méthode permet de relever le bord bas du tour de départ (premier tour seulement) : dents irrégulières de 0,003
# à 0,010 et une entaille en V de 0,010 presque de face.
def bord_bas_depart(s):
    if s > 1.0:
        return 0.0
    d = 0.0035 * (1 + math.sin(s * 47 + 0.4)) * (0.6 + 0.4 * math.sin(s * 13 + 1.1))
    d += 0.010 * max(0.0, 1 - abs(s - 0.47) / 0.022)  # entaille
    d += 0.006 * max(0.0, 1 - abs(s - 0.16) / 0.03) + 0.005 * max(0.0, 1 - abs(s - 0.78) / 0.025)
    return d * lisse((1.0 - s) / 0.1)


MAIN = laniere(th_m, z_m, {"graine": 0, "w0": W_M, "ond": 0.28, "entailles": ent_m, "releve": rel_m,
                           "plis": [0.9, 2.3, 3.6], "pli_h": 0.0015, "pli_l": 0.014, "bord_bas": bord_bas_depart,
                           "effile_fin": 0.12})
# croisements : deux lanières larges (0,14) en sens inverse, à 30°, qui traversent toute la face → deux X d'un coup
# d'œil ; plafonnées au contour de la lanière principale + 0,008 et à 0,034 au-dessus de l'âme, bouts effilés
_zt = MAIN["top"][..., 2].reshape(-1)
_rt = np.hypot(MAIN["top"][..., 0], MAIN["top"][..., 1]).reshape(-1)
_zb = np.arange(0.30, 1.50, 0.01)
_env = np.array([_rt[np.abs(_zt - zb) < 0.02].max() if (np.abs(_zt - zb) < 0.02).any() else 0.0 for zb in _zb])


# Cette méthode permet de donner le rayon plafond d'un croisement à la hauteur z : le contour de la lanière principale
# plus 0,008, sans dépasser 0,034 au-dessus de l'âme.
def CAP(z):
    return min(float(np.interp(z, _zb, _env)) + 0.008, R_AME + 0.034)


# finition : bouts des croisements effilés plus franchement (plus de pointes au dos), croisement haut 0,05 plus bas
CR_BAS = laniere(*croisement(0.0, 0.64, 30.0, 0.7),
                 {"graine": 1, "w0": 0.14, "ond": 0.3, "t_fac": 0.75, "entailles": [], "plis": [], "pli_h": 0,
                  "pli_l": 0.01, "cap": CAP, "effile": 0.10, "effile_min": (0.12, 0.45), "expo": 1.0})
CR_HAUT = laniere(*croisement(0.0, 1.05, 28.0, 0.7),
                  {"graine": 3, "w0": 0.13, "ond": 0.3, "t_fac": 0.75, "entailles": [], "plis": [], "pli_h": 0,
                   "pli_l": 0.01, "cap": CAP, "effile": 0.10, "effile_min": (0.12, 0.45), "expo": 1.0})
# bout libre : une seule languette qui ressort du dernier tour (à plat sous le pommeau), couchée en biais vers le bas
# (≈ 20°), à peine décollée au bout, coupée en biais
th_b = th_m[-1] + np.linspace(0.10, 0.90, 12)
z_b = np.maximum(z_m[-1] - 0.01 - np.linspace(0, 0.05, 12), Z_PH + 0.075)
BOUT = laniere(th_b, z_b, {"graine": 2, "w0": 0.12, "ond": 0.3, "entailles": [], "plis": [], "pli_h": 0, "pli_l": 0.01,
                           "soulev": lambda s: 0.005 * (s / 0.13) ** 2, "biais": 0.04, "dessous": True})

# ── objet Bande : bas gardé + pièces, attributs tranche (faces) et pli (sommets) ──
bm = bmesh.new()
bm.from_mesh(bande.data)
lt = bm.faces.layers.float.new("tranche")
lp = bm.verts.layers.float.new("pli")
lb = bm.verts.layers.float.new("bord")
le = bm.verts.layers.float.new("expo")
for V_, F_, Tr_, P_, Out_, B_, E_ in cols:
    vs = []
    for p, pv, bv, ev in zip(V_, P_, B_, E_):
        v = bm.verts.new(tuple(map(float, p)))
        v[lp] = float(pv)
        v[lb] = float(bv)
        v[le] = float(ev)
        vs.append(v)
    for f, tr, out in zip(F_, Tr_, Out_):
        try:
            fa = bm.faces.new([vs[i] for i in f])
        except ValueError:
            continue
        fa[lt] = tr
        fa.normal_update()
        if fa.normal.dot(Vector(tuple(map(float, out)))) < 0:  # chaque face tournée vers l'extérieur de la lanière
            fa.normal_flip()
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
pts = np.concatenate([c_[0] for c_ in cols])
rr = np.hypot(pts[:, 0], pts[:, 1])
prise = (pts[:, 2] > Z_PB) & (pts[:, 2] < Z_PH)


# Cette méthode permet de donner les angles locaux (°) d'une ligne médiane par rapport à l'horizontale.
def angles(L):
    return np.degrees(np.arctan2(np.abs(np.diff(L["zc"])), np.abs(np.diff(L["th"])) * RU))


# Cette méthode permet de compter, pour une vue (angle θ du milieu de la vue), les passages en biais ≥ 15° visibles :
# tronçons consécutifs à moins de 55° du milieu de la vue, comptés une fois par passage.
def passages(th_vue):
    nb = 0
    for L in (MAIN, CR_BAS, CR_HAUT):
        a = angles(L)
        tm = 0.5 * (L["th"][1:] + L["th"][:-1])
        vis = np.abs((tm - th_vue + math.pi) % (2 * math.pi) - math.pi) < math.radians(55)
        ok = (a >= 15) & vis
        nb += int(np.sum(ok[1:] & ~ok[:-1]) + (1 if ok[0] else 0))
    return nb


# écart entre deux passages successifs de la lanière principale au même angle (doit rester sous sa largeur)
thu, zu = MAIN["th"], MAIN["zc"]
ecart = max(float(np.interp(t + 2 * math.pi, thu, zu) - z_) for t, z_ in zip(thu, zu) if t + 2 * math.pi <= thu[-1])
# dépassement hors silhouette : rayon des croisements au-delà de l'enveloppe de la lanière principale (même hauteur)
r_main = np.hypot(MAIN["top"][..., 0], MAIN["top"][..., 1]).reshape(-1)
z_main = MAIN["top"][..., 2].reshape(-1)
dep = 0.0
for L in (CR_BAS, CR_HAUT):
    for p in L["top"].reshape(-1, 3):
        proche = np.abs(z_main - p[2]) < 0.02
        if proche.any():
            dep = max(dep, float(math.hypot(p[0], p[1]) - r_main[proche].max()))
ang_m = angles(MAIN)
ws = np.concatenate([L["w"] for L in POSES])
# angle moyen par tour (le premier est le tour d'ancrage)
nt_ = len(ang_m) // 24
par_tour = [round(float(ang_m[i * 24:(i + 1) * 24].mean()), 1) for i in range(nt_)]
if len(ang_m) % 24 > 3:
    par_tour.append(round(float(ang_m[nt_ * 24:].mean()), 1))


# Cette méthode permet de mesurer l'écart-type (sur toute la lanière principale) du bord par rapport à une droite
# parallèle à la ligne médiane, pour une ondulation donnée (accidents posés à la main exclus).
def ecart_type_bord(ond):
    s_ = MAIN["s"]
    w_ = W_M * (1 + ond * (0.11 * np.sin(2 * math.pi * s_ / 0.53) + 0.07 * np.sin(2 * math.pi * s_ / 0.21)))
    c_ = ond * 0.009 * np.sin(2 * math.pi * s_ / 0.29)
    return round(float(np.std(c_ + w_ / 2 - W_M / 2)), 4), round(float(np.std(c_ - w_ / 2 + W_M / 2)), 4)


info = {"variante": VAR, "tours_lanière_principale": f"1 d'ancrage + {len(par_tour) - 1} en hélice",
        "angle_moyen_par_tour_deg": par_tour,
        "angle_local_min_max_deg": [round(float(ang_m.min()), 1), round(float(ang_m.max()), 1)],
        "ecart_type_bord_haut_bas_avant_arretB": ecart_type_bord(1.0), "ecart_type_bord_haut_bas_reprise1":
            ecart_type_bord(0.28), "accidents_a_la_main": len(ent_m) + len(rel_m) + 1,
        "passages_biais_15deg_par_vue": {"face": passages(0.0), "dos": passages(math.pi),
                                          "profil_droit": passages(math.pi / 2), "profil_gauche": passages(-math.pi / 2)},
        "ecart_max_entre_tours": round(ecart, 3), "largeur_principale_min": round(float(MAIN["w"].min()), 3),
        "croisements_en_X": 2, "largeur_min_max": [round(float(ws.min()), 3), round(float(ws.max()), 3)],
        "epaisseur": T, "depassement_croisements_hors_silhouette": round(dep, 4),
        "relief_max_zone_prise_sur_ame": round(float(rr[prise].max() - R_AME), 4),
        "z_min_nouvelles_pieces": round(float(pts[:, 2].min()), 3), "z_max": round(float(pts[:, 2].max()), 3),
        "triangles_bande": tri, "triangles_bas_garde": tri_garde, "lame_coin_aretes_non_manifold": nm_lame}
(SORTIE / "mesures.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(SORTIE / "miasma_jonction.blend"))
print("BANDAGE", json.dumps(info, ensure_ascii=False))
