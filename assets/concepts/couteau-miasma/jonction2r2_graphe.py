# /// script
# dependencies = ["numpy", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 2 : squelette de la souche (graphe de racines) pour le modificateur Skin de Blender.
# Peu de branches, grosses (rayon 0,05-0,07), qui partagent leurs nœuds (pas de croisements) ; fenêtres F1-F3 = boucles
# du graphe aux dimensions relevées ; gaine faite des cordons eux-mêmes autour du manche ; 3 griffes en pointe ;
# lanières = prolongement aplati (axe enfoncé dans la bande) de cordons de la gaine ; raccords V1-V3 aux bras de G_E1.
# Rayons donnés en rayon effectif après subdivision (le Skin est compensé ×1/0,70 dans jonction2r2_skin.py).
# Rien d'aléatoire : tous les points sont posés à la main (studs, vue de face X/Z, ou angle autour du manche θ/Z).
#   uv run jonction2r2_graphe.py
# Sortie : jonction/J2/R2/graphe.json (sommets 3D, rayons, arêtes, branches et rôles).
import json
import math
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi

ICI = Path(__file__).parent
SORTIE = ICI / "jonction" / "J2" / "R2"
SORTIE.mkdir(parents=True, exist_ok=True)
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
INFO = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
OC = INFO["globe"]["centre"]
PAS = 0.004
R_BANDE = 0.168
GX = np.arange(-0.80, 0.70, PAS)
GZ = np.arange(-0.80, 0.70, PAS)


# Cette méthode permet de rastériser la lame en cartes Y(X, Z) (face avant : min, arrière : max).
def carte(v, f):
    av = np.full((len(GZ), len(GX)), np.inf)
    ar = np.full((len(GZ), len(GX)), -np.inf)
    for t in f:
        p = v[t]
        i0, i1 = np.searchsorted(GX, p[:, 0].min()), np.searchsorted(GX, p[:, 0].max(), "right")
        j0, j1 = np.searchsorted(GZ, p[:, 2].min()), np.searchsorted(GZ, p[:, 2].max(), "right")
        if i1 <= i0 or j1 <= j0:
            continue
        xx, zz = np.meshgrid(GX[i0:i1], GZ[j0:j1])
        a, b, c = p[:, [0, 2]]
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12:
            continue
        l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
        l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
        ins = (l1 >= -1e-6) & (l2 >= -1e-6) & (1 - l1 - l2 >= -1e-6)
        y = l1 * p[0, 1] + l2 * p[1, 1] + (1 - l1 - l2) * p[2, 1]
        sa, sb = av[j0:j1, i0:i1], ar[j0:j1, i0:i1]
        sa[ins] = np.minimum(sa[ins], y[ins])
        sb[ins] = np.maximum(sb[ins], y[ins])
    return av, ar


FAV, FAR = carte(SUP["Lame_v"], SUP["Lame_f"])
MASQUE = np.isfinite(FAV)
ZTOP = np.array([GZ[np.nonzero(MASQUE[:, i])[0].max()] if MASQUE[:, i].any() else -9 for i in range(len(GX))])
FAVc, FARc = np.where(MASQUE, FAV, -0.1), np.where(MASQUE, FAR, 0.1)


# Cette méthode permet de lire une carte (X, Z) en un point.
def lire(m, x, z):
    return float(ndi.map_coordinates(m, [[(z - GZ[0]) / PAS], [(x - GX[0]) / PAS]], order=1, mode="nearest")[0])


# Cette méthode permet de donner le rayon du manche à la hauteur Z (col 0,148 sous la bague, bande 0,168 au-dessus).
def r_manche(z):
    return 0.0 if z < -0.29 else (0.148 if z < -0.055 else R_BANDE)


# Cette méthode permet de poser un point de vue de face (X, Z) sur le support : manche s'il est devant, sinon face de la
# lame ; hors du manche, ramené sous le haut de la lame (marge m) : rien en l'air.
def face(x, z, dos=False, m=0.0):
    sg = 1.0 if dos else -1.0
    r = r_manche(z)
    cands = []
    if r > 0 and abs(x) < r:
        cands.append(sg * math.sqrt(r * r - x * x))
    if abs(x) >= r * 0.999 and z > float(np.interp(x, GX, ZTOP)) - m:
        z = float(np.interp(x, GX, ZTOP)) - m
    if lire(MASQUE.astype(float), x, z) > 0.5:
        cands.append(lire(FARc if dos else FAVc, x, z))
    if not cands:
        return [math.copysign(R_BANDE, x), 0.0, z]
    return [x, max(cands) if dos else min(cands), z]


