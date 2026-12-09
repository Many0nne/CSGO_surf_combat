# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 0 (#694) : relevé de la chair sur l'image redressée. Aucune géométrie.
# Entrées : controle/reference_redressee.png, controle/masque_redresse.npy, controle/releve.json.
# Sorties (controle/) : chair0_releve.json (contours, axes, cotes), chair0_masque.npy, chair0_traces_x4.png
# (+ recadrages chair0_x4_oeil.png, chair0_x4_haut.png, chair0_x4_bas.png).
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import color, morphology

ICI = Path(__file__).parent
OUT = ICI / "controle"
N_ANG = 144  # rayons du relevé polaire (tous les 2,5°)
R_MAX = 125  # px, portée du relevé polaire


# Cette méthode permet de charger l'image redressée, la silhouette et le repère (échelle, axe, centre de l'iris).
def charger():
    im = np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(np.float64) / 255.0
    sil = np.load(OUT / "masque_redresse.npy")
    rep = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]
    return im, sil, rep


# Cette méthode permet de tirer le masque de la chair (rouge contre le gris de la pierre) : seuil strict près de l'œil,
# où un halo rosé teinte la pierre et boucherait les trous de la couronne, seuil souple au loin pour les veines fines.
def masque_chair(lab, sil, c):
    a, b = lab[..., 1], lab[..., 2]
    H, W = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.hypot(xx - c[0], yy - c[1])
    zone = ndi.binary_dilation(sil, iterations=3)
    pres = (a > 8.0) & (a - 0.5 * b > 6.0)
    loin = (a > 6.0) & (a - 0.5 * b > 4.0)
    m = zone & np.where(r < 150, pres, loin)
    m = ndi.binary_closing(m, iterations=1)  # reflets blancs sur les veines
    lab_, n = ndi.label(m, structure=np.ones((3, 3)))
    if n:
        principal = lab_[int(c[1]) - 70, int(c[0])] or np.bincount(lab_[m]).argmax()
        tailles = np.bincount(lab_.ravel())
        garde = np.isin(lab_, [k for k in range(1, n + 1) if k == principal or tailles[k] >= 40])
        m &= garde
    return m, r


# Cette méthode permet de lire, sur chaque rayon partant du centre du globe, les limites sclère / gouttière / lèvre /
# pli : la sclère est claire et peu rouge, la gouttière sombre et rouge, la lèvre claire et jaune (b fort), le pli rouge.
def releve_polaire(lab, c):
    L, a, b = (ndi.gaussian_filter(lab[..., k], 0.7) for k in range(3))
    rs = np.arange(20, R_MAX, 0.5)
    res = []
    for i in range(N_ANG):
        t = 2 * math.pi * i / N_ANG
        xs, ys = c[0] + rs * math.cos(t), c[1] - rs * math.sin(t)
        pl, pa, pb = (ndi.map_coordinates(v, [ys, xs], order=1) for v in (L, a, b))
        # fin de la sclère : le rouge du bord atteint 80 % de son maximum (côté ombre, la sclère est déjà rosée)
        fen = (rs > 30) & (rs < 62)
        a_max = pa[fen].max()
        i_scl = next((k for k in range(len(rs)) if rs[k] > 30 and pa[k] >= 0.8 * a_max), None)
        if i_scl is None:
            res.append(None)
            continue
        # gouttière : premier creux sombre après la sclère ; lèvre : première plage claire et jaune après ce creux
        i_g = next((k for k in range(i_scl, len(rs) - 4) if pl[k] < 26), i_scl)
        beige = (pl > 35) & (pb > 7.0) & (pa < 26)
        i_in = next((k for k in range(i_g + 1, len(rs) - 4) if beige[k : k + 4].all()), None)
        if i_in is None or rs[i_in] > 100:
            res.append({"scl": float(rs[i_scl])})
            continue
        # bord extérieur de la lèvre : la clarté retombe sous 60 % de son maximum (pli plus sombre et plus rouge)
        i_pic = i_in + int(np.argmax(pl[i_in : i_in + 30]))
        i_out = next((k for k in range(i_pic, len(rs) - 2) if pl[k] < 0.6 * pl[i_pic]), len(rs) - 1)
        # creux le plus sombre entre sclère et lèvre (fond de la gouttière)
        seg = pl[i_scl:i_in]
        # fin du pli extérieur : la chair rouge s'arrête (a < 8) ou la pierre commence
        i_pli = next((k for k in range(i_out, len(rs) - 2) if (pa[k : k + 2] < 8).all()), len(rs) - 1)
        res.append(
            {
                "scl": float(rs[i_scl]),
                "in": float(rs[i_in]),
                "out": float(rs[i_out]),
                "pli": float(rs[i_pli]),
                "L_gouttiere": float(seg.min()) if len(seg) else None,
                "L_levre": float(pl[i_in:i_out].max()),
            }
        )
    return res


