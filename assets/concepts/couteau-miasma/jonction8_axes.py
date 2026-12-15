# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 8 : la veine qui va vers le manche, faite par le même générateur que les veines de
# l'œil (chair4.py, CHAIR_JONCTION). Plan de la chair : u = X − X_œil, v = Z − Z_œil.
# - A : un tube unique, de la pointe haute de la paupière (v 0,48, largeur et relief du bourrelet à cet endroit) à
#   l'intersection lame / manche, presque sans maigrir (−12 %), sans aucune branche en chemin.
# - B : trois veines (largeur des bras de G_E1 à leur naissance), proches, légèrement sinueuses, sans branche jusqu'à
#   l'intersection.
# Au manche, la même ramification pour A et B : fourches successives (comme les veines), branches de plus en plus fines
# jusqu'aux pointes. Sur la lame, elles restent sous le haut de la lame ; celles qui montent vers le manche continuent
# sur le bandage (second objet, jonction8_manche.py, d'après l'arbre écrit ici dans manche_arbre.json).
#   uv run jonction8_axes.py A|B   → jonction/J8<V>/axes.json, jonction/J8<V>/manche_arbre.json
import json
import math
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi

import chair_veines as cv

ICI = Path(__file__).parent
VAR = sys.argv[1] if len(sys.argv) > 1 else "A"
D = ICI / "jonction" / f"J8{VAR}"
D.mkdir(parents=True, exist_ok=True)
FORME = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
OC = FORME["globe"]["centre"]
Z_PB = FORME["empties"]["PriseBasse"]["loc"][2]
MANCHE = ICI / "jonction" / "J3" / "manche.json"
HL = json.loads(MANCHE.read_text(encoding="utf-8"))["haut_lame"]
HX, HZ = np.array(HL["X"]), np.array(HL["Z"])
R_B = 0.168  # rayon du bandage
K_HW, H_CAP = 0.6, 0.034  # règle des veines (chair4) : relief ≤ 0,6 × largeur, plafonné
PAS = 0.004
X_MANCHE = 0.0  # axe du manche
U_M = X_MANCHE - OC[0]  # u de l'axe du manche (0,066)


# Cette méthode permet de donner Z du haut de la lame sous le manche à l'abscisse X (prolongée en ligne droite).
def ztop(x):
    pg, pd = np.polyfit(HX[:4], HZ[:4], 1), np.polyfit(HX[-4:], HZ[-4:], 1)
    x = np.asarray(x, float)
    return np.where(x < HX[0], np.polyval(pg, x), np.where(x > HX[-1], np.polyval(pd, x), np.interp(x, HX, HZ)))


# Cette méthode permet de donner v du haut de la lame à l'abscisse u du plan.
def vtop(u):
    return ztop(np.asarray(u) + OC[0]) - OC[2]


# ── lame : zone permise (face de la lame, sous le haut de lame près du manche), distance au bord ──
GU, GV = np.arange(-0.70, 0.85, PAS), np.arange(0.40, 1.56, PAS)
UU, VV = np.meshgrid(GU, GV)
ok, _, _ = cv.masque_lame(UU, VV, v_max=1.50)
ok = (ok > 0.5) & ~((VV > vtop(UU)) & (np.abs(UU + OC[0]) < 0.35))
D_OK = ndi.distance_transform_edt(ok) * PAS


# Cette méthode permet de donner la distance au bord de la zone permise de la lame au point (u, v).
def d_bord(p):
    i, j = int(round((p[0] - GU[0]) / PAS)), int(round((p[1] - GV[0]) / PAS))
    if not (0 <= j < len(GV) and 0 <= i < len(GU)):
        return 0.0
    return float(D_OK[j, i])


# Cette méthode permet de donner le relief d'une veine de largeur w (règle de chair4).
def relief(w):
    return min(K_HW * w, H_CAP)


