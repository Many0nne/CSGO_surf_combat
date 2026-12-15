# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 4 (#694) : mesures des cibles 1 à 7 sur les variantes (chair/F_A, chair/F_B) contre l'image et 3B
# reprise 1 (chair/C3), et planche chair4_profil.png (coupe de la paupière avant / après, profil d'un bras du bas).
#   uv run chair4_mesures.py <prefixe des rendus de face> F_A F_B   → controle/chair4_mesures.json, chair4_profil.png
# Rendus de face attendus : controle/<prefixe>_<nom>_face_centre.png (focale 300, 20 studs : 2,4 studs de large).
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
from skimage import color, morphology

import chair3a_dessin as cd

ICI = Path(__file__).parent
OUT = ICI / "controle"
LARG = 2.4  # studs couverts par le gros plan de face
BANDES = [(0.0, 0.08), (0.15, 0.25), (0.45, 0.55), (0.9, 1.1), (1.4, 1.6), (1.9, 2.1)]
CIBLE = [0.048, 0.051, 0.043, 0.045, 0.032, 0.024]  # référence transposée (3A), largeur sur l'axe
REL = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
S_IMG = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]


# Cette méthode permet de recadrer l'image redressée sur le globe au cadrage du gros plan de face (n px).
def image_face(n):
    cx, cy = REL["centre"]
    d = LARG / 2 / S_IMG
    return np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB").crop((cx - d, cy - d, cx + d, cy + d)).resize((n, n), Image.LANCZOS)).astype(float) / 255


# Cette méthode permet de lire un rendu de face sur fond sombre (comme les planches).
def rendu_face(chemin):
    im = Image.open(chemin).convert("RGBA")
    f = Image.new("RGBA", im.size, (12, 12, 14, 255))
    return np.asarray(Image.alpha_composite(f, im).convert("RGB")).astype(float) / 255


# Cette méthode permet de mesurer le liseré beige le long de 144 rayons depuis le centre (critère de 1B : beige strict
# b ≥ 0,6 a et L > 30, après la bande rouge qui borde le globe ; bordeaux franc : L < 24, ou b < 0,45 a et L < 45, sur
# 0,025 au moins) : largeur du beige, distance jusqu'au bordeaux, fondu entre les deux.
def lisere(rgb):
    n = rgb.shape[0]
    s = LARG / n
    lab = color.rgb2lab(rgb)
    rr = np.arange(0.27, 0.80, s * 0.5)
    res = []
    for th in np.radians(np.arange(0, 360, 2.5)):
        x = n / 2 + rr * np.cos(th) / s - 0.5
        y = n / 2 - rr * np.sin(th) / s - 0.5
        L_, a_, b_ = (ndi.map_coordinates(lab[..., k], [y, x], order=1) for k in range(3))
        rouge = (a_ > 16) & (L_ < 60) & (b_ < 0.6 * a_)
        beige = (b_ >= 0.6 * a_) & (L_ > 30) & (a_ > 4)
        bord = (L_ < 24) | ((b_ < 0.45 * a_) & (L_ < 45))
        i_r = np.nonzero(rouge)[0]
        if not len(i_r):
            res.append((None, None))
            continue
        k = i_r[0]
        while k < len(rr) and not beige[k]:
            k += 1
        if k >= len(rr) or rr[k] - rr[i_r[0]] > 0.15:
            res.append((None, None))
            continue
        k0, k1, trou = k, k, 0
        while k1 < len(rr) - 1 and trou <= 3:
            k1 += 1
            trou = 0 if beige[k1] else trou + 1
        fin_b = rr[k1 - trou]
        nb = int(np.ceil(0.025 / (s * 0.5)))
        j = k1
        while j < len(rr) - nb and not bord[j : j + nb].all():
            j += 1
        res.append((fin_b - rr[k0], rr[j] - rr[k0] if j < len(rr) - nb else None))
    w = np.array([r[0] if r[0] is not None else np.nan for r in res])
    wb = np.array([r[1] if r[1] is not None else np.nan for r in res])
    f = wb - w
    pc = lambda a: [round(float(np.nanpercentile(a, q)), 3) for q in (10, 50, 90)] if np.isfinite(a).any() else None
    sect = {str(a): {"beige": round(float(np.nanmedian(w[np.abs(((np.arange(144) * 2.5 - a + 180) % 360) - 180) <= 12.5])), 3)} for a in range(0, 360, 45)}
    return {"beige_p10_p50_p90": pc(w), "jusqu_au_bordeaux_p10_p50_p90": pc(wb), "fondu_p10_p50_p90": pc(f), "secteurs_beige": sect,
            "rayons_mesures": int(np.isfinite(w).sum())}


