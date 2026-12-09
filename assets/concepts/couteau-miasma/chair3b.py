# /// script
# dependencies = ["numpy", "pillow", "scipy", "scikit-image"]
# ///
# Chair, étape 3B (#694) : volume d'une seule pièce (paupière + collerette + bras) tiré du dessin 3A transposé.
# - Le dessin est refait sur notre lame par disques inscrits le long de son axe médian : l'axe est transposé (étiré
#   vers la pointe), les rayons restent ceux de l'image (pas de boudins au loin). Les bouts qui tombent sur le biseau
#   gauche sont recourbés vers la face.
# - Contour lissé sur ~0,008 (champ de distance signée lissé), trous et bouts gardés.
# - Hauteur : suit l'épaisseur locale (section arrondie, base noyée), plafonnée sous la crête de la paupière ; dans la
#   collerette, crêtes des cordons (chair3b_cretes) à la hauteur locale, sillons à ~60 % entre deux crêtes.
# Utilisé par chair_paupiere.py (CHAIR_3B=1) ; seul, il fait un aperçu : uv run chair3b.py apercu
import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi
from skimage import morphology

ICI = Path(__file__).parent
OUT = ICI / "controle"
E = lambda k, d: float(os.environ.get(k, d))
lisse = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1))

H_PAU = E("CHAIR3B_H_PAU", 0.125)  # crête de la paupière (référence des hauteurs)
H_DEPART, W_DEPART = E("CHAIR3B_H_DEPART", 0.10), 0.10  # bras de 0,10 de large : 0,10 de haut
H_BOUT, W_BOUT = E("CHAIR3B_H_BOUT", 0.012), 0.028  # bout de 0,028 de large : 0,012 de haut
GAMMA = np.log(H_DEPART / H_BOUT) / np.log(W_DEPART / W_BOUT)  # hauteur ∝ largeur^GAMMA
LISSAGE = E("CHAIR3B_LISSAGE", 0.008)  # rayon de lissage du contour (studs)
SILLON = E("CHAIR3B_SILLON", 0.88)  # hauteur du sillon entre deux crêtes (fraction de la hauteur locale)
D_COLL = E("CHAIR3B_D_COLL", 0.32)  # étendue de la collerette depuis le bord de la paupière
PAS_CRETE = E("CHAIR3B_PAS_CRETE", 0.032)  # demi-écart crête → sillon
D_ENV0, D_ENV = E("CHAIR3B_D_ENV0", 0.08), E("CHAIR3B_D_ENV", 0.9)  # enveloppe : plate jusqu'à D_ENV0, nulle à +D_ENV
K_ASP = E("CHAIR3B_K_ASP", 1.0)  # hauteur ≤ K_ASP × largeur locale
N_LISSE_AXE = int(E("CHAIR3B_LISSE_AXE", 60))  # passes de lissage des axes (rayon de courbure ≥ ~0,04)
ELARGI, ELARGI_D0, ELARGI_D = E("CHAIR3B_ELARGI", 0.025), E("CHAIR3B_ELARGI_D0", 0.2), E("CHAIR3B_ELARGI_D", 0.6)
TROU_MIN = E("CHAIR3B_TROU_MIN", 0.0008)  # aire minimale d'un vrai trou de pierre (studs², diamètre ~0,032)
FONTE = E("CHAIR3B_FONTE", 0.10)  # étendue du fondu beige → rose → rouge depuis le bord de la paupière
RUG_COLL, RUG_BRAS = E("CHAIR3B_RUG_COLL", 0.3), E("CHAIR3B_RUG_BRAS", 0.26)
FERME = E("CHAIR3B_FERME", 0.016)  # fentes du dessin plus étroites que 2 × FERME : sillons, pas pierre

K_COLL = E("CHAIR3B_K_COLL", 0.75)  # les couleurs passent par le gain de la pose (× 2,4) : palette assombrie
K_BRAS = E("CHAIR3B_K_BRAS", 0.6)
C_BEIGE = np.array([150, 112, 92]) / 255  # pied de la lèvre : le beige de la paupière qui se prolonge
C_ROSE = np.array([118, 60, 58]) / 255  # bases des cordons : beige-rosé puis rose
C_COLL = K_COLL * np.array([84, 36, 36]) / 255  # collerette : rouge-brun sombre
C_SANG = K_BRAS * np.array([66, 24, 30]) / 255  # bras : rouge sang
C_BORD = K_BRAS * np.array([54, 24, 38]) / 255  # bordeaux
C_VIOL = K_BRAS * np.array([46, 28, 46]) / 255  # bordeaux-violet
C_BOUT = K_BRAS * np.array([34, 22, 32]) / 255  # bouts sombres