class Arbre:
    """Branches posées (plan de la lame ou bandage déroulé) et occupation, pour éviter les chevauchements."""

    # Cette méthode permet de créer un arbre vide sur une surface (« lame » : u, v ; « bande » : s = R θ, z), avec une
    # graine fixe.
    def __init__(self, surface, graine):
        self.surface = surface
        self.rng = np.random.default_rng(graine)
        self.occ = []  # (point, largeur, branche)
        self.branches = {}
        self.noeuds = {}
        self.fourches = 0
        self.pointes = 0
        self.ancetres = {}  # branche → noms des branches (et éléments) dont elle descend
        self.parents = {}  # nœud nommé à la main → élément qui y finit

    # Cette méthode permet de mesurer la distance entre deux points de la surface (périodique en s sur le bandage).
    def dist(self, a, b):
        d = np.array(a, float) - np.array(b, float)
        if self.surface == "bande":
            per = 2 * math.pi * R_B
            d[0] = (d[0] + per / 2) % per - per / 2
        return float(np.hypot(*d))

    # Cette méthode permet de dire si un point de largeur w est permis : sur la face de la lame (loin du bord et du
    # haut de lame), ou sur le bandage entre la lèvre et la limite haute, et loin des autres branches.
    def permis(self, p, w, nom, depart):
        if self.surface == "lame":
            if d_bord(p) < w / 2 + 0.010:
                return False
        else:
            x = R_B * math.sin(p[0] / R_B)
            if p[1] < float(ztop(x)) + 0.012 + w / 2 or p[1] > ZMAX_BANDE - w / 2:
                return False
        w_dep = depart[2] if len(depart) > 2 else w
        for q, wq, nq in self.occ:
            if nq == nom:
                continue
            if self.dist(p, q) < (w + wq) / 2 + 0.008:
                dq = self.dist(q, depart[:2])
                if dq < (wq + w_dep) / 2 + 0.012:
                    continue  # une branche qui touche le nœud de départ (la fourche elle-même)
                if nq == self.ancetres.get(nom, ("",))[0] and dq < 0.06 + wq / 2:
                    continue  # la branche mère, juste avant la fourche
                return False
        return True

    # Cette méthode permet d'ajouter une branche brute (points imposés) à l'occupation.
    def occuper(self, pts, nom):
        for p in pts:
            self.occ.append((np.array(p[:2]), p[2], nom))

    # Cette méthode permet de faire pousser une branche depuis un nœud : pas de 0,004, courbure lente (sinueuse comme
    # une veine), largeur qui maigrit un peu ; elle s'arrête si elle sort de la zone permise ou touche une autre
    # branche ; à son bout, elle se fourche en deux (largeurs × 0,78 et × 0,62) tant qu'elle reste plus large que 0,013,
    # sinon c'est une pointe. Renvoie la liste des branches créées.
    def pousser(self, nom, depuis, theta, w0, L, niveau=0, fourche=True):
        nd = self.noeuds[depuis]
        self.lier(nom, depuis)
        p = np.array(nd[:2], float)
        th = math.radians(theta)
        courb = self.rng.uniform(-2.0, 2.0)
        pts = []
        n = max(2, int(L / PAS))
        for k in range(1, n + 1):
            courb = float(np.clip(courb + self.rng.normal(0, 0.9), -4.0, 4.0))
            w = w0 * (1 - 0.10 * k / n)
            ok_ = False
            for dth in (0.0, 0.12, -0.12, 0.25, -0.25, 0.4, -0.4, 0.6, -0.6):
                th2 = th + courb * PAS + dth
                q = p + PAS * np.array([math.cos(th2), math.sin(th2)])
                if self.permis(q, w, nom, nd):
                    ok_ = True
                    th = th2
                    break
            if not ok_:
                break
            p = q
            pts.append([float(p[0]), float(p[1]), w, relief(w)])
        if len(pts) < 3:
            return []
        self.occuper(pts, nom)
        self.branches[nom] = {"depuis": depuis, "pts": pts}
        cree = [nom]
        w_fin = pts[-1][2]
        long_ = len(pts) * PAS
        if fourche and w_fin * 0.78 >= 0.013 and niveau < 6 and long_ > 0.6 * L:
            self.noeuds[nom + ">"] = [pts[-1][0], pts[-1][1], w_fin]
            self.fourches += 1
            s = 1 if self.rng.random() < 0.5 else -1
            a1, a2 = self.rng.uniform(22, 38), self.rng.uniform(18, 32)
            cree += self.pousser(nom + "a", nom + ">", math.degrees(th) + s * a1, w_fin * 0.78, L * 0.80, niveau + 1)
            cree += self.pousser(nom + "b", nom + ">", math.degrees(th) - s * a2, w_fin * 0.62, L * 0.66, niveau + 1)
            if not any(c.startswith(nom + "a") for c in cree) and not any(c.startswith(nom + "b") for c in cree):
                self.branches[nom]["bout"] = True
                self.pointes += 1
        else:
            self.branches[nom]["bout"] = True
            self.pointes += 1
        return cree

    # Cette méthode permet de poser une branche droite imposée (sans contrôle), jusqu'à un point, de largeur w0 → w1.
    def tracer(self, nom, depuis, fin, w0, w1, n_pts=None):
        a = np.array(self.noeuds[depuis][:2], float)
        b = np.array(fin, float)
        n = n_pts or max(2, int(np.hypot(*(b - a)) / PAS))
        pts = []
        for k in range(1, n + 1):
            t = k / n
            q = a + (b - a) * t
            w = w0 + (w1 - w0) * t
            pts.append([float(q[0]), float(q[1]), w, relief(w)])
        self.occuper(pts, nom)
        self.branches[nom] = {"depuis": depuis, "pts": pts}
        self.lier(nom, depuis)
        self.noeuds[nom + ">"] = [pts[-1][0], pts[-1][1], w1]
        return nom + ">"

    # Cette méthode permet de noter de quelles branches descend une branche partie d'un nœud (« X> » : bout de la
    # branche X ; un nœud nommé à la main a pour parent l'élément qui y finit, indiqué dans self.parents).
    def lier(self, nom, depuis):
        par = depuis[:-1] if depuis.endswith(">") else self.parents.get(depuis, depuis)
        self.ancetres[nom] = (par,) + self.ancetres.get(par, ())


