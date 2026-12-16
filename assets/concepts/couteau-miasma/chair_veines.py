# Chair, étape 2 (#694) : les veines qui partent de la paupière et s'éparpillent sur la lame, tirées du plan transposé de
# l'étape 0 (controle/chair0_plan.json, squelette des veines de l'image ramené aux proportions de la lame actuelle).
# Le squelette n'est jamais utilisé tel quel : graphe des segments, barbes courtes retirées, découpe en chemins (un tronc
# par composante, depuis son point le plus proche de l'œil, puis les branches, du plus long au plus court), chemins
# rééchantillonnés et lissés ; largeur décroissante le long de chaque chemin, branche toujours plus fine que son tronc.
# Utilisé par chair_paupiere.py (repère local u = X − X(œil), v = Z − Z(œil), studs).
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ICI = Path(__file__).parent
OUT = ICI / "controle"
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))
E_SIN = __import__("os").environ.get("CHAIR_SINUOSITE", "0.016")  # amplitude ajoutée aux veines du bas (studs)


# Cette méthode permet de lire les segments du plan en repère local de l'œil (u, v), avec leur largeur relevée.
def segments():
    p = json.loads((OUT / "chair0_plan.json").read_text(encoding="utf-8"))
    oc = np.array(p["oeil_centre"])
    return [(np.array(v["pts"], float) - oc, float(v["larg_studs"][1])) for v in p["veines"]]


# Cette méthode permet de construire le graphe des segments (nœuds = extrémités fusionnées à moins de tol), puis de
# retirer les barbes : segments à bout libre plus courts que barbe, en plusieurs passes.
def graphe(segs, tol=0.015, barbe=0.05, passes=3, barbe_pres=0.03):
    noeuds = []

    def noeud(p):
        for i, q in enumerate(noeuds):
            if math.hypot(p[0] - q[0], p[1] - q[1]) < tol:
                return i
        noeuds.append(tuple(p))
        return len(noeuds) - 1

    aretes = []
    for pts, w in segs:
        a, b = noeud(pts[0]), noeud(pts[-1])
        if a != b or len(pts) > 3:
            aretes.append([a, b, pts, w])
    for _ in range(passes):
        deg = np.zeros(len(noeuds), int)
        for a, b, _, _ in aretes:
            deg[a] += 1
            deg[b] += 1
        long_ = lambda pts: float(np.hypot(*np.diff(pts, axis=0).T).sum())
        # près de la paupière (ellipse e < 1,5), les barbes de 0,03 et plus sont gardées : densité de l'image
        pres = lambda pts: float(np.min(np.hypot(pts[:, 0] / 0.515, pts[:, 1] / 0.725))) < 1.5
        aretes = [e for e in aretes if not ((deg[e[0]] == 1 or deg[e[1]] == 1) and long_(e[2]) < (barbe_pres if pres(e[2]) else barbe)
                                            and deg[e[0]] + deg[e[1]] > 2)]
    return noeuds, aretes


