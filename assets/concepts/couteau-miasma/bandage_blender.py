# Manche (#694), bandage, arrêt A : une bande souple enroulée à la main à la place des anneaux réguliers. Base : l'arme
# validée (jonction J12 + cassures R2B). Le bas du bandage actuel (sous Z 0,40), qui porte les veines de la jonction,
# est gardé tel quel ; au-dessus, la bande est refaite :
# - une lanière principale (tracé fixé tour par tour à la main : pas et ondulation propres à chaque tour) ;
# - chaque tour se pose sur ce qui est dessous : une carte de hauteur sur le cylindre (rayon par angle et hauteur) est
#   tenue à jour lanière par lanière, la lanière y repose (drapée, lissée) et la relève de son épaisseur ; les
#   chevauchements et la tranche visible au bord inférieur de chaque tour sont de la vraie géométrie ;
# - un croisement juste au-dessus de la jonction et un bout libre sous le pommeau (hors de la zone de prise) ;
# - A : toile mince à bords effilochés ; B : cuir plus épais à bords nets et entaillés (même tracé).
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
PARAM = {"A": {"t": 0.009, "w": 0.22, "bord": "effiloche"}, "B": {"t": 0.009, "w": 0.22, "bord": "entaille"}}[VAR]
T, W = PARAM["t"], PARAM["w"]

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

# ── bande actuelle : âme et carte de hauteur ──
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
av_v = np.array([v.co[:] for v in bm.verts])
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


# Cette méthode permet de lire la carte de hauteur lissée (drapé) aux points (angle, hauteur).
def lire(th, z):
    j, i = case(th, z)
    acc = np.zeros(np.shape(j), float)
    n = 0
    for dj in (-1, 0, 1):
        for di in (-2, -1, 0, 1, 2):
            acc = np.maximum(acc, H[np.clip(j + dj, 0, len(ZG) - 1), (i + di) % NT]) if (abs(dj) + abs(di)) <= 4 else acc
            n += 1
    return acc


RU = 0.158  # rayon de déroulé (s = RU θ)
POSES = []  # lanières posées : θ croissant, z, largeur, épaisseur, abscisse s, graine


# Cette méthode permet de compter l'épaisseur des lanières déjà posées sous un point (θ, z) : chaque passage couvrant le
# point ajoute son épaisseur, avec une rampe courte au bord (pas de marches dues à la carte) ; la lanière en cours ne
# compte que ses tours plus d'un demi-tour en arrière.
def couches(th, z, graine, s_cur, courant):
    tot = 0.0
    for P in POSES + [courant]:
        thu = P["th"]
        for kk in range(-8, 9):
            t = th + 2 * math.pi * kk
            if t < thu[0] or t > thu[-1]:
                continue
            if P["graine"] == graine and float(np.interp(t, thu, P["s"])) > s_cur - 0.45:
                continue
            d = float(np.interp(t, thu, P["w"])) / 2 - abs(z - float(np.interp(t, thu, P["z"])))
            c = min(max((d + 0.003) / 0.006, 0.0), 1.0)
            tot += P["t"] * c * c * (3 - 2 * c)
    return tot


# Cette méthode permet de construire la ligne médiane d'une lanière tour par tour : pas propre à chaque tour (interpolé
# en douceur), ondulation propre à chaque tour, sens ±1 ; renvoie (θ, z) échantillonnés n_par_tour fois par tour.
def mediane(th0, z0, pas, ondes, sens=1, n_par_tour=32, fin=None):
    n_t = len(pas)
    th, z = [], []
    k_tot = int(n_t * n_par_tour) if fin is None else int(fin * n_par_tour)
    for k in range(k_tot + 1):
        u = k / n_par_tour  # tours écoulés
        i = min(int(u), n_t - 1)
        f = u - i
        # hauteur : somme des pas des tours entiers + fraction (pas lissé entre deux tours)
        p0, p1 = pas[i], pas[min(i + 1, n_t - 1)]
        zz = z0 + sum(pas[:i]) + (p0 + (p1 - p0) * f * f * (3 - 2 * f) * 0.5) * f
        a, ph = ondes[i]
        zz += a * math.sin(2 * math.pi * f * 2 + ph) * math.sin(math.pi * f)
        th.append(th0 + sens * 2 * math.pi * u)
        z.append(zz)
    return np.array(th), np.array(z)


# Cette méthode permet de donner le retrait du bord d'une lanière à l'abscisse s (bord effiloché ou entaillé), côté
# cote (−1 bas, +1 haut), selon la variante.
def bord(s, cote, graine):
    if PARAM["bord"] == "effiloche":  # toile : petites dents irrégulières (motif fixe), quelques fils arrachés
        d = 0.0025 * (1 + math.sin(s * 157 + graine)) * (0.5 + 0.5 * math.sin(s * 23 + 2 * graine))
        if math.sin(s * 9.0 + graine * 1.7) > 0.93:
            d += 0.010
        return d
    # cuir : bord net, quelques entailles en V
    d = 0.0
    for s0 in ENTAILLES.get((graine, cote), ()):
        if abs(s - s0) < 0.018:
            d = max(d, 0.016 * (1 - abs(s - s0) / 0.018))
    return d


ENTAILLES = {(0, -1): (0.9, 2.6, 4.4), (0, 1): (1.7, 3.5, 5.2), (1, 1): (0.35,), (2, -1): (0.05,)}
PLIS = {0: (0.62, 1.9, 3.3, 4.6), 1: (), 2: ()}  # plis de tension (abscisse s) : petite crête en travers
cols = []  # (sommets, faces) par lanière