# Cette méthode permet de poser un point autour du manche (θ en degrés, 0 = face de l'œil, + vers +X ; enfoncement e).
def manche(th, z, e=0.0):
    r = max(r_manche(z), R_BANDE if z > -0.055 else 0.148) - e
    a = math.radians(th)
    return [r * math.sin(a), -r * math.cos(a), z]


V, RAY, ROLE = [], [], []  # sommets, rayons Skin, rôle
E = []
NOEUDS = {}
BRANCHES = {}


# Cette méthode permet d'ajouter (ou de retrouver) un nœud nommé partagé par plusieurs branches.
def noeud(nom, p, r):
    if nom not in NOEUDS:
        V.append(list(map(float, p)))
        RAY.append(float(r))
        ROLE.append("noeud")
        NOEUDS[nom] = len(V) - 1
    return NOEUDS[nom]


# Cette méthode permet d'ajouter une branche : suite de points (3D, ou noms de nœuds), rayons par point, rééchantillonnée
# tous les 0,02 (le Skin suit mieux les courbes), extrémités soudées aux nœuds nommés.
def branche(nom, pts, rayons, role="cordon"):
    P = [V[NOEUDS[p]] if isinstance(p, str) else p for p in pts]
    P = np.array(P, float)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    n = max(2, int(math.ceil(s[-1] / 0.02)) + 1)
    u = np.linspace(0, s[-1], n)
    Q = np.c_[[np.interp(u, s, P[:, j]) for j in range(3)]].T
    R = np.interp(u, s, rayons)
    for _ in range(3):  # axe adouci (moyenne à 3 points, bouts fixes) : pas de cassure au passage de l'arête
        Q[1:-1] = (Q[:-2] + 2 * Q[1:-1] + Q[2:]) / 4
    idx = []
    for i, (q, r) in enumerate(zip(Q, R)):
        if i == 0 and isinstance(pts[0], str):
            idx.append(NOEUDS[pts[0]])
        elif i == n - 1 and isinstance(pts[-1], str):
            idx.append(NOEUDS[pts[-1]])
        else:
            V.append(q.tolist())
            RAY.append(float(r))
            ROLE.append(role)
            idx.append(len(V) - 1)
    for a, b in zip(idx[:-1], idx[1:]):
        E.append([a, b])
    BRANCHES[nom] = {"idx": idx, "role": role}


# ── nœuds (vue de face, studs) ──
# F1 (0,17 × 0,09, centre 0,044 / −0,115) : boucle C (gauche) / D (droite) entre T (bas) et H (haut), rayon 0,05
noeud("T", face(0.044, -0.320), 0.058)
noeud("H", face(0.044, 0.002), 0.055)
noeud("Cn", face(-0.058, -0.020), 0.052)
noeud("Dn", face(0.148, -0.030), 0.055)
# F2 (gauche, Z ≈ 0,10, 0,12 × 0,06) entre la branche gauche et G1 ; F3 (fente à droite, Z ≈ 0,20) entre G3 et G2
noeud("P2", face(-0.075, 0.215), 0.050)
noeud("P3", face(0.105, 0.300), 0.048)
noeud("GL", manche(-75, 0.120), 0.060)
noeud("Q", face(0.165, 0.060), 0.062)
noeud("S", face(0.010, -0.400), 0.052)
# ── cordons du corps (côté œil) ──
branche("C bas", ["T", face(-0.030, -0.235), face(-0.062, -0.120), "Cn"], [.058, .046, .044, .052])
branche("C haut", ["Cn", face(-0.010, 0.040), "H"], [.052, .046, .055])
branche("arcade gauche", ["T", face(-0.100, -0.265), face(-0.150, -0.170), face(-0.160, -0.070)],
        [.055, .050, .050, .050])