ZMAX_BANDE = 0.52  # plus haut point des veines sur le bandage (PriseBasse 0,653)
assert ZMAX_BANDE < Z_PB - 0.1


# Cette méthode permet de construire une veine depuis la paupière jusqu'à un nœud, sinueuse, sans branche : polyligne
# (u, v, largeur, relief), largeur w0 → w1, relief h0 → h1.
def veine(p0, p1, w0, w1, h0, h1, amp, onde, phase):
    p0, p1 = np.array(p0, float), np.array(p1, float)
    L = np.hypot(*(p1 - p0))
    n = int(L / PAS)
    t_ = (p1 - p0) / L
    nrm = np.array([-t_[1], t_[0]])
    out = []
    for k in range(n + 1):
        t = k / n
        q = p0 + (p1 - p0) * t + nrm * amp * math.sin(2 * math.pi * t * L / onde + phase) * math.sin(math.pi * t)
        out.append([float(q[0]), float(q[1]), w0 + (w1 - w0) * t, h0 + (h1 - h0) * t])
    out[-1][:2] = [float(p1[0]), float(p1[1])]
    return out


lame = Arbre("lame", 6948)  # même graine : même ramification pour A et B
elements = {}
N0 = (U_M, 1.305)  # intersection lame / manche (sous le haut de lame, v 1,411 à l'axe)
if VAR == "A":
    # tube : départ dans le flanc extérieur du bourrelet à sa pointe haute (relief 0,045, largeur 0,12)
    elements["tube"] = veine((0.0, 0.48), N0, 0.120, 0.105, 0.045, 0.040, 0.012, 0.55, 0.3)
    lame.occuper(elements["tube"], "tube")
    lame.noeuds["N0"] = [N0[0], N0[1], 0.105]
    lame.parents["N0"] = "tube"
    # première fourche (comme une veine) : gauche et droite, puis chacune donne une branche vers le manche et une
    # branche qui s'étale sur le haut de la lame
    ng = lame.tracer("G", "N0", (N0[0] - 0.030, N0[1] + 0.034), 0.105, 0.078, 11)  # fourche en Y (≈ 130°)
    nd_ = lame.tracer("D", "N0", (N0[0] + 0.032, N0[1] + 0.030), 0.105, 0.080, 11)  # (≈ 45°)
    depart_g, depart_d = ng, nd_
    w_ug, w_ud, w_l, w_r = 0.060, 0.062, 0.056, 0.056
    centres = []
else:
    # trois veines : naissance dans le flanc du bourrelet, largeur des bras de G_E1 à leur naissance (≈ 0,05), relief
    # 0,6 × largeur ; proches (0,05 à 0,06 d'axe à axe), légèrement sinueuses, sans branche ; elles finissent côte à côte
    # à l'intersection
    NL, NC, NR = (U_M - 0.064, 1.292), (U_M + 0.002, 1.312), (U_M + 0.068, 1.288)
    elements["veine gauche"] = veine((-0.078, 0.49), NL, 0.052, 0.047, 0.031, 0.028, 0.006, 0.40, 0.0)
    elements["veine centre"] = veine((0.0, 0.50), NC, 0.046, 0.042, 0.028, 0.025, 0.006, 0.40, 0.0)
    elements["veine droite"] = veine((0.078, 0.49), NR, 0.052, 0.047, 0.031, 0.028, 0.006, 0.40, 0.0)
    for k_, e_ in elements.items():
        lame.occuper(e_, k_)
    lame.noeuds.update({"NL": [*NL, 0.047], "NC": [*NC, 0.042], "NR": [*NR, 0.047]})
    lame.parents.update({"NL": "veine gauche", "NC": "veine centre", "NR": "veine droite"})
    depart_g, depart_d = "NL", "NR"
    w_ug, w_ud, w_l, w_r = 0.044, 0.045, 0.044, 0.044  # même ramification, au plus la largeur de la veine
    centres = ["NC"]