# Cette méthode permet de découper chaque composante du graphe en chemins : le tronc va du nœud le plus proche de l'œil
# à la feuille la plus lointaine (en longueur), puis chaque sous-arbre restant donne une branche (son plus long chemin)
# accrochée au tronc ; renvoie les chemins (points, largeur relevée, rang : 0 tronc, 1 branche, 2 sous-branche…).
def chemins(noeuds, aretes):
    adj = {}
    for k, (a, b, pts, w) in enumerate(aretes):
        adj.setdefault(a, []).append((b, k, False))
        adj.setdefault(b, []).append((a, k, True))
    vus_a = set()
    res = []
    composantes = []
    restant = set(adj)
    while restant:
        n0 = restant.pop()
        comp, pile = {n0}, [n0]
        while pile:
            n = pile.pop()
            for m, _, _ in adj[n]:
                if m not in comp:
                    comp.add(m)
                    pile.append(m)
        restant -= comp
        composantes.append(comp)
    for comp in composantes:
        racine = min(comp, key=lambda n: math.hypot(*noeuds[n]))

        # Cette méthode permet de faire un arbre couvrant depuis un nœud (Dijkstra sur la longueur des arêtes).
        def arbre(depart, interdits):
            dist, pere, a_faire = {depart: 0.0}, {depart: None}, [depart]
            while a_faire:
                a_faire.sort(key=lambda n: dist[n])
                n = a_faire.pop(0)
                for m, k, inv in adj[n]:
                    if k in interdits:
                        continue
                    lg = float(np.hypot(*np.diff(aretes[k][2], axis=0).T).sum())
                    if m not in dist or dist[n] + lg < dist[m]:
                        dist[m], pere[m] = dist[n] + lg, (n, k, inv)
                        a_faire.append(m)
            return dist, pere

        # Cette méthode permet de remonter un chemin d'arbre en points (de la racine vers la feuille).
        def trace(pere, feuille):
            morceaux, n = [], feuille
            while pere[n] is not None:
                p_, k, inv = pere[n]
                pts = aretes[k][2]
                morceaux.append((pts[::-1] if inv else pts, k))
                n = p_
            morceaux.reverse()
            pts = np.concatenate([m[0] if i == 0 else m[0][1:] for i, m in enumerate(morceaux)]) if morceaux else None
            return pts, [m[1] for m in morceaux]

        dist, pere = arbre(racine, vus_a)
        if len(dist) < 2:
            continue
        feuille = max(dist, key=lambda n: dist[n])
        pts, ks = trace(pere, feuille)
        res.append((pts, float(np.median([aretes[k][3] for k in ks])), 0))
        vus_a |= set(ks)
        sur_tronc = set()
        for k in ks:
            sur_tronc |= {aretes[k][0], aretes[k][1]}
        # branches : depuis les nœuds déjà tracés, plus long chemin dans ce qui reste, jusqu'à épuisement
        rang = {n: 0 for n in sur_tronc}
        for _ in range(60):
            meilleur = None
            for n in list(rang):
                d2, p2 = arbre(n, vus_a)
                for f, dd in d2.items():
                    if f != n and (meilleur is None or dd > meilleur[0]):
                        meilleur = (dd, n, f, p2)
            if meilleur is None or meilleur[0] < 0.03:
                break
            _, n, f, p2 = meilleur
            pts, ks = trace(p2, f)
            r_ = rang[n] + 1
            res.append((pts, float(np.median([aretes[k][3] for k in ks])), r_))
            vus_a |= set(ks)
            for k in ks:
                for m in (aretes[k][0], aretes[k][1]):
                    rang.setdefault(m, r_)
    return res


# Cette méthode permet de rééchantillonner un chemin à pas constant et de le lisser (sans déplacer ses extrémités).
def lisser(pts, pas=0.006, sigma=0.02):
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(pts, axis=0).T))]
    if d[-1] < 2 * pas:
        return pts, d
    t = np.arange(0, d[-1] + pas / 2, pas)
    q = np.c_[np.interp(t, d, pts[:, 0]), np.interp(t, d, pts[:, 1])]
    s = ndi.gaussian_filter1d(q, sigma / pas, axis=0, mode="nearest")
    w = np.clip(np.minimum(t, t[-1] - t) / (2 * sigma), 0, 1)[:, None]  # extrémités tenues
    q = q * (1 - w) + s * w
    return q, t


