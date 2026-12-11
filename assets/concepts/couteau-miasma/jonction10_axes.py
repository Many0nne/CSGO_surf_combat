# /// script
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# Jonction (#694), étape 2 reprise 10 : la chair (lame) de J10. Tube de J8A inchangé ; deux fourches successives
# rapprochées (plus d'étoile), quatre grosses branches (0,09 à la ligne, relief jusqu'à 0,055 avant le plafond du
# tube) qui franchissent la ligne ; deux grosses veines sous le bord haut de la lame de part et d'autre du manche ;
# branches latérales qui se fourchent. Les veines de la jonction et du bandage sont balayées (jonction10_veines.py).
#   uv run jonction10_axes.py   → jonction/J10/axes.json, jonction/J10/vers_manche.json
import json
import math
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage as ndi

import chair_veines as cv

ICI = Path(__file__).parent
VAR = "J10"
D = ICI / "jonction" / VAR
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
        self.marge = 0.008  # écart minimal entre deux veines voisines (négatif : elles peuvent se toucher)
        self.zmin = {}  # branche → limite basse propre sous la lèvre (filles qui descendent)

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
            bas = float(ztop(x)) + (self.zmin[nom] if nom in self.zmin else 0.012 + w / 2)
            if p[1] < bas or p[1] > ZMAX_BANDE - w / 2:
                return False
        w_dep = depart[2] if len(depart) > 2 else w
        for q, wq, nq in self.occ:
            if nq == nom:
                continue
            if self.dist(p, q) < (w + wq) / 2 + self.marge:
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
    def pousser(self, nom, depuis, theta, w0, L, niveau=0, fourche=True, zmin=None):
        if zmin is not None:
            self.zmin[nom] = zmin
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

    # Cette méthode permet de faire courir une veine le long de la ligne bandage / lame (anneau à cheval sur la ligne,
    # sens ±1 en s), largeur w0 → 0,6 w0 ; tous les pas_filles, elle lâche une fille qui monte dans la zone dense
    # (et se fourche) ou, une fois sur trois, une courte fille qui descend sous la lèvre. Renvoie les branches créées.
    def anneau(self, nom, depuis, sens, w0, L, pas_filles=0.062):
        nd = self.noeuds[depuis]
        self.lier(nom, depuis)
        p = np.array(nd[:2], float)
        pts, cree = [], [nom]
        n = max(2, int(L / PAS))
        ph = self.rng.uniform(0, 6.3)
        prochaine, k_fille = pas_filles * self.rng.uniform(0.5, 1.0), 0
        for k in range(1, n + 1):
            w = w0 * (1 - 0.4 * k / n)
            s = p[0] + sens * PAS
            x = R_B * math.sin(s / R_B)
            z_c = float(ztop(x)) + 0.006 + 0.008 * math.sin(k * PAS * 18 + ph)  # à cheval sur la ligne, ondulée
            p = np.array([s, p[1] + float(np.clip(z_c - p[1], -0.6 * PAS, 0.6 * PAS))])
            pts.append([float(p[0]), float(p[1]), w, relief(w)])
            if k * PAS >= prochaine and k < n - 5:
                prochaine += pas_filles * self.rng.uniform(0.8, 1.2)
                nn = f"{nom}{k_fille}"
                self.noeuds[nn + "^"] = [float(p[0]), float(p[1]), w]
                self.parents[nn + "^"] = nom
                if k_fille % 3 == 2:  # courte fille sous la lèvre
                    cree += self.pousser(nn + "b", nn + "^", 180 * (sens < 0) - sens * 70, w * 0.45, 0.05,
                                         fourche=False, zmin=-0.08)
                else:
                    for a_ in (self.rng.uniform(15, 45), self.rng.uniform(-10, 10), self.rng.uniform(50, 70)):
                        c_ = self.pousser(nn + "h", nn + "^", 90 + sens * a_, w * 0.62, 0.12, zmin=-0.02)
                        if c_:  # première direction libre
                            cree += c_
                            break
                k_fille += 1
        self.occuper(pts, nom)
        self.branches[nom] = {"depuis": depuis, "pts": pts, "bout": True}
        self.pointes += 1
        return cree

    # Cette méthode permet de noter de quelles branches descend une branche partie d'un nœud (« X> » : bout de la
    # branche X ; un nœud nommé à la main a pour parent l'élément qui y finit, indiqué dans self.parents).
    def lier(self, nom, depuis):
        par = depuis[:-1] if depuis.endswith(">") else self.parents.get(depuis, depuis)
        self.ancetres[nom] = (par,) + self.ancetres.get(par, ())


ZMAX_BANDE = 0.34  # plus haut point des veines sur le bandage (zone dense jusqu'à 0,30 ; PriseBasse 0,653)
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