# Cette méthode permet de lisser une série angulaire (médiane circulaire) en ignorant les rayons sans mesure.
def lisse_circ(v, k=5):
    v = np.asarray(v, float)
    n = len(v)
    out = np.empty(n)
    for i in range(n):
        w = v[[(i + j) % n for j in range(-k, k + 1)]]
        w = w[np.isfinite(w)]
        out[i] = np.median(w) if len(w) else np.nan
    return out


# Cette méthode permet d'extraire du squelette un graphe (nœuds = bouts et fourches, branches = suites de pixels).
def graphe(sk):
    H, W = sk.shape
    pts = set(zip(*np.nonzero(sk)))
    vois = lambda p: [(p[0] + dy, p[1] + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if (dy or dx) and (p[0] + dy, p[1] + dx) in pts]
    deg = {p: len(vois(p)) for p in pts}
    noeuds = {p for p, d in deg.items() if d != 2}
    branches, vus = [], set()
    for n0 in noeuds:
        for q in vois(n0):
            if (n0, q) in vus:
                continue
            ch = [n0, q]
            vus.add((n0, q))
            while ch[-1] not in noeuds:
                nx = [v for v in vois(ch[-1]) if v != ch[-2]]
                if not nx:
                    break
                ch.append(nx[0])
            vus.add((ch[-1], ch[-2]))
            branches.append(ch)
    return noeuds, deg, branches


# Cette méthode permet de lisser une polyligne de pixels (moyenne glissante, bouts fixes) et de la rééchantillonner.
def lisser(ch, sigma=2.0, pas=3):
    p = np.array(ch, float)
    if len(p) > 4:
        q = ndi.gaussian_filter1d(p, sigma, axis=0, mode="nearest")
        q[0], q[-1] = p[0], p[-1]
        p = q
    return p[:: max(1, pas)].tolist() + ([p[-1].tolist()] if (len(p) - 1) % pas else [])


def main():
    im, sil, rep = charger()
    s = rep["s"]
    lab = color.rgb2lab(ndi.gaussian_filter(im, (0.5, 0.5, 0)))
    ci = rep["iris_c"]

    # 1. centre du globe : centre de la sclère visible (l'iris de l'image regarde légèrement de côté)
    pol0 = releve_polaire(lab, ci)
    ang = np.array([2 * math.pi * i / N_ANG for i in range(N_ANG)])
    scl = np.array([p["scl"] if p else np.nan for p in pol0])
    ok = np.isfinite(scl)
    cg = [ci[0] + float(np.mean(scl[ok] * np.cos(ang[ok]))) * 2, ci[1] - float(np.mean(scl[ok] * np.sin(ang[ok]))) * 2]
    pol = releve_polaire(lab, cg)
    col = lambda k: lisse_circ([p.get(k, np.nan) if p else np.nan for p in pol], 4)
    r_scl, r_in, r_out, r_pli = col("scl"), col("in"), col("out"), col("pli")

    # 2. masque de la chair, trous de la couronne
    m, r = masque_chair(lab, sil, cg)
    H, W = m.shape
    np.save(OUT / "chair0_masque.npy", m)
    trous_lab, nt = ndi.label(~m)
    trous = []
    for k in range(1, nt + 1):
        z = trous_lab == k
        aire = int(z.sum())
        if aire < 6 or aire > 1500:
            continue
        ys, xs = np.nonzero(z)
        d = float(np.hypot(xs.mean() - cg[0], ys.mean() - cg[1]))
        if 45 < d < 170:
            trous.append({"x": float(xs.mean()), "y": float(ys.mean()), "aire_px": aire, "d_centre_studs": round(d * s, 3),
                          "diam_studs": round(2 * math.sqrt(aire / math.pi) * s, 3)})

    # 3. veines : chair hors du disque de l'amande, squelette, graphe, largeurs
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W]
    th = np.arctan2(-(yy - cg[1]), xx - cg[0]) % (2 * math.pi)
    idx = (th / (2 * math.pi) * N_ANG).astype(int) % N_ANG
    amande = r <= np.nan_to_num(r_out, nan=70.0)[idx] + 1.0  # disque œil + lèvre
    dist = ndi.distance_transform_edt(m)
    sk = morphology.skeletonize(m & ~amande)
    noeuds, deg, branches = graphe(sk)
    # élagage : barbes courtes (bout libre, moins de 7 px), deux passes
    for _ in range(2):
        garde = np.zeros_like(sk)
        for ch in branches:
            libre = deg[ch[0]] == 1 or deg[ch[-1]] == 1
            if libre and len(ch) < 7:
                continue
            for p in ch:
                garde[p] = True
        sk = morphology.skeletonize(garde)
        noeuds, deg, branches = graphe(sk)
    axes = []
    for ch in branches:
        if len(ch) < 4:
            continue
        w = np.array([2 * dist[p] for p in ch])
        d = np.array([r[p] for p in ch])
        if d[0] > d[-1]:
            ch, w, d = ch[::-1], w[::-1], d[::-1]
        axes.append({"pts": [[x, y] for y, x in lisser(ch)], "larg_px": [float(w[0]), float(np.median(w)), float(w[-1])],
                     "d0": float(d[0]), "d1": float(d[-1]), "bout_libre": bool(deg[tuple(ch[-1])] == 1), "n": len(ch)})
    # fourches : les pixels de jonction voisins comptent pour une seule fourche ; zone des racines exclue (cuir du manche)
    y_rac = rep["y_jonction"] + 25
    jl, nj = ndi.label(np.isin(np.arange(H * W).reshape(H, W), [p[0] * W + p[1] for p in noeuds if deg[p] >= 3]), structure=np.ones((3, 3)))
    fourches = [tuple(int(round(v)) for v in c_) for c_ in ndi.center_of_mass(jl > 0, jl, range(1, nj + 1))]
    fourches = [p for p in fourches if p[0] > y_rac]
    axes = [a for a in axes if min(y for _, y in a["pts"]) > y_rac]
    bouts = [p for p in noeuds if deg[p] == 1 and p[0] > y_rac]

    # 4. cotes
    def stat(v):
        v = v[np.isfinite(v)]
        return [round(float(np.percentile(v, q)) * s, 3) for q in (10, 50, 90)]

    def diam(v, a_deg):  # diamètre le long d'une direction (moyenne ±7,5°)
        i0 = int(round(a_deg / 360 * N_ANG))
        f = lambda i: np.nanmean(v[[(i + j) % N_ANG for j in range(-3, 4)]])
        return round(float(f(i0) + f(i0 + N_ANG // 2)) * s, 3)

    quadr = {"haut_droite": (0, 90), "haut_gauche": (90, 180), "bas_gauche": (180, 270), "bas_droite": (270, 360)}
    xa = rep["x_axe"]
    par_q = {}
    for nom, (a0, a1) in quadr.items():
        sel = lambda x, y: a0 <= (math.degrees(math.atan2(-(y - cg[1]), x - cg[0])) % 360) < a1
        # troncs : branches qui traversent le cercle à 0,62 stud du centre (juste hors de la couronne)
        rc = 0.62 / s
        tr = [a for a in axes if a["d0"] < rc <= a["d1"] and sel(*a["pts"][len(a["pts"]) // 2])]
        fo = [p for p in fourches if r[p] > rc and sel(p[1], p[0])]
        bo = [p for p in bouts if r[p] > rc and sel(p[1], p[0])]
        par_q[nom] = {"troncs_a_0,62": len(tr), "fourches": len(fo), "bouts": len(bo),
                      "portee_max_studs": round(max([r[p] for p in bo], default=0) * s, 3)}
    ys_, xs_ = np.nonzero(m & sil & (np.arange(H)[:, None] > y_rac))
    # portées relatives aux bords : bord de la silhouette à la hauteur du point extrême
    def bord(y, cote):
        xs_l = np.nonzero(sil[int(y)])[0]
        return float(xs_l.min() if cote < 0 else xs_l.max())

    ig, id_ = int(np.argmin(xs_)), int(np.argmax(xs_))
    larg = {"tous": [], "loin": []}
    for a in axes:
        larg["tous"].append(a["larg_px"][1])
    cotes = {
        "centre_globe_px": [round(cg[0], 2), round(cg[1], 2)],
        "centre_globe_ecart_iris_studs": [round((cg[0] - ci[0]) * s, 3), round(-(cg[1] - ci[1]) * s, 3)],
        "centre_globe_ecart_axe_studs": round((cg[0] - xa) * s, 3),
        "sclere_visible_larg_haut_studs": [diam(r_scl, 0), diam(r_scl, 90)],
        "ouverture_levre_larg_haut_studs": [diam(r_in, 0), diam(r_in, 90)],
        "levre_ext_larg_studs": diam(r_out, 0),
        "gouttiere_largeur_p10_p50_p90_studs": stat(r_in - r_scl),
        "levre_largeur_p10_p50_p90_studs": stat(r_out - r_in),
        "pli_largeur_p10_p50_p90_studs": stat(r_pli - r_out),
        "trous_couronne": len(trous),
        "trous_diam_studs_min_med_max": [min(t["diam_studs"] for t in trous), float(np.median([t["diam_studs"] for t in trous])),
                                         max(t["diam_studs"] for t in trous)] if trous else None,
        "trous_distance_centre_studs_min_max": [min(t["d_centre_studs"] for t in trous), max(t["d_centre_studs"] for t in trous)] if trous else None,
        "par_quadrant": par_q,
        "portee_gauche_studs": round((cg[0] - xs_[ig]) * s, 3),
        "portee_gauche_reste_au_bord_studs": round((xs_[ig] - bord(ys_[ig], -1)) * s, 3),
        "portee_droite_studs": round((xs_[id_] - cg[0]) * s, 3),
        "portee_droite_reste_au_bord_studs": round((bord(ys_[id_], 1) - xs_[id_]) * s, 3),
        "portee_haut_veines_studs": round((cg[1] - ys_.min()) * s, 3),
        "portee_bas_studs": round((ys_.max() - cg[1]) * s, 3),
        "portee_bas_fraction_oeil_pointe_image": round((ys_.max() - cg[1]) / (rep["y_bot"] - cg[1]), 3),
        "fourches_total": len(fourches), "bouts_total": len(bouts), "branches_total": len(axes),
    }
    # largeurs des veines selon la distance au centre (px → studs)
    bandes = [(0.5, 0.8), (0.8, 1.2), (1.2, 1.8), (1.8, 3.5)]
    lw = {}
    skp = np.nonzero(sk)
    for b0, b1 in bandes:
        sel = (r[skp] * s >= b0) & (r[skp] * s < b1)
        v = 2 * dist[skp][sel]
        lw[f"{b0}-{b1}"] = [round(float(np.percentile(v, q)) * s, 3) for q in (10, 50, 90)] if len(v) else None
    cotes["veines_largeur_p10_p50_p90_studs_par_distance"] = lw
    # largeur au bout : 4 px avant le bout libre
    lb = [a["larg_px"][2] for a in axes if a["bout_libre"]]
    cotes["veines_largeur_aux_bouts_studs_med"] = round(float(np.median(lb)) * s, 3) if lb else None

    # couleurs médianes par zone (RVB 0-255 de l'image, non linéarisées) et largeur des cordons à la sortie de l'amande
    rvb = lambda z: [int(v) for v in np.round(np.median(im[z], axis=0) * 255)] if z.any() else None
    rin, rout, rscl = (np.nan_to_num(v, nan=1e9)[idx] for v in (r_in, r_out, r_scl))
    cotes["rvb"] = {
        "sclere": rvb((r > 27) & (r < rscl - 2)),
        "gouttiere": rvb((r > rscl + 2) & (r < rin - 1)),
        "gouttiere_fond_p10": [int(v) for v in np.round(np.percentile(im[(r > rscl + 2) & (r < rin - 1)], 10, axis=0) * 255)],
        "levre": rvb((r >= rin + 1) & (r <= rout - 1)),
        "levre_reflets_p90": [int(v) for v in np.round(np.percentile(im[(r >= rin + 1) & (r <= rout - 1)], 90, axis=0) * 255)],
        "pli": rvb((r > rout + 1) & (r < rout + 0.06 / s) & m),
        "cordons_0,55-0,8": rvb(m & ~amande & (r * s > 0.55) & (r * s < 0.8)),
        "veines_1,0-1,6": rvb(m & (r * s > 1.0) & (r * s < 1.6) & (yy > y_rac)),
        "veines_au_dela_1,6": rvb(m & (r * s >= 1.6) & (yy > y_rac)),
        "veines_reflets_p95": [int(v) for v in np.round(np.percentile(im[m & (r * s > 1.0) & (yy > y_rac)], 95, axis=0) * 255)],
        "pierre_du_plat": rvb(sil & ~ndi.binary_dilation(m, iterations=4) & (r * s > 0.6) & (r * s < 1.6) & (yy > y_rac)),
    }
    sortie = (r[skp] > rout[skp] + 2) & (r[skp] < rout[skp] + 10)
    v = 2 * dist[skp][sortie]
    cotes["cordons_largeur_a_la_sortie_p10_p50_p90_studs"] = [round(float(np.percentile(v, q)) * s, 3) for q in (10, 50, 90)]
    cotes["cordons_nombre_a_la_sortie"] = int(ndi.label(sk & (np.abs(r - (rout + 6)) < 1.0), structure=np.ones((3, 3)))[1])
    rel = {"cotes": cotes, "centre": cg, "angles_deg": (np.degrees(ang)).round(2).tolist(),
           "r_scl": np.round(r_scl, 2).tolist(), "r_in": np.round(r_in, 2).tolist(), "r_out": np.round(r_out, 2).tolist(),
           "r_pli": np.round(r_pli, 2).tolist(), "trous": trous, "axes": axes,
           "fourches": [[int(p[1]), int(p[0])] for p in fourches], "bouts": [[int(p[1]), int(p[0])] for p in bouts]}
    (OUT / "chair0_releve.json").write_text(json.dumps(rel, ensure_ascii=False, indent=1).replace("NaN", "null"), encoding="utf-8")
    print(json.dumps(cotes, ensure_ascii=False, indent=1))

    # 5. tracés sur l'image ×4
    K = 4
    x0, y0, x1, y1 = 250, 210, 630, 870
    base = Image.fromarray((im * 255).astype(np.uint8)).crop((x0, y0, x1, y1))
    base = base.resize((base.width * K, base.height * K), Image.LANCZOS)
    tr = base.copy()
    d = ImageDraw.Draw(tr)
    P = lambda x, y: ((x - x0 + 0.5) * K, (y - y0 + 0.5) * K)

    def contour(rr, coul, w=2):
        pts = [P(cg[0] + rr[i] * math.cos(ang[i]), cg[1] - rr[i] * math.sin(ang[i])) for i in range(N_ANG) if np.isfinite(rr[i])]
        d.line(pts + pts[:1], fill=coul, width=w)

    for a in axes:
        w = max(1, int(round(a["larg_px"][1] * K * 0.35)))
        d.line([P(x, y) for x, y in a["pts"]], fill=(0, 255, 255), width=min(w, 5), joint="curve")
    for x, y in rel["fourches"]:
        X, Y = P(x, y)
        d.ellipse([X - 4, Y - 4, X + 4, Y + 4], outline=(255, 255, 0), width=2)
    for t in trous:
        X, Y = P(t["x"], t["y"])
        d.rectangle([X - 5, Y - 5, X + 5, Y + 5], outline=(0, 255, 0), width=2)
    contour(r_scl, (255, 255, 255))
    contour(r_in, (255, 160, 0), 3)
    contour(r_out, (255, 60, 60), 3)
    contour(r_pli, (255, 0, 255))
    X, Y = P(*cg)
    d.line([X - 10, Y, X + 10, Y], fill=(255, 255, 255), width=2)
    d.line([X, Y - 10, X, Y + 10], fill=(255, 255, 255), width=2)
    try:
        f = ImageFont.truetype("arialbd.ttf", 22)
    except OSError:
        f = ImageFont.load_default()
    leg = [("sclère visible", (255, 255, 255)), ("ouverture de la lèvre", (255, 160, 0)), ("bord extérieur de la lèvre", (255, 60, 60)),
           ("fin du pli / de la chair", (255, 0, 255)), ("axes des veines (squelette lissé)", (0, 255, 255)),
           ("fourches", (255, 255, 0)), ("trous de la couronne", (0, 255, 0))]
    for i, (t, c_) in enumerate(leg):
        d.rectangle([8, 8 + i * 28, 28, 28 + i * 28], fill=c_)
        d.text((36, 6 + i * 28), t, fill=(255, 255, 255), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    pl = Image.new("RGB", (base.width * 2 + 12, base.height), (0, 0, 0))
    pl.paste(base, (0, 0))
    pl.paste(tr, (base.width + 12, 0))
    pl.save(OUT / "chair0_traces_x4.png")
    for nom, (a0, b0, a1, b1) in {"oeil": (340, 410, 540, 620), "haut": (270, 215, 610, 440), "bas": (290, 600, 600, 860)}.items():
        g = pl.crop(((a0 - x0) * K, (b0 - y0) * K, (a1 - x0) * K, (b1 - y0) * K))
        dr = pl.crop((base.width + 12 + (a0 - x0) * K, (b0 - y0) * K, base.width + 12 + (a1 - x0) * K, (b1 - y0) * K))
        o = Image.new("RGB", (g.width * 2 + 8, g.height))
        o.paste(g, (0, 0))
        o.paste(dr, (g.width + 8, 0))
        o.save(OUT / f"chair0_x4_{nom}.png")
    print(OUT / "chair0_traces_x4.png", pl.size)


if __name__ == "__main__":
    main()