# Cette méthode permet de lire la grille d'une variante : hauteur, zones, paupière pleine, distance à son bord, repère.
def grille(nom):
    d = ICI / "chair" / nom
    g = json.loads((d / "bourrelet.json").read_text(encoding="utf-8"))
    gr = g["grille"]
    h = np.load(d / "hauteur.npy")
    z = np.load(d / "zones.npy")
    P = ndi.binary_fill_holes(ndi.binary_dilation((z == 1) | (z == 2), iterations=2))
    dist = ndi.distance_transform_edt(~P) * gr["pas"]
    UU, VV = np.meshgrid(gr["u0"] + np.arange(gr["nx"]) * gr["pas"], gr["v0"] + np.arange(gr["ny"]) * gr["pas"])
    return g, h, z, P, dist, UU, VV, gr["pas"]


# Cette méthode permet de projeter un masque de la grille sur les pixels du gros plan de face (n px).
def vers_rendu(m, UU, VV, pas, n):
    s = LARG / n
    yy, xx = np.mgrid[0:n, 0:n]
    u, v = (xx + 0.5 - n / 2) * s, -(yy + 0.5 - n / 2) * s
    return ndi.map_coordinates(m.astype(float), [(v - VV[0, 0]) / pas, (u - UU[0, 0]) / pas], order=0, mode="constant") > 0.5


# Cette méthode permet de mesurer la part de pixels saturés (luminance > 0,85) sur la chair de l'image et d'un rendu.
def satures(rgb, m):
    lum = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
    return round(float((lum[m] > 0.85).mean()), 4), int(m.sum())


# Cette méthode permet de relever largeur (2 × distance au bord) et hauteur médianes sur le squelette d'un masque, par
# bande de distance au bord de la paupière, et le rapport hauteur / largeur.
def bandes(F, h, dist, pas):
    sk = cd.elaguer(morphology.skeletonize(F), L=max(4, int(round(0.04 / pas))))
    dt = ndi.distance_transform_edt(F) * pas
    res = {}
    for a, b in BANDES:
        z = sk & (dist >= a) & (dist < b)
        res[f"{a}-{b}"] = {"largeur": round(float(np.median(2 * dt[z])), 4), "hauteur": round(float(np.median(h[z])), 4),
                           "hauteur_p90": round(float(np.percentile(h[z], 90)), 4)} if z.sum() > 3 else None
    z = sk & (dist > 0.05) & (dt > 0.004)
    rap = h[z] / (2 * dt[z])
    return res, {"p50": round(float(np.median(rap)), 3), "p95": round(float(np.percentile(rap, 95)), 3), "max": round(float(rap.max()), 3)}