# vers le manche : branches qui montent jusqu'au haut de la lame (coupées là par la chair), continuées sur le bandage
vers_manche = []
for nom, dep, ang, w in (("U1", depart_g, 112, w_ug), ("U2", depart_d, 68, w_ud)) + tuple(
        ("U3", c, 92, 0.034) for c in centres):
    a = np.array(lame.noeuds[dep][:2])
    fin = a + np.array([math.cos(math.radians(ang)), math.sin(math.radians(ang))]) * 0.01
    while fin[1] < vtop(fin[0]) + 0.02:
        fin = fin + np.array([math.cos(math.radians(ang)), math.sin(math.radians(ang))]) * PAS
    lame.tracer(nom, dep, fin, lame.noeuds[dep][2] * 0.9 if VAR == "B" else w, w)
    vers_manche.append({"nom": nom, "u": float(fin[0]), "w": w, "angle": ang, "u0": float(a[0]), "v0": float(a[1]),
                        "v1": float(fin[1])})
# sur la lame : branches qui s'étalent de part et d'autre du manche, puis se fourchent
lame.pousser("L1", depart_g, 162, w_l, 0.20)
lame.pousser("R1", depart_d, -15, w_r, 0.20)
J = {"elements": elements, "branches": lame.branches, "noeuds": lame.noeuds, "drapeaux": {},
     # couloir : autour du tube (± 0,12), élargi dans la zone de la ramification (v > 1,15)
     "couloir": [[-0.13, 0.58], [-0.12, 1.0], [-0.30, 1.16], [-0.62, 1.26], [-0.62, 1.60], [0.80, 1.60], [0.80, 1.26],
                 [0.42, 1.16], [0.24, 1.0], [0.16, 0.58]],
     "couloir_v_min": 0.58, "rattache": list(elements), "rattache_max": 3, "h_veine": True, "moignon_max": 0.14,
     "haut_lame": str(MANCHE)}
(D / "axes.json").write_text(json.dumps(J, indent=0), encoding="utf-8")

# ── bandage : arbre déroulé (s = R θ, z), même croissance ; départ sous la lèvre, sur la face (recouvrement) ──
bande = Arbre("bande", 7948)
for vm in vers_manche:
    x = vm["u"] + OC[0]
    s0 = R_B * math.asin(max(-0.99, min(0.99, x / R_B)))
    z_l = float(ztop(x))
    nom = "M" + vm["nom"][1:]
    # départ au pied du congé (0,11 sous la lèvre), sur la branche de chair qui monte (ou à son nœud s'il est plus haut),
    # pour la recouvrir exactement sur la face
    z_dep = max(z_l - 0.11, vm["v0"] + OC[2])
    k_ = (z_dep - OC[2] - vm["v0"]) / max(vm["v1"] - vm["v0"], 1e-6)
    x_dep = vm["u0"] + (vm["u"] - vm["u0"]) * k_ + OC[0]
    s_dep = R_B * math.asin(max(-0.99, min(0.99, x_dep / R_B)))
    bande.noeuds[nom + "0"] = [s_dep, z_dep, vm["w"]]
    # montée sur la lèvre (droite, dans le prolongement de la branche de chair), puis l'hélice libre
    dep = bande.tracer(nom, nom + "0", (s0 + 0.015 * math.cos(math.radians(vm["angle"])), z_l + 0.016 + 0.6 * vm["w"]),
                       vm["w"], vm["w"] * 0.97)
    sens = {"U1": 1, "U2": -1, "U3": 1}[vm["nom"]]
    ang0 = {"U1": 138, "U2": 40, "U3": 98}[vm["nom"]]
    bande.pousser(nom + "h", dep, ang0, vm["w"] * 0.95, 0.30 if vm["nom"] != "U3" else 0.18)
info = {"variante": VAR, "elements": {k: {"depart": v[0], "fin": v[-1]} for k, v in elements.items()},
        "lame": {"branches": len(lame.branches), "fourches": lame.fourches, "pointes": lame.pointes},
        "bande": {"branches": len(bande.branches), "fourches": bande.fourches, "pointes": bande.pointes,
                  "z_max": max(p[1] for b in bande.branches.values() for p in b["pts"])},
        "vers_manche": vers_manche, "PriseBasse": Z_PB}
(D / "manche_arbre.json").write_text(json.dumps({"branches": bande.branches, "noeuds": bande.noeuds, "info": info},
                                                indent=0), encoding="utf-8")
print("AXES J8" + VAR, json.dumps(info["lame"]), json.dumps(info["bande"]))
