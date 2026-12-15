# /// script
# dependencies = ["numpy"]
# ///
# Jonction (#694), étape 2 reprise 3 : manche sans bague. Le col s'arrête au haut de la lame (il ne sort plus de la face
# en dessous) et la bande descend jusqu'à la lame : on ne voit plus que « le côté bande ». Même lanière en spirale et
# même croisement en X que forme_geo.py (fonctions recopiées), seule la hauteur de départ change.
#   uv run jonction3_manche.py   → jonction/J3/manche.json (Poignee, Bande), lu par matiere_blender.py (MIASMA_MANCHE)
import json
import math
from pathlib import Path

import numpy as np

ICI = Path(__file__).parent
FM = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
Z_POM = FM["info"]["Z_pom"]
R_AME = 0.148
# bas de la bande : sous l'empreinte du manche (rayon 0,17), le haut de lame descend jusqu'à −0,10 côté droit (relevé de la
# carte de la lame, jonction2r2_graphe.py) ; la bande part un peu dessous, enfoncée dans la lame
Z_BAS = -0.115


# Cette méthode permet de construire une surface de révolution (anneaux de rayons) fermée en haut et en bas.
def revolution(anneaux, n=20):
    vs, fs = [], []
    for z, r in anneaux:
        for k in range(n):
            a = 2 * math.pi * k / n
            vs.append([r * math.cos(a), r * math.sin(a), z])
    m = len(anneaux)
    for i in range(m - 1):
        for k in range(n):
            a, b = i * n + k, i * n + (k + 1) % n
            fs.append([a, b, b + n, a + n])
    vs.append([0, 0, anneaux[0][0]])
    vs.append([0, 0, anneaux[-1][0]])
    c0, c1 = len(vs) - 2, len(vs) - 1
    for k in range(n):
        fs.append([c0, (k + 1) % n, k])
        fs.append([c1, (m - 1) * n + k, (m - 1) * n + (k + 1) % n])
    return {"verts": vs, "faces": fs}


# Cette méthode permet de construire une lanière de cuir plate qui suit une hélice z(θ) autour de l'âme (forme_geo.py).
def laniere(thetas, z_de, r_de, larg_de, ep=0.012, inclin=0.006):
    vs, fs = [], []
    for th in thetas:
        z, r, w = z_de(th), r_de(th), larg_de(th)
        c, s_ = math.cos(th), math.sin(th)
        for zz, rr in ((z - w / 2, r + inclin), (z + w / 2, r), (z + w / 2, r + ep), (z - w / 2, r + inclin + ep)):
            vs.append([rr * c, rr * s_, zz])
    n = len(thetas)
    for i in range(n - 1):
        a, b = 4 * i, 4 * (i + 1)
        fs += [[a + 3, a + 2, b + 2, b + 3], [a + 0, b + 0, b + 1, a + 1], [a + 1, b + 1, b + 2, a + 2],
               [a + 0, a + 3, b + 3, b + 0]]
    fs += [[0, 1, 2, 3], [4 * (n - 1) + 3, 4 * (n - 1) + 2, 4 * (n - 1) + 1, 4 * (n - 1)]]
    return {"verts": vs, "faces": fs}


# Cette méthode permet d'enrouler la bande (lanière à pas irrégulier et deux tours croisés), comme forme_geo.py.
def bande(z0, z1, r0, larg=0.10):
    g = np.random.default_rng(11)
    pas_ = lambda th: 0.094 + 0.016 * math.sin(0.9 * th + 0.4) + 0.009 * math.sin(2.3 * th)  # noqa: E731
    thetas, zs = [0.0], [z0 + larg / 2]
    while zs[-1] < z1 - larg / 2:
        d = 2 * math.pi / 22
        zs.append(zs[-1] + pas_(thetas[-1]) * d / (2 * math.pi))
        thetas.append(thetas[-1] + d)
    zs_a, th_a = np.array(zs), np.array(thetas)
    bruit_l = g.normal(0, 0.006, len(th_a))
    p1 = laniere(th_a, lambda th: float(np.interp(th, th_a, zs_a)), lambda th: r0 + 0.002 * math.sin(3 * th),
                 lambda th: larg + float(np.interp(th, th_a, bruit_l)))
    zc0, zc1 = z0 + 0.38 * (z1 - z0), z0 + 0.62 * (z1 - z0)
    th_c = np.linspace(0, 2 * 2 * math.pi, 44)
    p2 = laniere(th_c, lambda th: zc1 - (zc1 - zc0) * th / (4 * math.pi), lambda th: r0 + 0.014, lambda th: larg * 0.95)
    o = len(p1["verts"])
    return {"verts": p1["verts"] + p2["verts"], "faces": p1["faces"] + [[i + o for i in f] for f in p2["faces"]]}


# haut de la lame par abscisse X (le plus haut Z de la lame évaluée, par tranche de 0,01) : la bande et le col sont
# arrêtés sur cette ligne (le haut de lame plonge à droite, monte à gauche) au lieu d'un plan horizontal
SUP = np.load(ICI / "jonction" / "J2" / "supports.npz")
LV, LF = SUP["Lame_v"], SUP["Lame_f"]
XS = np.linspace(-0.20, 0.20, 81)
ZT = []
for x in XS:
    best = -9.0
    for t in LF:
        p = LV[t]
        if p[:, 0].min() <= x <= p[:, 0].max():
            # z max du triangle sur la droite verticale X = x (intersection des arêtes)
            for a, b in ((0, 1), (1, 2), (2, 0)):
                xa, xb = p[a, 0], p[b, 0]
                if (xa - x) * (xb - x) <= 0 and xa != xb:
                    best = max(best, p[a, 2] + (p[b, 2] - p[a, 2]) * (x - xa) / (xb - xa))
    ZT.append(best)
ZT = np.array(ZT)


# Cette méthode permet de relever un sommet sous le haut de la lame jusqu'à cette ligne (moins 0,006, caché dans la lame).
def couper(part):
    for v in part["verts"]:
        zt = float(np.interp(v[0], XS, ZT)) - 0.006
        if v[2] < zt:
            v[2] = zt
    return part


poignee = couper(revolution([(Z_BAS, R_AME), (Z_POM + 0.02, R_AME)], n=14))
out = {"Poignee": {"parts": [poignee]}, "Bande": {"parts": [couper(bande(Z_BAS, Z_POM, R_AME))]}, "Z_bas": Z_BAS,
       "haut_lame": {"X": XS.tolist(), "Z": ZT.tolist()}}
(ICI / "jonction" / "J3").mkdir(parents=True, exist_ok=True)
(ICI / "jonction" / "J3" / "manche.json").write_text(json.dumps(out), encoding="utf-8")
print("MANCHE bas de bande Z", round(Z_BAS, 3), "(avant : bague de", round(FM["info"]["Z_lame_axe"] - 0.01, 3), "à",
      round(FM["info"]["Z_lame_axe"] + 0.1, 3), ", col jusqu'à", round(FM["info"]["Z_lame_axe"] - 0.25, 3), ")")