branche("D bas", ["T", face(0.118, -0.235), face(0.152, -0.120), "Dn"], [.058, .046, .044, .055])
branche("D haut", ["Dn", face(0.105, 0.035), "H"], [.055, .046, .055])
branche("F2 gauche", ["Cn", face(-0.130, 0.030), "GL", manche(-62, 0.180), "P2"], [.055, .058, .060, .054, .050])
branche("G1", ["H", face(0.010, 0.090), face(-0.005, 0.160), "P2"], [.058, .052, .050, .050])
branche("G3", ["H", face(0.052, 0.120), face(0.045, 0.210), "P3"], [.058, .050, .046, .048])
branche("G2", ["Dn", "Q", face(0.170, 0.160), face(0.160, 0.245), "P3"], [.058, .062, .054, .050, .048])
# gaine : cordons qui montent flanc contre flanc autour du manche jusqu'au bord en biais (0,27 à gauche, 0,42 à droite)
branche("gaine face", ["P2", manche(-12, 0.290), manche(0, 0.345)], [.050, .046, .040])
branche("gaine droite", ["P3", manche(45, 0.380), manche(60, 0.410)], [.048, .044, .040])
branche("gaine gauche", ["GL", manche(-95, 0.200), manche(-100, 0.265)], [.060, .050, .040])
branche("flanc gauche", [face(-0.235, 0.040, m=0.03), manche(-112, 0.050), manche(-120, 0.150), manche(-125, 0.250)],
        [.060, .058, .052, .040])
branche("flanc droit", [manche(115, 0.400), manche(110, 0.250), manche(100, 0.100), "Q"], [.040, .052, .058, .062])
# contreforts : gauche sous la griffe haute (de GL au pied de la griffe), droit de Q jusqu'à l'empattement
branche("contrefort gauche", ["GL", face(-0.215, 0.100, m=0.05), face(-0.285, 0.090, m=0.06)], [.060, .068, .062],
        role="contrefort")
branche("contrefort droit", ["Q", face(0.220, -0.060, m=0.04), face(0.275, -0.150, m=0.05)], [.062, .068, .060],
        role="contrefort")
# griffes : partie libre 0,30 / 0,27 / 0,31, couchées sur la face (griffe haute plus bas sous l'arête), crochet vers le
# bas, bout en pointe (rayon 0,010)
branche("griffe haute", [face(-0.285, 0.090, m=0.06), face(-0.360, 0.080, m=0.06), face(-0.440, 0.070, m=0.065),
                         face(-0.515, 0.055, m=0.07), face(-0.570, 0.030, m=0.08), face(-0.605, -0.005, m=0.1),
                         face(-0.620, -0.040, m=0.13)],
        [.062, .040, .030, .023, .017, .013, .010], role="griffe")
branche("griffe basse", ["Cn", face(-0.150, -0.050), face(-0.250, -0.075), face(-0.340, -0.100),
                         face(-0.420, -0.135), face(-0.470, -0.175)],
        [.055, .048, .040, .030, .018, .010], role="griffe")
branche("empattement", [face(0.275, -0.150, m=0.05), face(0.345, -0.205, m=0.05), face(0.415, -0.245, m=0.05),
                        face(0.480, -0.275, m=0.05), face(0.540, -0.305, m=0.05), face(0.590, -0.340, m=0.05),
                        face(0.615, -0.380, m=0.05)],
        [.060, .040, .031, .024, .018, .013, .010], role="griffe")
# tronc et éventail : T → S, puis V1-V3 aux bras de G_E1 (largeur du bras, prolongés de 0,06 dans le bras)
branche("tronc", ["T", face(0.030, -0.330), "S"], [.060, .058, .052])
A_ = np.load(ICI / "chair" / "G_E1" / "axes4.npz")
AX, AZ = A_["uv"][:, 0] + OC[0], A_["uv"][:, 1] + OC[2]
RACCORDS = []
for nom, p, ia, ib, mil in [("V1 arcade gauche", (-0.290, -0.604), 1137, 1170, (-0.160, -0.470)),
                            ("V2 centre", (-0.043, -0.620), 1252, 1274, (-0.020, -0.510)),
                            ("V3 arcade droite", (0.111, -0.587), 1073, 1081, (0.080, -0.480))]:
    pa, pb = np.array([AX[ia], AZ[ia]]), np.array([AX[ib], AZ[ib]])
    e = (pb - pa) / np.linalg.norm(pb - pa)
    s0 = np.array([V[NOEUDS["S"]][0], V[NOEUDS["S"]][2]])
    if e @ (np.array(p) - s0) < 0:
        e = -e
    t_ = float(np.clip((np.array(p) - pa) @ (pb - pa) / ((pb - pa) @ (pb - pa)), 0, 1))
    r = float(A_["r"][ia] + t_ * (A_["r"][ib] - A_["r"][ia]))
    branche(nom, ["S", face(*mil), face(*p), face(p[0] + e[0] * 0.035, p[1] + e[1] * 0.035)],
            [.050, .046, r * 0.95, r * 0.8], role="raccord")
    RACCORDS.append({"cordon": nom, "point": p, "bras_largeur": round(2 * r, 4), "cordon_largeur": round(2 * r * 0.95, 4)})