# Cette méthode permet de lire l'axe médian du dessin 3A dans l'image (sur une grille doublée pour un pas fin) :
# points (x, y px image) et rayon inscrit (px image).
def axe_image():
    m = np.load(OUT / "chair3a_dessin.npy")
    ys, xs = np.nonzero(m)
    y0, y1, x0, x1 = ys.min() - 3, ys.max() + 4, xs.min() - 3, xs.max() + 4
    sub = m[y0:y1, x0:x1]
    m2 = ndi.zoom(ndi.gaussian_filter(sub.astype(float), 0.6), 2, order=1) > 0.5
    dt = ndi.distance_transform_edt(m2) / 2
    sk = morphology.skeletonize(m2)
    yy, xx = np.nonzero(sk)
    # lissage des axes (plus de coudes) : chaque point d'un tronçon (2 voisins) va vers la moyenne de ses voisins ;
    # bouts et fourches restent en place
    idx = -np.ones(sk.shape, int)
    idx[yy, xx] = np.arange(len(yy))
    vois = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dy or dx:
                q = np.full(len(yy), -1)
                ok = (yy + dy >= 0) & (yy + dy < sk.shape[0]) & (xx + dx >= 0) & (xx + dx < sk.shape[1])
                q[ok] = idx[yy[ok] + dy, xx[ok] + dx]
                vois.append(q)
    vois = np.array(vois)
    deg = (vois >= 0).sum(0)
    P = np.c_[xx, yy].astype(float)
    libre = deg == 2
    for _ in range(N_LISSE_AXE):
        somme = np.zeros_like(P)
        for q in vois:
            somme += np.where((q >= 0)[:, None], P[np.maximum(q, 0)], 0)
        moy = somme / np.maximum(deg, 1)[:, None]
        P[libre] = 0.5 * P[libre] + 0.5 * moy[libre]
    return np.c_[x0 + (P[:, 0] + 0.5) / 2, y0 + (P[:, 1] + 0.5) / 2], dt[yy, xx]


# Cette méthode permet de passer des px de la vue de face (lame actuelle) au repère de l'œil (u, v en studs).
def face_vers_uv(xf, yf):
    forme = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    cf, oc = forme["camera_face"], forme["globe"]["centre"]
    return (np.asarray(xf) - cf["x_axe_px"]) * cf["s"] - oc[0], -(np.asarray(yf) - cf["y_jonction_px"]) * cf["s"] - oc[2]


# Cette méthode permet de transposer des points de l'image vers le repère de l'œil sur notre lame (u, v studs).
def transposer_uv(pts):
    import chair_plan as cp

    tr, ctx = cp.transposeur()
    f = np.array([tr(x, y) for x, y in pts])
    return np.c_[face_vers_uv(f[:, 0], f[:, 1])], ctx["s"]


# Cette méthode permet de recourber vers la face les bras qui tombent sur le biseau gauche : un point trop près du bord
# gauche utilisable est poussé vers la droite (maximum lissé), d'autant plus qu'il en est près ; le bras suit le bord.
def recourber(uv, r, UU, VV, d_g, G, marge=0.012):
    import chair_veines as cv

    p = json.loads((ICI / "forme_mesh.json").read_text(encoding="utf-8"))
    lim = p["info"]["biseaux"][0] + 0.03
    i = np.clip(np.round((uv[:, 0] - UU[0, 0]) / G).astype(int), 0, UU.shape[1] - 1)
    j = np.clip(np.round((uv[:, 1] - VV[0, 0]) / G).astype(int), 0, UU.shape[0] - 1)
    dg = d_g[j, i]
    cible = lim + r + marge
    x = cible - dg
    eps = 0.012
    pousse = 0.5 * (x + np.sqrt(x * x + eps * eps))  # max(0, x) lissé : le bras se couche le long du bord
    pousse = np.where((uv[:, 1] < -0.3) & (pousse > 0.001), pousse, 0)
    out = uv.copy()
    out[:, 0] += pousse
    return out, float((pousse > 0.002).mean())


