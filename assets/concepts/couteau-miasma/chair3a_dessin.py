# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 3A (#694) : dessin de la référence en formes pleines (paupière + bras + veines, une seule forme, trous
# compris), sans géométrie. Base : chroma rouge (a* − 0,3 b*) seuillé par hystérésis et relié à la paupière ; puis
# corrections tracées à la main (chair3a_corrections.json, en px de l'image redressée : traits avec largeur, polygones
# d'ajout et de retrait). Sorties : contours en studs, planches, mesures, transposition sur notre lame.
#   uv run chair3a_dessin.py [planches|mesures|transpose|tout]
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from skimage import color, filters, measure, morphology

ICI = Path(__file__).parent
OUT = ICI / "controle"
CORR = ICI / "chair3a_corrections.json"
S = json.loads((OUT / "releve.json").read_text(encoding="utf-8"))["repere"]["s"]
REL = json.loads((OUT / "chair0_releve.json").read_text(encoding="utf-8"))
CX, CY = REL["centre"]
BAS, HAUT = 5.5, 8.5  # seuils de l'hystérésis sur le chroma rouge
RELATIF, FEN = 0.5, 9  # chair = au moins RELATIF × le chroma max voisin (FEN px) : creux entre deux cordons exclus
L_REFLET = 48  # trou enfermé plus clair que ça (L* moyen) = reflet sur la chair, rebouché


# Cette méthode permet de lire l'image redressée (RVB 0-1).
def image():
    return np.asarray(Image.open(OUT / "reference_redressee.png").convert("RGB")).astype(float) / 255


# Cette méthode permet de calculer le chroma rouge (a* − 0,3 b*, légèrement lissé), qui sépare la chair de la pierre
# grise, même dans l'ombre.
def chroma():
    lab = color.rgb2lab(ndi.gaussian_filter(image(), (0.7, 0.7, 0)))
    return lab[..., 1] - 0.3 * lab[..., 2]


# Cette méthode permet de lire un rayon relevé (r_in, r_out, r_pli) en px pour chaque pixel, selon son angle autour du
# centre du globe.
def rayon_releve(cle, shape):
    H, W = shape
    yy, xx = np.mgrid[0:H, 0:W]
    th = np.arctan2(-(yy - CY), xx - CX) % (2 * np.pi)
    r = np.array([v if v is not None else np.nan for v in REL[cle]], float)
    N = len(r)
    t = th / (2 * np.pi) * N
    i0 = np.floor(t).astype(int) % N
    f = t - np.floor(t)
    return r[i0] * (1 - f) + r[(i0 + 1) % N] * f, np.hypot(xx - CX, yy - CY)


# Cette méthode permet de rasteriser un trait tracé à la main (points x, y, largeur en px) en capsules à rayon
# interpolé, après un lissage Catmull-Rom des points.
def trait(m, pts):
    p = np.asarray(pts, float)
    if len(p) >= 3:
        q = [p[0]]
        ext = np.vstack([p[0], p, p[-1]])
        for i in range(1, len(ext) - 2):
            a, b, c, d = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
            for t in np.linspace(0, 1, 6)[1:]:
                q.append(0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3))
        p = np.array(q)
    H, W = m.shape
    for (x0, y0, w0), (x1, y1, w1) in zip(p[:-1], p[1:]):
        r = max(w0, w1) / 2 + 1
        xa, xb = int(max(0, min(x0, x1) - r)), int(min(W - 1, max(x0, x1) + r)) + 1
        ya, yb = int(max(0, min(y0, y1) - r)), int(min(H - 1, max(y0, y1) + r)) + 1
        yy, xx = np.mgrid[ya:yb, xa:xb] + 0.5
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy or 1e-9
        t = np.clip(((xx - x0) * dx + (yy - y0) * dy) / L2, 0, 1)
        d = np.hypot(xx - (x0 + t * dx), yy - (y0 + t * dy))
        m[ya:yb, xa:xb] |= d <= (w0 + t * (w1 - w0)) / 2