# Cette méthode permet de mesurer les cordons à partir de leurs axes (chair4.py, axes4.npz) : largeur par bande,
# monotonie le long des bras, bouts, dernière ramification, profil du plus long bras du bas.
def axes(nom):
    a = np.load(ICI / "chair" / nom / "axes4.npz")
    uv, r, H, dp, g, reste, ar = a["uv"], a["r"], a["H"], a["dp"], a["g"], a["reste"], a["ar"]
    w = 2 * r
    res = {"largeur_axes_par_bande": {f"{x}-{y}": round(float(np.median(w[(dp >= x) & (dp < y) & (w > 0.002)])), 4) for x, y in BANDES}}
    lo, hi = np.where(g[ar[:, 0]] <= g[ar[:, 1]], ar[:, 0], ar[:, 1]), np.where(g[ar[:, 0]] <= g[ar[:, 1]], ar[:, 1], ar[:, 0])
    viol = (r[hi] > r[lo] * 1.001 + 1e-5) & (g[hi] > g[lo])
    res["remontees_le_long_des_bras"] = int(viol.sum())
    res["rapport_h_w_max"] = round(float(np.max(H[w > 0.002] / w[w > 0.002])), 3)
    deg = np.bincount(ar.ravel(), minlength=len(uv))
    bt = (deg == 1) & (dp > 0.25)
    res["bouts"] = {"nombre": int(bt.sum()), "largeur_au_bout_max": round(float(w[bt].max()), 4),
                    "hauteur_au_bout_max": round(float(H[bt].max()), 4)}
    dr = (reste > 0.04) & (reste < 0.09) & (dp > 0.3)
    res["derniere_ramification_largeur_p10_p50_p90"] = [round(float(np.percentile(w[dr], q)), 4) for q in (10, 50, 90)]
    # profil du bras du bas le plus long : du bout le plus bas vers la racine
    n = len(uv)
    L = np.hypot(*(uv[ar[:, 0]] - uv[ar[:, 1]]).T)
    A = coo_matrix((np.r_[L, L], (np.r_[ar[:, 0], ar[:, 1]], np.r_[ar[:, 1], ar[:, 0]])), shape=(n, n)).tocsr()
    racines = np.nonzero(dp < 0.03)[0]
    _, pred, src = dijkstra(A, directed=False, indices=racines, min_only=True, return_predecessors=True)
    i = int(np.argmin(np.where(bt, uv[:, 1], 9)))
    chemin = [i]
    while pred[chemin[-1]] >= 0:
        chemin.append(int(pred[chemin[-1]]))
    chemin = chemin[::-1]
    res["profil_bras_bas"] = [{"d": round(float(dp[k]), 3), "s": round(float(g[k]), 3), "largeur": round(float(w[k]), 4), "hauteur": round(float(H[k]), 4)} for k in chemin[::4]]
    return res


# Cette méthode permet de compter les sillons des fibres en travers des bras à leur base (et au milieu) : relief de la
# texture (fibres.png) relevé le long de la normale à l'axe, minima marqués.
def sillons(nom):
    d = ICI / "chair" / nom
    a = np.load(d / "axes4.npz")
    pl = json.loads((d / "plan.json").read_text(encoding="utf-8"))
    T = np.asarray(Image.open(d / "fibres.png"))[::-1, :, 0].astype(float) / 255
    uv, r, dp = a["uv"], a["r"], a["dp"]
    ar = a["ar"]
    out = {}
    for nom_z, sel in (("base (d 0,05 à 0,2, largeur 0,04 à 0,065)", (dp > 0.05) & (dp < 0.2) & (2 * r > 0.04) & (2 * r < 0.065)),
                       ("milieu (largeur 0,02 à 0,03)", (dp > 0.4) & (2 * r > 0.02) & (2 * r < 0.03)),
                       ("fin (largeur 0,008 à 0,014)", (dp > 0.4) & (2 * r > 0.008) & (2 * r < 0.014))):
        cpt = []
        for i in np.nonzero(sel)[0][::7]:
            nb = ar[(ar[:, 0] == i) | (ar[:, 1] == i)].ravel()
            nb = nb[nb != i]
            if len(nb) != 2:
                continue
            t = uv[nb[1]] - uv[nb[0]]
            t = t / max(np.linalg.norm(t), 1e-9)
            nrm = np.array([-t[1], t[0]])
            s = np.linspace(-0.85, 0.85, 60) * r[i]
            p = uv[i] + s[:, None] * nrm
            prof = ndi.map_coordinates(T, [(p[:, 1] - pl["v_min"]) / pl["pas"] - 0.5, (p[:, 0] - pl["u_min"]) / pl["pas"] - 0.5], order=1)
            prof = ndi.gaussian_filter1d(prof, 0.6)
            mn = (prof[1:-1] < prof[:-2]) & (prof[1:-1] < prof[2:])
            k = 0
            for j in np.nonzero(mn)[0] + 1:
                if min(prof[:j].max(), prof[j:].max()) - prof[j] > 0.04:
                    k += 1
            cpt.append(k)
        out[nom_z] = {"sillons_p10_p50_p90": [int(np.percentile(cpt, q)) for q in (10, 50, 90)] if cpt else None, "relevés": len(cpt)}
    return out