# Cette méthode permet de refaire le dessin sur la grille de la lame : union de disques (rayon de l'image) le long de
# l'axe transposé, en champ de distance signée φ (≥ 0 dedans, ≈ distance au bord) et rayon local R.
def reconstruire(UU, VV, G, d_g, d_pau=None, elargir=True):
    pts, r_px = axe_image()
    uv, s = transposer_uv(pts)
    r = r_px * s
    uv, part = recourber(uv, r, UU, VV, d_g, G)
    if elargir and d_pau is not None:  # les bras sortent gros de la collerette : base élargie, puis plus rien au loin
        i = np.clip(np.round((uv[:, 0] - UU[0, 0]) / G).astype(int), 0, UU.shape[1] - 1)
        j = np.clip(np.round((uv[:, 1] - VV[0, 0]) / G).astype(int), 0, UU.shape[0] - 1)
        dp = d_pau[j, i]
        r = r + ELARGI * (1 - lisse((dp - ELARGI_D0) / ELARGI_D)) * (1 - lisse((r - 0.025) / 0.035))
    NY, NX = UU.shape
    phi = np.full((NY, NX), -0.05)
    R = np.zeros((NY, NX))
    for (u, v), rr in zip(uv, r):
        k = int(np.ceil((rr + 0.02) / G))
        i, j = int(round((u - UU[0, 0]) / G)), int(round((v - VV[0, 0]) / G))
        ja, jb, ia, ib = max(j - k, 0), min(j + k + 1, NY), max(i - k, 0), min(i + k + 1, NX)
        if ja >= jb or ia >= ib:
            continue
        d = rr - np.hypot(UU[ja:jb, ia:ib] - u, VV[ja:jb, ia:ib] - v)
        mieux = d > phi[ja:jb, ia:ib]
        phi[ja:jb, ia:ib] = np.where(mieux, d, phi[ja:jb, ia:ib])
        R[ja:jb, ia:ib] = np.where(mieux, rr, R[ja:jb, ia:ib])
    return phi, R, {"points_axe": int(len(pts)), "part_recourbee": round(part, 3)}


# Cette méthode permet de rasteriser les lignes de crête de la collerette (chair3b_cretes, transposées) sur la grille
# et de renvoyer la distance à la crête la plus proche (studs).
def dist_cretes(UU, VV, G):
    import chair3b_cretes as cc

    lignes, _ = cc.retenues()
    NY, NX = UU.shape
    im = Image.new("L", (NX, NY), 0)
    d = ImageDraw.Draw(im)
    for l in lignes:
        uv, _ = transposer_uv(np.array(l["p"]))
        q = [((u - UU[0, 0]) / G, (v - VV[0, 0]) / G) for u, v in uv]
        if len(q) >= 2:
            d.line(q, fill=1, width=1)
    c = np.asarray(im).astype(bool)
    return c, len(lignes)


# Cette méthode permet de lister les vrais trous de pierre du dessin (sans élargissement) : zones enfermées d'au moins
# TROU_MIN ; tout le reste de l'intérieur est de la chair.
def vrais_trous(UU, VV, G, d_g, m_in):
    phi0, _, _ = reconstruire(UU, VV, G, d_g, elargir=False)
    F0 = (ndi.gaussian_filter(phi0, LISSAGE / G) > 0) | m_in
    lab, n = ndi.label(~F0)
    taille = np.bincount(lab.ravel()) * G * G
    bord = np.unique(np.r_[lab[0], lab[-1], lab[:, 0], lab[:, -1]])
    garde = (taille >= TROU_MIN)
    garde[bord] = False
    garde[0] = False
    trous = garde[lab] & ~m_in
    return ndi.binary_erosion(trous, iterations=1), int(garde.sum())