# Cette méthode permet de calculer le masque des zones de la lame où les veines ont le droit d'aller : le plat, et le
# biseau droit sauf son tranchant ; ni le biseau gauche, ni la corne, ni au-dessus de v_max (sous l'épaulement).
def masque_lame(UU, VV, v_max=1.17):
    p = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = p["camera_face"], p["globe"]["centre"]
    s = cf["s"]
    al = np.asarray(Image.open(OUT / "etape1_silhouette_face.png").convert("RGBA"))[..., 3] > 128
    xp = cf["x_axe_px"] + (UU + oc[0]) / s
    yp = cf["y_jonction_px"] - (VV + oc[2]) / s
    dedans = ndi.map_coordinates(al.astype(float), [yp, xp], order=1, mode="constant") > 0.5
    # bords gauche et droit de la silhouette par ligne d'image
    H, W = al.shape
    gauche = np.full(H, np.nan)
    droite = np.full(H, np.nan)
    for y in range(H):
        xs = np.nonzero(al[y])[0]
        if len(xs) > 10:
            gauche[y], droite[y] = xs.min(), xs.max()
    yi = np.clip(np.round(yp).astype(int), 0, H - 1)
    d_g = (xp - gauche[yi]) * s
    d_d = (droite[yi] - xp) * s
    b = p["info"]["biseaux"]
    ok = dedans & (d_g > b[0] + 0.03) & (d_d > 0.035) & (VV < v_max)
    return np.nan_to_num(ok.astype(float)), np.nan_to_num(d_g), np.nan_to_num(d_d)