# Cette méthode permet de dessiner la planche : coupe de la paupière (avant / après, globe) et profil d'un bras du bas.
def planche(coupes, profils, ref_prof, etire, sortie):
    W, H, m = 1300, 620, 70
    im = Image.new("RGB", (2 * W + 20, H), (16, 16, 18))
    d = ImageDraw.Draw(im)
    f, fb = ImageFont.truetype("arial.ttf", 16), ImageFont.truetype("arialbd.ttf", 20)

    def repere(x0, xmin, xmax, ymax, pasx, pasy, tx, ty):
        X = lambda x: x0 + m + (x - xmin) / (xmax - xmin) * (W - 2 * m)
        Y = lambda y: H - m - y / ymax * (H - 2 * m)
        for x in np.arange(xmin, xmax + 1e-6, pasx):
            d.line([X(x), Y(0), X(x), Y(ymax)], fill=(45, 45, 50))
            d.text((X(x) - 12, Y(0) + 6), f"{x:.2f}".rstrip("0").rstrip("."), fill=(200, 200, 200), font=f)
        for y in np.arange(0, ymax + 1e-6, pasy):
            d.line([X(xmin), Y(y), X(xmax), Y(y)], fill=(45, 45, 50))
            d.text((x0 + 6, Y(y) - 8), f"{y:.2f}", fill=(200, 200, 200), font=f)
        d.text((x0 + m, 14), ty, fill=(255, 235, 0), font=fb)
        d.text((x0 + W // 2 - 150, H - 30), tx, fill=(200, 200, 200), font=f)
        return X, Y

    def courbe(X, Y, pts, c, w=3, tirets=False):
        pts = [p for p in pts if p is not None]
        for i, (p, q) in enumerate(zip(pts[:-1], pts[1:])):
            if not (tirets and i % 2):
                d.line([X(p[0]), Y(p[1]), X(q[0]), Y(q[1])], fill=c, width=w)

    def legende(x0, items):
        for i, (t, c) in enumerate(items):
            d.rectangle([x0 + W - 430, 50 + i * 24, x0 + W - 412, 66 + i * 24], fill=c)
            d.text((x0 + W - 404, 48 + i * 24), t, fill=(255, 255, 255), font=f)

    # coupe horizontale à v = 0, côté droit : globe, puis paupière
    X, Y = repere(0, 0.25, 0.65, 0.40, 0.05, 0.05, "u (studs) depuis le centre de l'œil, coupe horizontale à v = 0",
                  "coupe de la paupière (côté droit) : hauteur au-dessus de la face")
    uu = np.linspace(0.25, 0.37, 60)
    courbe(X, Y, list(zip(uu, np.sqrt(np.clip(0.37 ** 2 - uu ** 2, 0, None)))), (120, 120, 130), 2, True)
    cols = [(150, 150, 160), (255, 60, 200), (60, 200, 255)]
    for (t, (u, h)), c in zip(coupes, cols):
        u, h = np.array(u), np.array(h)
        k = (u >= 0.25) & (u <= 0.65)
        courbe(X, Y, list(zip(u[k], h[k])), c)
    legende(0, [(f"{t}", c) for (t, _), c in zip(coupes, cols)] + [("globe (R 0,37)", (120, 120, 130))])
    # profil d'un bras du bas
    x0 = W + 20
    X, Y = repere(x0, 0.0, 2.6, 0.14, 0.2, 0.02, "distance au bord de la paupière (studs)", "bras du bas : largeur (trait plein) et hauteur (tirets) sur l'axe")
    courbe(X, Y, [(p["d"] * etire, p["largeur"]) if p else None for p in ref_prof], (230, 230, 230), 2, True)
    courbe(X, Y, [((a + b) / 2, c) for (a, b), c in zip(BANDES, CIBLE)], (255, 235, 0), 3)
    for (t, pr), c in zip(profils, cols):
        courbe(X, Y, [(p["d"], p["largeur"]) for p in pr], c)
        courbe(X, Y, [(p["d"], p["hauteur"]) for p in pr], c, 2, True)
    legende(x0, [("cible : référence transposée (3A)", (255, 235, 0)), ("dessin 3A, bras du bas (distance étirée)", (230, 230, 230))]
            + [(t, c) for (t, _), c in zip(profils, cols)])
    im.save(OUT / sortie)


def main():
    pref = sys.argv[1]
    noms = sys.argv[2:]
    tout = {"image": {}, "C3 (3B reprise 1)": {}}
    n = 600
    ref = image_face(n)
    tout["image"]["lisere"] = lisere(ref)
    m_img = np.load(OUT / "chair3a_dessin.npy")
    cx, cy = REL["centre"]
    d = LARG / 2 / S_IMG
    mi = Image.fromarray(m_img.astype(np.uint8) * 255).crop((cx - d, cy - d, cx + d, cy + d)).resize((n, n), Image.NEAREST)
    mi = np.asarray(mi) > 127
    yy, xx = np.mgrid[0:n, 0:n]
    rr = np.hypot(xx + 0.5 - n / 2, yy + 0.5 - n / 2) * LARG / n
    mi &= rr > 0.36  # hors du globe et de sa bande rouge
    tout["image"]["satures"] = satures(ref, mi)
    coupes, profils = [], []
    for nom in ["C3"] + noms:
        cle = "C3 (3B reprise 1)" if nom == "C3" else nom
        g, h, z, P, dist, UU, VV, pas = grille(nom)
        tout.setdefault(cle, {})
        pose = json.loads((ICI / "chair" / nom / "pose.json").read_text(encoding="utf-8"))
        tout[cle]["triangles"] = pose["triangles"]
        tout[cle]["debattement_max_sans_contact"] = pose["debattement_deg"]
        tout[cle]["paupiere_h_max"] = g["h_crete_max"]
        tout[cle]["paupiere_largeur_p10_p50_p90"] = g["largeur_paupiere_p10_p50_p90"]
        coupes.append((cle, (g["coupe_u"]["u"], g["coupe_u"]["h"])))
        rend = OUT / (f"chair3br1_C3_face_centre.png" if nom == "C3" else f"{pref}_{nom}_face_centre.png")
        if rend.exists():
            rgb = rendu_face(rend)
            if rgb.shape[0] != n:
                rgb = np.asarray(Image.fromarray((rgb * 255).astype(np.uint8)).resize((n, n), Image.LANCZOS)).astype(float) / 255
            tout[cle]["lisere"] = lisere(rgb)
            chair = vers_rendu((h > 0.0015) & (z != 1), UU, VV, pas, n) & (rr > 0.36)
            tout[cle]["satures"] = satures(rgb, chair)
        F = (h > 0.003) & ~P
        tout[cle]["masse_par_bande"], tout[cle]["masse_rapport_h_w"] = bandes(F, h, dist, pas)
        if nom != "C3":
            cord = np.load(ICI / "chair" / nom / "cordons.npy") & ~P
            tout[cle]["cordons_par_bande"], tout[cle]["cordons_rapport_h_w"] = bandes(cord, h, dist, pas)
            tout[cle]["axes"] = axes(nom)
            tout[cle]["sillons"] = sillons(nom)
            mv = ICI / "chair" / nom / "microveines.json"
            if mv.exists():
                tout[cle]["microveines"] = {k: v for k, v in json.loads(mv.read_text(encoding="utf-8")).items() if k != "details"}
            pr = tout[cle]["axes"]["profil_bras_bas"]
            # profil : distance au bord de la paupière croissante (on garde le maximum courant pour un tracé lisible)
            profils.append((f"{nom} (largeur, hauteur)", pr))
    # référence du dessin 3A (bras du bas), comme chair3b_mesures
    import chair_plan as cp
    import chair3b_mesures as cm

    m = np.load(OUT / "chair3a_dessin.npy")
    Pr, dr = cd.paupiere_ref(m.shape)
    yyr = np.mgrid[0 : m.shape[0], 0 : m.shape[1]][0]
    ref_prof = cm.profil(m & ~Pr, None, dr, cd.S, yyr > cd.CY + 0.55 / cd.S)
    etire = cp.transposeur()[1]["kz_bas"]
    c3 = json.loads((OUT / "chair3br1_mesures.json").read_text(encoding="utf-8"))["profil_bras_du_bas"]
    profils.insert(0, ("3B reprise 1 (bandes, tous les bras du bas)", [p for p in c3 if p]))
    planche(coupes, profils, ref_prof, etire, "chair4_profil.png")
    (OUT / "chair4_mesures.json").write_text(json.dumps(tout, ensure_ascii=False, indent=1), encoding="utf-8")
    court = {k: {kk: vv for kk, vv in v.items() if kk not in ("masse_par_bande",)} for k, v in tout.items()}
    print(json.dumps(court, ensure_ascii=False, indent=1)[:12000])


if __name__ == "__main__":
    main()