# Cette méthode permet de remplir un polygone (px) dans un masque.
def polygone(shape, pts):
    im = Image.new("L", (shape[1], shape[0]), 0)
    ImageDraw.Draw(im).polygon([tuple(p) for p in pts], fill=1)
    return np.asarray(im).astype(bool)


# Cette méthode permet de remplir une ellipse (centre et rayons en px) dans un masque.
def ellipse(shape, el):
    yy, xx = np.mgrid[0 : shape[0], 0 : shape[1]] + 0.5
    (cx, cy), (rx, ry) = el["c"], el["r"]
    return ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2 <= 1


# Cette méthode permet de calculer le masque brut : chroma seuillé par hystérésis, globe retiré, anneau de la paupière
# (r_in → r_pli) rempli, et seule la forme reliée à la paupière gardée ; trous de moins de 6 px bouchés (bruit).
def masque_brut():
    c = chroma()
    m = filters.apply_hysteresis_threshold(c, BAS, HAUT) & (c > RELATIF * ndi.maximum_filter(c, size=FEN))
    r_in, r = rayon_releve("r_in", c.shape)
    r_pli, _ = rayon_releve("r_pli", c.shape)
    anneau = (r >= r_in - 0.5) & (r <= r_pli)
    m = (m & (r >= r_in - 0.5)) | anneau
    m = ndi.binary_opening(m, iterations=1) | anneau
    return m, anneau, r < r_in - 0.5


# Cette méthode permet de calculer le dessin final : masque brut, corrections à la main (ajouts puis retraits), une
# seule forme reliée à la paupière, contour adouci au demi-pixel.
def rasteriser(corrections=True):
    m, anneau, globe = masque_brut()
    if corrections and CORR.exists():
        cor = json.loads(CORR.read_text(encoding="utf-8"))
        for t in cor.get("traits", []):
            trait(m, t["p"])
        for pg in cor.get("ajouts", []):
            m |= polygone(m.shape, pg["p"])
        for el in cor.get("ajouts_ellipses", []):
            m |= ellipse(m.shape, el)
        for pg in cor.get("retraits", []):
            m &= ~polygone(m.shape, pg["p"])
        for el in cor.get("retraits_ellipses", []):
            m &= ~ellipse(m.shape, el)
    m &= ~globe
    lab, _ = ndi.label(m)
    garde = np.unique(lab[anneau & m])
    m = np.isin(lab, garde[garde > 0])
    trous, n = ndi.label(~m)
    taille = np.bincount(trous.ravel())
    L = color.rgb2lab(image())[..., 0]
    clarte = ndi.mean(L, trous, np.arange(n + 1))
    fond = trous[0, 0]
    bouche = (taille < 12) | ((clarte > L_REFLET) & (taille < 400))
    bouche[0] = bouche[fond] = False
    m |= bouche[trous]
    m = ndi.gaussian_filter(m.astype(float), 0.7) > 0.5
    return m & ~globe


# Cette méthode permet de rasteriser les racines grises du haut (axes tracés à la main à l'étape 0, chair_plan.RACINES),
# avec leur largeur du départ au bout : couche à part, hors des mesures des bras.
def racines(shape):
    import chair_plan as cp

    m = np.zeros(shape, bool)
    for p, w0, w1 in cp.RACINES.values():
        n = len(p)
        trait(m, [(x, y, w0 + (w1 - w0) * i / (n - 1)) for i, (x, y) in enumerate(p)])
    return m


# Cette méthode permet de lire la paupière de la référence (disque jusqu'au pli extérieur r_pli, globe compris) et la
# distance de chaque pixel à son bord, en studs.
def paupiere_ref(shape):
    r_pli, r = rayon_releve("r_pli", shape)
    P = r <= r_pli
    return P, ndi.distance_transform_edt(~P) * S


# Cette méthode permet de lister les contours d'un masque au demi-pixel (x, y en px continus), simplifiés, avec leur
# nature (extérieur ou trou) tirée du sens de parcours.
def contours(m, tol=0.35):
    res = []
    for c in measure.find_contours(np.pad(m, 1).astype(float), 0.5):
        c = measure.approximate_polygon(c, tol)
        xy = np.stack([c[:, 1] - 1 + 0.5, c[:, 0] - 1 + 0.5], 1)
        aire = 0.5 * np.sum(xy[:-1, 0] * xy[1:, 1] - xy[1:, 0] * xy[:-1, 1])
        res.append((xy, aire))
    signe = np.sign(max(res, key=lambda t: abs(t[1]))[1])
    return [(xy, "exterieur" if np.sign(a) == signe else "trou") for xy, a in res if abs(a) > 1.5]