# Cette méthode permet de poser une lanière (ligne médiane (θ, z), largeur w(s)) sur la carte : dessus à 5 points en
# travers, dessous plat, deux tranches, deux bouts ; la lanière repose sur l'âme (+0,0003) plus les couches déjà posées
# dessous (couches) ; soulev(s) : décollement (bout libre).
def laniere(th, z, w0, graine, soulev=None):
    s = np.r_[0, np.cumsum(np.hypot(np.diff(th) * RU, np.diff(z)))]
    n = len(th)
    ds = np.gradient(th * RU)
    dz = np.gradient(z)
    nrm = np.c_[-dz, ds] / np.hypot(ds, dz)[:, None]  # en travers (s, z), vers le haut
    if nrm[0, 1] < 0:
        nrm = -nrm
    w = w0 * (1 + 0.05 * np.sin(2 * math.pi * s / 0.37 + graine) + 0.03 * np.sin(2 * math.pi * s / 0.13 + 2 * graine))
    us = np.array([-1.0, -0.35, 0.35, 1.0])
    top = np.zeros((n, len(us), 3))
    bas = np.zeros((n, 2, 3))

    o = np.argsort(th)
    courant = {"th": th[o], "z": z[o], "w": w[o], "s": s[o], "t": T, "graine": graine}
    for k in range(n):
        for m, u in enumerate(us):
            ret = bord(s[k], -1 if u < 0 else 1, graine) if abs(u) == 1 else 0.0
            off = u * (w[k] / 2 - ret)
            th_ = th[k] + nrm[k, 0] * off / RU
            z_ = z[k] + nrm[k, 1] * off
            under = float(lire(th_, z_)) + 0.0003 + couches(th_, z_, graine, s[k], courant)
            pli = sum(0.0018 * math.exp(-((s[k] - p_) / 0.012) ** 2) for p_ in PLIS.get(graine, ()))
            lev = soulev(s[k]) if soulev else 0.0
            r = under + T + (pli + 0.0015) * (1 - u * u) + lev  # dessus bombé : la tranche se lit
            top[k, m] = (r * math.sin(th_), -r * math.cos(th_), z_)
            if abs(u) == 1:
                rb = under + lev
                bas[k, 0 if u < 0 else 1] = (rb * math.sin(th_), -rb * math.cos(th_), z_)
    POSES.append(courant)
    # maillage
    V = list(top.reshape(-1, 3)) + list(bas.reshape(-1, 3))
    nu = len(us)
    it = lambda k, m: k * nu + m
    ib = lambda k, c: n * nu + k * 2 + c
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
    return s, top


# ── tracé posé à la main ──
# lanière principale : départ au dos (θ = π), juste au-dessus du bas gardé ; six tours, du biais (bas) au presque
# horizontal (sous le pommeau) ; ondulation propre à chaque tour (le recouvrement varie)
PAS = [0.17, 0.15, 0.13, 0.145, 0.12, 0.11]
ONDES = [(0.008, 0.3), (0.012, 2.1), (0.007, 4.0), (0.013, 1.2), (0.009, 3.3), (0.006, 5.1)]
Z0 = 0.36 + W / 2 + 0.012
th_m, z_m = mediane(math.pi, Z0, PAS, ONDES, 1, 24)
z_m = np.minimum(z_m, Z_HAUT - W / 2 - 0.004)
s_m, top_m = laniere(th_m, z_m, W, 0)
# croisement : une lanière plus étroite en sens contraire, sur un tour, juste au-dessus de la jonction (sous PriseBasse)
th_x, z_x = mediane(0.6, 0.45, [0.13], [(0.010, 1.0)], -1, 36, fin=1.0)
s_x, top_x = laniere(th_x, z_x, 0.13, 1)
# bout libre : la fin de la lanière repasse sous elle-même puis ressort, couchée en biais vers le bas, et se décolle
k_end = len(th_m) - 1
th_b = th_m[-1] + np.linspace(0.15, 1.05, 14)
z_b = z_m[-1] - 0.02 - np.linspace(0, 0.05, 14)  # presque à l'horizontale, au-dessus de PriseHaute
s_b, top_b = laniere(th_b, z_b, W * 0.55, 2, soulev=lambda s: 0.022 * (s / 0.15) ** 2)

# ── objet Bande : bas gardé + lanières ──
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
ang = np.degrees(np.arctan2(np.abs(np.diff(z_m)), np.abs(np.diff(th_m)) * RU))
# angles par tour (pente moyenne) et locaux
tours = [round(math.degrees(math.atan2(p, 2 * math.pi * RU)), 1) for p in PAS]
info = {"variante": VAR, "tours_lanière_principale": len(PAS), "pas_par_tour": PAS, "angle_par_tour_deg": tours,
        "angle_local_min_max_deg": [round(float(ang.min()), 1), round(float(ang.max()), 1)],
        "largeur": W, "diametre_manche": 2 * 0.168, "largeur_sur_diametre": round(W / 0.336, 2), "epaisseur": T,
        "recouvrement_min_max": [round(W - max(PAS), 3), round(W - min(PAS), 3)],
        "relief_max_zone_prise_sur_ame": round(float(rr[prise].max() - R_AME), 4),
        "relief_max_zone_prise_sur_ancien_bandage": round(float(rr[prise].max() - 0.168), 4),
        "z_min_nouvelles_laniere": round(float(pts[:, 2].min()), 3),
        "z_max": round(float(pts[:, 2].max()), 3), "triangles_bande": tri, "triangles_bas_garde": tri_garde,
        "lame_coin_aretes_non_manifold": nm_lame}
(SORTIE / "mesures.json").write_text(json.dumps(info, indent=1, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(SORTIE / "miasma_jonction.blend"))
print("BANDAGE", json.dumps(info, ensure_ascii=False))