# Cette méthode permet de préparer les veines : chemins lissés, largeur le long de chaque chemin, angles de départ des
# troncs (pour festonner la paupière) ; rien n'est encore posé sur la grille.
def preparer(r_coupe=0.40, w0_tronc=(0.07, 0.10), w_fin=0.02):
    noeuds, aretes = graphe(segments())
    ch = chemins(noeuds, aretes)
    veines = []
    for pts, w_rel, rang in ch:
        q, t = lisser(pts)
        if len(q) < 4 or t[-1] < 0.04:
            continue
        veines.append({"pts": q, "t": t, "w_rel": w_rel, "rang": rang})
    # largeur : troncs de 0,07 à 0,10 au départ (d'après la largeur relevée), branches à 0,6 × la largeur du parent à
    # leur point d'attache ; toutes s'affinent jusqu'à w_fin au bout
    # composante loin de l'œil (sa racine n'est pas au bord de la paupière) : ce n'est pas un tronc qui part de la
    # paupière, mais un bout de veine isolé ; fin aux deux bouts, et retiré s'il est trop court
    # bord extérieur de la paupière, approché par une ellipse (demi-axes 0,515 × 0,725) : e = 1 sur le bord
    ell = lambda p_: math.hypot(p_[0] / 0.515, p_[1] / 0.725)
    for v in veines:
        e0 = ell(v["pts"][0])
        v["isole"] = v["rang"] == 0 and e0 > 1.35
        if v["rang"] == 0 and 0.9 < e0 <= 1.35:
            # tronc qui part juste à côté de la paupière : raccordé à elle par un segment droit
            p0 = v["pts"][0]
            bord = p0 / e0 * 0.92
            n = max(2, int(np.hypot(*(p0 - bord)) / 0.006))
            amorce = np.linspace(bord, p0, n)[:-1]
            v["pts"] = np.r_[amorce, v["pts"]]
            v["pts"], v["t"] = lisser(v["pts"])
    # veines du bas : sinuosité ramenée à celle de l'image (écart rms à la corde 4,1 % de la longueur, contre 2,7 % sur
    # le plan étiré ; longueur d'onde 0,31) ; nulle au départ, pour garder les raccords aux veines mères (l'éventail
    # essayé poussait les veines de droite sur le tranchant : retiré)
    rng = np.random.default_rng(694)
    for v in veines:
        q, t = v["pts"], v["t"]
        bas = lisse((-q[:, 1] - 0.75) / 0.3)
        if bas.max() < 0.05:
            continue
        tg = np.gradient(q, axis=0)
        tg /= np.linalg.norm(tg, axis=1, keepdims=True) + 1e-12
        nrm = np.c_[-tg[:, 1], tg[:, 0]]
        lam = float(rng.uniform(0.26, 0.36))
        amp = float(E_SIN) * lisse(t / 0.12) * bas
        dec = amp * np.sin(2 * np.pi * t / lam + float(rng.uniform(0, 2 * np.pi)))
        q = q + nrm * dec[:, None]
        v["pts"], v["t"] = lisser(q, sigma=0.01)
    # morceaux isolés : reliés à la veine la plus proche (moins de 0,15) par un tracé lissé, sinon retirés
    for v in [v for v in veines if v["isole"]]:
        autres = [u for u in veines if u is not v and not u["isole"]]
        meilleur = None
        for bout_, inv in ((v["pts"][0], False), (v["pts"][-1], True)):
            for u in autres:
                dd = np.hypot(*(u["pts"] - bout_).T)
                k = int(np.argmin(dd))
                if meilleur is None or dd[k] < meilleur[0]:
                    meilleur = (float(dd[k]), u["pts"][k], inv)
        if meilleur is None or meilleur[0] > 0.15:
            v["retire"] = True
            continue
        _, attache, inv = meilleur
        pts = v["pts"][::-1] if inv else v["pts"]
        n = max(3, int(meilleur[0] / 0.006))
        pont = np.linspace(attache, pts[0], n)[:-1]
        v["pts"], v["t"] = lisser(np.r_[pont, pts])
        v["isole"], v["rang"] = False, 1
    veines = [v for v in veines if not v.get("retire")]
    pres_ = lambda v: math.hypot(v["pts"][0][0] / 0.515, v["pts"][0][1] / 0.725) < 1.5
    veines = [v for v in veines if not (v["rang"] > 0 and v["t"][-1] < (0.04 if pres_(v) else 0.08))]
    troncs = [v for v in veines if v["rang"] == 0 and not v["isole"]]
    # largeur selon la distance au bord de la paupière (approchée par l'ellipse) : épaisse au départ, fine au loin ;
    # une branche est plafonnée à 0,7 × la largeur de sa veine mère à l'attache ; chaque veine s'effile à son bout
    # troncs lisibles au loin : 0,09 au départ, 0,045 à 0,05 jusqu'à mi-portée, 0,03 au-delà, 0,015 au bout
    def w_dist(v):
        e = np.maximum(np.hypot(v["pts"][:, 0] / 0.515, v["pts"][:, 1] / 0.725) - 1, 0) * 0.6
        x = v["t"] / v["t"][-1]
        w = 0.048 + 0.042 * np.exp(-e / 0.06)
        return np.where(x < 0.5, w, w - (w - 0.03) * lisse((x - 0.5) / 0.3))
    for v in sorted(veines, key=lambda v: v["rang"]):
        w = w_dist(v)
        if v["rang"] > 0:
            p0 = v["pts"][0]
            cand = [u for u in veines if "w" in u and u is not v]
            if cand:
                u = min(cand, key=lambda u: float(np.min(np.hypot(*(u["pts"] - p0).T))))
                k = int(np.argmin(np.hypot(*(u["pts"] - p0).T)))
                w = np.minimum(w, max(0.7 * float(u["w"][k]), 0.035))  # plancher : pas de fil au loin
        L = v["t"][-1]
        w = np.minimum(w, 0.015 + 0.2 * L)  # veine courte : fine (pas de moignon)
        bout = lisse((v["t"] - (L - min(0.08, 0.4 * L))) / min(0.08, 0.4 * L))
        w = w * (1 - bout) + 0.015 * bout
        if v["isole"]:  # bout isolé : fin aussi à son début
            w = np.minimum(w, 0.032) * (0.45 + 0.55 * lisse(v["t"] / 0.08))
        v["w"] = np.maximum(w, 0.006)
    departs = [math.atan2(v["pts"][0][1], v["pts"][0][0]) for v in troncs]
    return veines, departs, {"troncs": len(troncs), "branches": len(veines) - len(troncs),
                             "isoles": sum(1 for v in veines if v["isole"]), "fourches": sum(1 for v in veines if v["rang"] > 0),
                             "longueur_totale": round(float(sum(v["t"][-1] for v in veines)), 2)}