# Cette méthode permet de remplir des contours (px) en pair-impair : les trous restent vides.
def remplir(cs, shape):
    m = np.zeros(shape, bool)
    for xy, _ in cs:
        x0, y0 = np.floor(xy.min(0)).astype(int) - 1
        x1, y1 = np.ceil(xy.max(0)).astype(int) + 2
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, shape[1]), min(y1, shape[0])
        if x1 <= x0 or y1 <= y0:
            continue
        im = Image.new("L", (x1 - x0, y1 - y0), 0)
        ImageDraw.Draw(im).polygon([(x - x0 - 0.5, y - y0 - 0.5) for x, y in xy], fill=1)
        m[y0:y1, x0:x1] ^= np.asarray(im).astype(bool)
    return m


# Cette méthode permet d'élaguer un squelette : les barbes de moins de L px qui finissent sur une fourche sont retirées.
def elaguer(sk, L=6):
    sk = sk.copy()
    voisins = lambda s: ndi.convolve(s.astype(int), np.ones((3, 3), int), mode="constant") - s
    for _ in range(3):
        nb = voisins(sk)
        for y, x in np.argwhere(sk & (nb == 1)):
            chemin, py, px = [(y, x)], y, x
            fin_fourche = False
            while len(chemin) <= L:
                suiv = [(py + dy, px + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                        if (dy or dx) and 0 <= py + dy < sk.shape[0] and 0 <= px + dx < sk.shape[1]
                        and sk[py + dy, px + dx] and (py + dy, px + dx) not in chemin]
                if len(suiv) != 1:
                    fin_fourche = len(suiv) > 1
                    break
                py, px = suiv[0]
                if nb[py, px] >= 3:
                    fin_fourche = True
                    break
                chemin.append((py, px))
            if fin_fourche and len(chemin) <= L:
                for q in chemin:
                    sk[q] = False
        sk = morphology.skeletonize(sk)
    return sk


# Cette méthode permet de compter les bras qui croisent une courbe parallèle au bord de la paupière (distance d) :
# nombre de passages, largeur de chacun le long de la courbe (studs) et angle autour du centre de l'œil.
def passages(F, dist, d, pas, centre, y_haut=False):
    cs = measure.find_contours(dist, d)
    if not cs:
        return []
    c = max(cs, key=len)
    seg = np.hypot(*np.diff(c, axis=0).T)
    L = np.concatenate([[0], np.cumsum(seg)])
    t = np.arange(0, L[-1], 0.25)
    pts = np.stack([np.interp(t, L, c[:, 0]), np.interp(t, L, c[:, 1])])
    v = ndi.map_coordinates(F.astype(float), pts, order=0) > 0.5
    if v.all() or not v.any():
        return [{"largeur": round(float(L[-1] * pas), 3), "angle": None}] if v.all() else []
    dec = int(np.argmin(v))
    v, pts = np.roll(v, -dec), np.roll(pts, -dec, axis=1)
    res, i = [], 0
    while i < len(v):
        if v[i]:
            j = i
            while j < len(v) and v[j]:
                j += 1
            larg = (j - i) * 0.25 * pas
            if larg >= 0.008:
                yc, xc = pts[:, (i + j) // 2]
                res.append({"largeur": round(float(larg), 3), "angle": round(float(np.degrees(np.arctan2((yc - centre[1]) * (1 if y_haut else -1), xc - centre[0])) % 360), 1)})
            i = j
        else:
            i += 1
    return res


BANDES = [(0.0, 0.08), (0.15, 0.25), (0.45, 0.55), (0.9, 1.1), (1.4, 1.6), (1.9, 2.1)]
ANNEAUX = [0.0, 0.1, 0.2, 0.35, 0.5, 0.75, 1.0, 1.5, 2.0, 2.5, 3.0]


# Cette méthode permet de mesurer une forme de chair hors paupière : bras à 0,05 du bord, passages à 0,2 / 0,5 / 1,0,
# largeurs le long du squelette par distance, bouts, fourches et couverture par anneau (part de la surface disponible).
def mesurer(F, dist, dispo, pas, centre, y_haut=False):
    F = F & dispo
    sk = elaguer(morphology.skeletonize(F), L=max(4, int(round(0.04 / pas))))
    dt = ndi.distance_transform_edt(F) * pas
    nb = ndi.convolve(sk.astype(int), np.ones((3, 3), int), mode="constant") - sk
    res = {"bras_a_0,05": passages(F, dist, 0.05, pas, centre, y_haut)}
    res["nombre_bras_a_0,05"] = len(res["bras_a_0,05"])
    for d in (0.2, 0.5, 1.0, 1.5):
        p = passages(F, dist, d, pas, centre, y_haut)
        res[f"passages_a_{d}"] = {"nombre": len(p), "largeur_mediane": round(float(np.median([q["largeur"] for q in p])), 3) if p else None}
    larg = {}
    for a, b in BANDES:
        z = sk & (dist >= a) & (dist < b)
        w = 2 * dt[z]
        larg[f"{a}-{b}"] = [round(float(np.percentile(w, q)), 3) for q in (10, 50, 90)] if z.sum() > 3 else None
    res["largeur_squelette_p10_p50_p90"] = larg
    # bouts : largeur à 3 px du bout
    bouts = []
    for y, x in np.argwhere(sk & (nb == 1) & (dist > 0.1)):
        py, px, vus = y, x, {(y, x)}
        for _ in range(3):
            s_ = [(py + dy, px + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if (dy or dx) and sk[py + dy, px + dx] and (py + dy, px + dx) not in vus]
            if not s_:
                break
            py, px = s_[0]
            vus.add((py, px))
        bouts.append(2 * dt[py, px])
    res["bouts"] = {"nombre": len(bouts), "largeur_p10_p50_p90": [round(float(np.percentile(bouts, q)), 3) for q in (10, 50, 90)] if bouts else None}
    j, n = ndi.label((nb >= 3) & sk & (dist > 0.02), structure=np.ones((3, 3)))
    res["fourches"] = int(n)
    couv = {}
    for a, b in zip(ANNEAUX[:-1], ANNEAUX[1:]):
        z = dispo & (dist >= a) & (dist < b)
        couv[f"{a}-{b}"] = round(float((F & z).sum() / z.sum()), 3) if z.sum() > 50 else None
    res["couverture_par_anneau"] = couv
    res["surface_studs2"] = round(float(F.sum() * pas * pas), 3)
    return res, sk


# Cette méthode permet de poser le dessin (remplissage translucide + contour) sur une image recadrée et agrandie.
def surimpression(fond, m, cadre, k, coul=(255, 40, 200), rac=None, alpha=95):
    x0, y0, x1, y1 = cadre
    im = fond.crop(cadre).resize(((x1 - x0) * k, (y1 - y0) * k), Image.LANCZOS)
    for mm, c_, a_ in ((rac, (255, 200, 0), 70), (m, coul, alpha)):
        if mm is None:
            continue
        v = Image.fromarray((mm[y0:y1, x0:x1] * a_).astype(np.uint8)).resize(im.size, Image.NEAREST)
        im.paste(Image.new("RGB", im.size, c_), (0, 0), v)
    d = ImageDraw.Draw(im)
    for mm, c_ in ((rac, (255, 220, 0)), (m, coul)):
        if mm is None:
            continue
        for c in measure.find_contours(mm[y0:y1, x0:x1].astype(float), 0.5):
            d.line([((p[1] + 0.5) * k, (p[0] + 0.5) * k) for p in c], fill=c_, width=2)
    return im


# Cette méthode permet d'écrire un titre lisible en haut à gauche d'une image.
def titre(im, t, y=8, taille=24):
    f = ImageFont.truetype("arialbd.ttf", taille)
    ImageDraw.Draw(im).text((10, y), t, fill=(255, 235, 0), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    return im


CADRE_D = (255, 280, 625, 880)
QUADRANTS = {"haut-gauche": (265, 300, 435, 519), "haut-droite": (435, 300, 605, 519),
             "bas-gauche": (265, 519, 435, 870), "bas-droite": (435, 519, 605, 870)}


# Cette méthode permet de faire les planches du dessin : image | surimpression | aplat blanc sur noir au même cadrage,
# puis les 4 quadrants ×4.
def planches(m, rac):
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB")
    k = 2
    A = titre(ref.crop(CADRE_D).resize(((CADRE_D[2] - CADRE_D[0]) * k, (CADRE_D[3] - CADRE_D[1]) * k), Image.LANCZOS), "image redressée")
    B = titre(surimpression(ref, m, CADRE_D, k, rac=rac), "dessin (rose) + racines grises (jaune)")
    x0, y0, x1, y1 = CADRE_D
    aplat = np.zeros((y1 - y0, x1 - x0, 3), np.uint8)
    aplat[rac[y0:y1, x0:x1]] = (110, 110, 110)
    aplat[m[y0:y1, x0:x1]] = (255, 255, 255)
    C = titre(Image.fromarray(aplat).resize(A.size, Image.LANCZOS), "dessin seul (racines en gris)")
    pl = Image.new("RGB", (A.width * 3 + 16, A.height), (0, 0, 0))
    for i, p in enumerate((A, B, C)):
        pl.paste(p, (i * (A.width + 8), 0))
    pl.save(OUT / "chair3a_dessin.png")
    print(OUT / "chair3a_dessin.png", pl.size)
    k = 4
    tuiles = {n: titre(surimpression(ref, m, q, k, rac=rac, alpha=60), f"{n} ×4") for n, q in QUADRANTS.items()}
    w = tuiles["haut-gauche"].width
    h0, h1 = tuiles["haut-gauche"].height, tuiles["bas-gauche"].height
    pq = Image.new("RGB", (2 * w + 8, h0 + h1 + 8), (0, 0, 0))
    pq.paste(tuiles["haut-gauche"], (0, 0))
    pq.paste(tuiles["haut-droite"], (w + 8, 0))
    pq.paste(tuiles["bas-gauche"], (0, h0 + 8))
    pq.paste(tuiles["bas-droite"], (w + 8, h0 + 8))
    pq.save(OUT / "chair3a_dessin_quadrants.png")
    print(OUT / "chair3a_dessin_quadrants.png", pq.size)


# Cette méthode permet de transposer le dessin sur la lame actuelle (vue de face, même échelle) : contours passés par la
# transposition de l'étape 0 (recopie près de l'œil, proportions aux bords, étirement vers la pointe), puis remplis.
def transposer_dessin(cs, shape):
    import chair_plan as cp

    tr, ctx = cp.transposeur()
    cs_t = [(np.array([tr(x, y) for x, y in xy]), nat) for xy, nat in cs]
    return cs_t, remplir(cs_t, shape), ctx


# Cette méthode permet de lire l'étape 2 sur sa grille (repère de l'œil, studs) : paupière, veines posées, surface
# disponible de la lame, distance au bord de la paupière ; et d'y échantillonner un masque de la vue de face.
def grille_etape2():
    import chair_veines as cv

    g = json.loads((ICI / "chair" / "V" / "bourrelet.json").read_text(encoding="utf-8"))["grille"]
    us = g["u0"] + np.arange(g["nx"]) * g["pas"]
    vs = g["v0"] + np.arange(g["ny"]) * g["pas"]
    UU, VV = np.meshgrid(us, vs)
    z = np.load(ICI / "chair" / "V" / "zones.npy")
    P = ndi.binary_fill_holes(ndi.binary_dilation((z == 1) | (z == 2), iterations=2))
    dist = ndi.distance_transform_edt(~P) * g["pas"]
    veines = (np.load(ICI / "chair" / "V" / "dist_veines.npy") >= 0) & ~P
    dispo = cv.masque_lame(UU, VV, v_max=1.25)[0] > 0.5
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = forme["camera_face"], forme["globe"]["centre"]
    xp = cf["x_axe_px"] + (UU + oc[0]) / cf["s"] - 0.5
    yp = cf["y_jonction_px"] - (VV + oc[2]) / cf["s"] - 0.5
    echant = lambda m: ndi.map_coordinates(m.astype(float), [yp, xp], order=0) > 0.5
    centre = (-g["u0"] / g["pas"], -g["v0"] / g["pas"])  # œil en (0, 0) ; axe y de la grille vers le haut
    return dict(UU=UU, VV=VV, P=P, dist=dist, veines=veines, dispo=dispo, echant=echant, pas=g["pas"], centre=centre, xp=xp, yp=yp)


# Cette méthode permet de faire la planche de transposition : image avec le dessin | lame actuelle de face avec le
# dessin transposé, la surface disponible (cyan) et la paupière validée (jaune) ; la chair hors surface est en orange.
def planche_transpose(m, rac, mt, rt, G2, ctx):
    import chair_plan as cp

    x0, y0, x1, y1 = cp.CADRE
    k = 2
    ref = Image.open(OUT / "reference_redressee.png").convert("RGB")
    A = titre(surimpression(ref, m, cp.CADRE, k, rac=rac), "image + dessin")
    lame = Image.open(OUT / "etape1_rendu_face.png").convert("RGB")
    H, W = mt.shape
    yy, xx = np.mgrid[0:H, 0:W] + 0.5
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = forme["camera_face"], forme["globe"]["centre"]
    import chair_veines as cv

    UU = (xx - cf["x_axe_px"]) * cf["s"] - oc[0]
    VV = -(yy - cf["y_jonction_px"]) * cf["s"] - oc[2]
    dispo = cv.masque_lame(UU, VV, v_max=1.25)[0] > 0.5
    dehors = mt & ~dispo & (np.hypot(UU, VV) > 0.5)
    B = surimpression(lame, mt & ~dehors, cp.CADRE, k, rac=rt)
    v = Image.fromarray((dehors[y0:y1, x0:x1] * 150).astype(np.uint8)).resize(B.size, Image.NEAREST)
    B.paste(Image.new("RGB", B.size, (255, 120, 0)), (0, 0), v)
    d = ImageDraw.Draw(B)
    for c in measure.find_contours(dispo[y0:y1, x0:x1].astype(float), 0.5):
        d.line([((p[1] + 0.5) * k, (p[0] + 0.5) * k) for p in c], fill=(0, 230, 255), width=2)
    Pf = G2["echant_inverse"]
    for c in measure.find_contours(Pf[y0:y1, x0:x1].astype(float), 0.5):
        d.line([((p[1] + 0.5) * k, (p[0] + 0.5) * k) for p in c], fill=(255, 255, 0), width=2)
    titre(B, "dessin transposé sur notre lame (œil X = −0,066)")
    f = ImageFont.truetype("arial.ttf", 18)
    for i, (t, c_) in enumerate([("chair dessinée, transposée", (255, 40, 200)), ("racines grises (étape 0)", (255, 220, 0)),
                                 ("surface disponible (hors biseaux)", (0, 230, 255)), ("paupière validée (étape 2)", (255, 255, 0)),
                                 ("chair qui tombe hors surface", (255, 120, 0))]):
        d.rectangle([10, 44 + i * 24, 26, 60 + i * 24], fill=c_)
        d.text((34, 42 + i * 24), t, fill=(255, 255, 255), font=f, stroke_width=2, stroke_fill=(0, 0, 0))
    pl = Image.new("RGB", (A.width + B.width + 8, A.height), (0, 0, 0))
    pl.paste(A, (0, 0))
    pl.paste(B, (A.width + 8, 0))
    pl.save(OUT / "chair3a_transpose.png")
    print(OUT / "chair3a_transpose.png", pl.size)
    return float((dehors.sum()) * cf["s"] ** 2)


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "tout"
    m = rasteriser()
    np.save(OUT / "chair3a_dessin.npy", m)
    print("px de chair", int(m.sum()))
    if mode == "masque":
        sys.exit(0)
    rac = racines(m.shape) & ~m
    planches(m, rac)
    cs, cs_r = contours(m), contours(rac)
    studs = lambda xy: [[round((x - CX) * S, 4), round(-(y - CY) * S, 4)] for x, y in xy]
    # mesures sur la référence
    P, dist = paupiere_ref(m.shape)
    lame_i = np.load(OUT / "masque_redresse.npy")
    mes_ref, _ = mesurer(m & ~P, dist, lame_i & ~P, S, (CX, CY))
    # transposition et étape 2, sur la grille de l'étape 2
    cs_t, mt, ctx = transposer_dessin(cs, m.shape)
    cs_rt, rt, _ = transposer_dessin(cs_r, m.shape) if cs_r else ([], np.zeros_like(m), None)
    G2 = grille_etape2()
    # dessin transposé : distances prises depuis la paupière de la référence, transposée elle aussi
    _, Pt_img, _ = transposer_dessin(contours(P), m.shape)
    Pt = ndi.binary_fill_holes(G2["echant"](Pt_img))
    dist_t = ndi.distance_transform_edt(~Pt) * G2["pas"]
    T2 = G2["echant"](mt) & ~Pt
    mes_t, _ = mesurer(T2, dist_t, G2["dispo"] & ~Pt, G2["pas"], G2["centre"], True)
    mes_2, _ = mesurer(G2["veines"], G2["dist"], G2["dispo"] & ~G2["P"], G2["pas"], G2["centre"], True)
    # paupière de l'étape 2 ramenée dans la vue de face (pour la planche)
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = forme["camera_face"], forme["globe"]["centre"]
    H, W = m.shape
    yy, xx = np.mgrid[0:H, 0:W] + 0.5
    gu = ((xx - cf["x_axe_px"]) * cf["s"] - oc[0] - G2["UU"][0, 0]) / G2["pas"]
    gv = (-(yy - cf["y_jonction_px"]) * cf["s"] - oc[2] - G2["VV"][0, 0]) / G2["pas"]
    G2["echant_inverse"] = ndi.map_coordinates(G2["P"].astype(float), [gv, gu], order=0, cval=0) > 0.5
    hors = planche_transpose(m, rac, mt, rt, G2, ctx)
    sortie = {
        "repere": "image redressée : u vers la droite, v vers le haut, studs, origine au centre du globe "
        f"({CX:.2f}, {CY:.2f} px) ; s = {S:.9f} stud/px",
        "source": "chair3a_dessin.py (chroma rouge par hystérésis) + chair3a_corrections.json (tracé à la main)",
        "chair": [{"nature": nat, "pts": studs(xy)} for xy, nat in cs],
        "racines_grises": [{"nature": nat, "pts": studs(xy)} for xy, nat in cs_r],
        "transpose": {
            "repere": "arme : X vers le fil droit, Z vers le pommeau, studs ; face de l'œil (Y = −0,1)",
            "oeil_centre": [oc[0], oc[2]],
            "chair": [{"nature": nat, "pts": [[round((x - ctx["xa"]) * S, 4), round(-(y - ctx["yj"]) * S, 4)] for x, y in xy]} for xy, nat in cs_t],
            "racines_grises": [{"nature": nat, "pts": [[round((x - ctx["xa"]) * S, 4), round(-(y - ctx["yj"]) * S, 4)] for x, y in xy]} for xy, nat in cs_rt],
            "chair_hors_surface_studs2": round(hors, 3),
        },
        "mesures": {"reference": mes_ref, "transpose_sur_la_lame": mes_t, "etape2_sur_la_lame": mes_2},
    }
    (OUT / "chair3a_dessin.json").write_text(json.dumps(sortie, ensure_ascii=False), encoding="utf-8")
    court = {k: {kk: vv for kk, vv in v.items() if kk != "bras_a_0,05"} for k, v in sortie["mesures"].items()}
    for k, v in sortie["mesures"].items():
        court[k]["bras_a_0,05"] = [(b["largeur"], b["angle"]) for b in v["bras_a_0,05"]]
    (OUT / "chair3a_mesures.json").write_text(json.dumps(court, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps(court, ensure_ascii=False, indent=1))
    print("contours", len(cs), "trous", sum(n == "trou" for _, n in cs), "hors surface", round(hors, 3))