# lanières : prolongement des cordons de la gaine (même direction au départ), axe enfoncé de 0,009 dans la bande (rayon
# 0,020 : relief 0,011, largeur ≈ 0,036), en hélice vers la droite, longueur 0,20-0,30, s'amincissant
LAN = {"L1": ("gaine face", 0, 0.345, 0.22, 26, 38), "L2": ("gaine droite", 60, 0.410, 0.20, 30, 40),
       "L3": ("gaine gauche", -100, 0.265, 0.22, 22, 34), "L4": ("flanc gauche", -125, 0.250, 0.20, 24, 36)}
for nom, (src, th0, z0, lg, a0, a1) in LAN.items():
    pts, ray = [], []
    n = 13
    th, z = math.radians(th0), z0
    for i in range(n):
        t = i / (n - 1)
        al = math.radians(a0 + (a1 - a0) * t)
        if i:
            ds = lg / (n - 1)
            th += ds * math.sin(al) / R_BANDE
            z += ds * math.cos(al)
        e = 0.012 * min(1.0, t / 0.25)  # s'enfonce progressivement : départ dans le prolongement du cordon
        pts.append(manche(math.degrees(th), z, e))
        ray.append(0.040 * (1 - t / 0.25) + 0.022 * (t / 0.25) if t < 0.25 else 0.022 * (1 - 0.5 * (t - 0.25) / 0.75))
    # départ = dernier sommet de la branche source (sommet partagé : la lanière la prolonge, pas de bout arrondi)
    NOEUDS["fin " + src] = BRANCHES[src]["idx"][-1]
    pts[0] = "fin " + src
    branche(nom, pts, ray, role="laniere")
    BRANCHES[nom]["depart"] = src
# dos : deux contreforts courts (lobes) et un cordon central, depuis le haut de la gaine (0,30) ; couvrent le col
branche("dos centre", [manche(178, 0.300), manche(180, 0.150), face(0.000, 0.000, dos=True),
                       face(0.000, -0.170, dos=True), face(0.005, -0.320, dos=True)], [.040, .055, .060, .058, .035],
        role="dos")
branche("dos gauche", [manche(-152, 0.270), manche(-148, 0.180), face(-0.105, 0.020, dos=True),
                       face(-0.115, -0.140, dos=True), face(-0.170, -0.280, dos=True)], [.040, .058, .066, .062, .035],
        role="dos")
branche("dos droit", [manche(152, 0.310), manche(148, 0.220), face(0.105, 0.020, dos=True),
                      face(0.115, -0.140, dos=True), face(0.170, -0.280, dos=True)], [.040, .058, .066, .062, .035],
        role="dos")
branche("dos flanc gauche", [manche(-130, 0.230), manche(-140, 0.080), face(-0.200, 0.020, dos=True, m=0.03),
                             face(-0.270, 0.000, dos=True, m=0.04)], [.040, .055, .060, .035], role="dos")
branche("dos flanc droit", [manche(130, 0.330), manche(140, 0.100), face(0.200, -0.040, dos=True, m=0.03),
                            face(0.270, -0.110, dos=True, m=0.04)], [.040, .055, .060, .035], role="dos")

out = {"V": V, "R": RAY, "E": E, "roles": ROLE, "noeuds": NOEUDS, "branches": BRANCHES, "raccords": RACCORDS}
(SORTIE / "graphe.json").write_text(json.dumps(out), encoding="utf-8")
print("GRAPHE", len(V), "sommets", len(E), "arêtes", len(BRANCHES), "branches",
      {r: sum(1 for b in BRANCHES.values() if b["role"] == r) for r in set(b["role"] for b in BRANCHES.values())})