lame = Arbre("lame", 6950)
elements = {}
N0 = (U_M, 1.305)  # bout du tube (inchangé depuis J8A), 0,106 sous le haut de lame à l'axe
elements["tube"] = veine((0.0, 0.48), N0, 0.120, 0.105, 0.045, 0.040, 0.012, 0.55, 0.3)
lame.occuper(elements["tube"], "tube")
lame.noeuds["N0"] = [N0[0], N0[1], 0.105]
lame.parents["N0"] = "tube"


# Cette méthode permet de donner le relief d'une grosse veine de la jonction (0,6 × largeur, jusqu'à 0,055).
def relief_gros(w):
    return min(K_HW * w, 0.055)


# Cette méthode permet de poser une branche le long de points (u, v) donnés, largeur w0 → w1, grosse (relief_gros).
def chemin(nom, depuis, pts_uv, w0, w1, bout=False):
    pts = []
    for k, (u_, v_) in enumerate(pts_uv):
        w_ = w0 + (w1 - w0) * (k + 1) / len(pts_uv)
        pts.append([float(u_), float(v_), w_, relief_gros(w_)])
    lame.occuper(pts, nom)
    lame.branches[nom] = {"depuis": depuis, "pts": pts}
    if bout:
        lame.branches[nom]["bout"] = True
        lame.pointes += 1
    lame.lier(nom, depuis)
    lame.noeuds[nom + ">"] = [pts[-1][0], pts[-1][1], w1]
    return nom + ">"


# Cette méthode permet d'échantillonner une droite (u, v) tous les PAS (sans le point de départ).
def droite(a, b):
    a, b = np.array(a, float), np.array(b, float)
    n = max(2, int(np.hypot(*(b - a)) / PAS))
    return [tuple(a + (b - a) * (k + 1) / n) for k in range(n)]


# deux fourches successives rapprochées (pas d'étoile) : N0 → gauche / droite (0,045), puis chacune → deux grosses
# branches qui franchissent la ligne (X −0,13 / −0,045 / +0,045 / +0,13), larges de 0,09 à la ligne
fg = chemin("G", "N0", droite(N0, (N0[0] - 0.032, N0[1] + 0.034)), 0.105, 0.098)
fd = chemin("D", "N0", droite(N0, (N0[0] + 0.034, N0[1] + 0.030)), 0.105, 0.098)
vers_manche = []
for nom, dep, x_c in (("Ua", fg, -0.13), ("Ub", fg, -0.045), ("Uc", fd, 0.045), ("Ud", fd, 0.13)):
    u_c = x_c - OC[0]
    a = lame.noeuds[dep][:2]
    fin = (u_c, float(vtop(u_c)) + 0.02)
    chemin(nom, dep, droite(a, fin), 0.096, 0.092)
    vers_manche.append({"nom": nom, "x": x_c, "w": 0.092})
# le long du bord haut de la lame, sous le bord (centre 0,05 dessous : le bord lui-même est pris par la veine de la
# tranche), grosses jusqu'à 0,15 du manche puis qui maigrissent jusqu'à une pointe
for nom, dep, sx in (("LT", fg, -1), ("RT", fd, 1)):
    a = lame.noeuds[dep][:2]
    u1 = U_M + sx * 0.10
    p1 = (u1, float(vtop(u1)) - 0.05)
    n1 = chemin(nom + "0", dep, droite(a, p1), 0.096, 0.094)
    pts_ = []
    for X_ in np.arange(0.10 + PAS, 0.36, PAS):
        u_ = U_M + sx * X_
        pts_.append((u_, float(vtop(u_)) - 0.05 + 0.004 * math.sin(X_ * 40)))
    w_fin = 0.05
    chemin(nom, n1, pts_, 0.094, w_fin, bout=True)
# sous la bande dense : les branches latérales s'écartent et se fourchent, comme les veines de l'œil
lame.pousser("L1", fg, 200, 0.07, 0.20)
lame.pousser("R1", fd, -45, 0.07, 0.20)
J = {"elements": elements, "branches": lame.branches, "noeuds": lame.noeuds, "drapeaux": {},
     "couloir": [[-0.13, 0.58], [-0.12, 1.0], [-0.30, 1.16], [-0.62, 1.26], [-0.62, 1.60], [0.80, 1.60], [0.80, 1.26],
                 [0.42, 1.16], [0.24, 1.0], [0.16, 0.58]],
     "couloir_v_min": 0.58, "rattache": list(elements), "rattache_max": 3, "h_veine": True, "moignon_max": 0.14,
     "haut_lame": str(MANCHE)}
(D / "axes.json").write_text(json.dumps(J, indent=0), encoding="utf-8")
(D / "vers_manche.json").write_text(json.dumps(vers_manche, indent=0), encoding="utf-8")
print("AXES " + VAR, json.dumps({"branches": len(lame.branches), "fourches": lame.fourches, "pointes": lame.pointes}))