# Cette méthode permet de poser les veines sur la grille (champ de hauteur) : dôme en cloche à base noyée (hauteur
# 0,5 × largeur, plus basse sous 0,03), base évasée là où la veine sort de la paupière, couleur sombre qui part de la
# chair de la paupière et vire au rouge sang, au bordeaux puis au violet sombre en s'éloignant ; renvoie la hauteur, la
# couleur (sRVB) et la distance au départ.
def poser(veines, UU, VV, G, d_pau, couleurs, evase=1.35, l_evase=0.03):
    NY, NX = UU.shape
    U0, V0 = UU[0, 0], VV[0, 0]
    h = np.zeros((NY, NX))
    col = np.zeros((NY, NX, 3))
    dist = np.full((NY, NX), 9.0)
    c_pau, c_sang, c_bord, c_viol, c_bout = couleurs
    for v in veines:
        q, w, t = v["pts"], v["w"], v["t"]
        # base évasée : au contact de la paupière (distance au bord extérieur de la paupière faible)
        jq = np.clip(np.round((q[:, 1] - V0) / G).astype(int), 0, NY - 1)
        iq = np.clip(np.round((q[:, 0] - U0) / G).astype(int), 0, NX - 1)
        dq = d_pau[jq, iq]
        w = w * (1 + (evase - 1) * np.exp(-np.clip(dq, 0, None) / l_evase))
        kh = 0.5 - 0.12 * lisse((np.clip(dq, 0, None) - 0.2) / 0.15)  # plus plate au-delà de 0,3 de la paupière
        hh = np.where(w < 0.03, 0.35, kh) * w
        prof = 1.35 + 0.35 * lisse((np.clip(dq, 0, None) - 0.2) / 0.15)  # base plus noyée au loin
        for k in range(len(q)):
            r = w[k] / 2
            i0, i1 = max(0, int((q[k, 0] - r - U0) / G) - 1), min(NX, int((q[k, 0] + r - U0) / G) + 3)
            j0, j1 = max(0, int((q[k, 1] - r - V0) / G) - 1), min(NY, int((q[k, 1] + r - V0) / G) + 3)
            if i1 <= i0 or j1 <= j0:
                continue
            du, dv = UU[j0:j1, i0:i1] - q[k, 0], VV[j0:j1, i0:i1] - q[k, 1]
            val = hh[k] * np.clip(1 - (du * du + dv * dv) / (r * r), 0, 1) ** prof[k]
            z = val > h[j0:j1, i0:i1]
            h[j0:j1, i0:i1][z] = val[z]
            dist[j0:j1, i0:i1][z] = max(dq[k], 0)
    # couleur par distance au bord de la paupière : chair de la paupière → rouge sang (0,06) → bordeaux (0,22) →
    # violet sombre (0,6) → bouts (1,2)
    d = dist
    stops = [(0.0, c_pau), (0.012, c_sang), (0.2, c_bord), (0.6, c_viol), (1.2, c_bout)]  # rouge sang dès la sortie
    for k in range(3):
        col[..., k] = np.interp(d, [s_[0] for s_ in stops], [s_[1][k] for s_ in stops])
    # ombre de contact peinte au pied de chaque veine (bords bas du dôme)
    hmx = ndi.maximum_filter(h, size=int(0.03 / G) | 1)
    rel_ = np.clip(h / np.maximum(hmx, 1e-6), 0, 1)
    col *= (1 - 0.5 * (1 - rel_))[..., None]  # ombre de contact au pied
    col *= (1 + 0.25 * rel_ ** 4)[..., None]  # crête un peu plus claire que la pierre voisine
    # palmures tendues entre deux départs voisins, contre la paupière : fermeture du relief sur 0,06 au plus, concave
    pres = (d_pau < 0.06) & (d_pau > 0)
    n_ = int(round(0.025 / G))
    disque = np.hypot(*np.mgrid[-n_ : n_ + 1, -n_ : n_ + 1]) <= n_
    ferme = ndi.grey_closing(h, footprint=disque)
    palme = np.where(pres, ferme * 0.55 * (1 - d_pau / 0.06), 0)
    zp = palme > h
    h = np.where(zp, palme, h)
    col = np.where(zp[..., None], np.array(c_sang) * 0.8, col)
    dist = np.where(zp, 0.02, dist)
    return h, col, dist