# Cette méthode permet de poser la chair 3B (reprise 1) sur la grille de la paupière : une masse pleine et bombée
# (hauteur tirée de l'épaisseur de la masse), cordons en simples renflements, pierre seulement dans les vrais trous,
# bras élargis à la base ; couleur fondue depuis la paupière (beige → rose → rouge sombre), puis bordeaux et violet.
# Renvoie hauteur, couleur, rugosité, distance au bord de la paupière, masque et infos.
def poser(UU, VV, G, m_out, m_in, d_pau, u_pau=None):
    import chair_veines as cv

    _, d_g, _ = cv.masque_lame(UU, VV)
    phi, R, info = reconstruire(UU, VV, G, d_g, d_pau)
    trous, n_trous = vrais_trous(UU, VV, G, d_g, m_in)
    phi_s = ndi.gaussian_filter(phi, LISSAGE / G)
    F = (phi_s > 0) & ~m_in
    F = morphology.remove_small_objects(F, max_size=30)
    M = ndi.binary_fill_holes(F | m_out) & ~m_in & ~trous  # une seule masse : seuls les vrais trous restent
    M = morphology.remove_small_objects(M, max_size=30)
    F = M & ~m_out
    # épaisseur de la masse (pas des sous-cordons) : distance au bord, épaisseur locale = maximum voisin lissé
    d_in = ndi.gaussian_filter(ndi.distance_transform_edt(M) * G, 1.0)
    T = ndi.gaussian_filter(ndi.maximum_filter(d_in, size=int(2 * 0.05 / G) + 1), 4.0)
    T = np.maximum(T, d_in + 1e-4)
    s = np.clip(d_in / T, 0, 1)
    prof = (s * (2 - s)) ** 0.7  # surface bombée, bord arrondi, base noyée
    w = 2 * T
    H_w = H_DEPART * (w / W_DEPART) ** GAMMA
    H_cap = H_PAU * (0.85 - 0.1 * lisse(d_pau / 0.35))  # sous la crête de la paupière
    H_env = 0.8 * H_PAU * (1 - lisse((d_pau - D_ENV0) / D_ENV))
    Hm = np.minimum(np.minimum(np.maximum(H_w, H_env), K_ASP * w), H_cap)
    # cordons : simples renflements le long des crêtes de la collerette (sillons à SILLON de la hauteur, larges)
    cr, n_cretes = dist_cretes(UU, VV, G)
    dc = ndi.distance_transform_edt(~cr) * G
    w_coll = 1 - lisse((d_pau - D_COLL) / 0.12)
    mod = 1 - (1 - SILLON) * lisse(dc / PAS_CRETE) * w_coll
    h = Hm * prof * mod
    tout = M | (m_out & ~m_in)
    h = ndi.gaussian_filter(h * tout, 1.0) * ndi.binary_dilation(tout, iterations=1)
    # couleur : fondue depuis la paupière (beige → rose → rouge sombre sur FONTE), bras bordeaux puis violet
    t = np.clip(d_pau, 0, None)
    k1 = lisse(t / (0.45 * FONTE))[..., None]
    k2 = lisse((t - 0.35 * FONTE) / (0.65 * FONTE))[..., None]
    c_fonte = C_BEIGE * (1 - k1) + C_ROSE * k1
    c_fonte = c_fonte * (1 - k2) + C_COLL * k2
    c_bras = np.where((t < 0.6)[..., None], C_COLL + (C_BORD - C_COLL) * lisse((t - FONTE) / (0.6 - FONTE))[..., None],
                      C_BORD + (C_VIOL - C_BORD) * lisse((t - 0.6) / 0.6)[..., None])
    col = np.where((t < FONTE)[..., None], c_fonte, c_bras)
    k_bout = lisse((0.032 - w) / 0.016)[..., None]
    col = col * (1 - k_bout) + C_BOUT * k_bout
    k_cr = (lisse(1 - dc / PAS_CRETE) * w_coll)[..., None]
    col = col * (1 + 0.25 * k_cr)  # crêtes un peu plus claires
    k_si = (lisse(dc / PAS_CRETE) * w_coll)[..., None]
    col = col * (1 - 0.18 * k_si) * np.array([1.0, 0.9, 0.9])[None, None, :] ** k_si  # sillons un peu plus sombres et rouges
    col = col * (1 - 0.35 * lisse((0.25 - s) / 0.25) * lisse((t - 0.03) / 0.05))[..., None]  # pied (pas contre la paupière)
    rug = np.where(t < D_COLL, RUG_COLL, RUG_BRAS)
    info.update({"cretes": n_cretes, "vrais_trous": n_trous, "gamma": round(float(GAMMA), 3),
                 "surface_studs2": round(float(F.sum() * G * G), 3)})
    dist = np.where(F, d_pau, 9.0)
    return h, np.clip(col, 0, 1), rug, dist, F, info


if __name__ == "__main__" and len(sys.argv) > 1 and sys.argv[1] == "apercu":
    os.environ["CHAIR_VEINES"] = "1"
    os.environ["CHAIR_3B"] = "1"
    sys.argv = ["chair_paupiere.py", "C3"]
    import runpy

    runpy.run_path(str(ICI / "chair_paupiere.py"), run_name="__main__")
