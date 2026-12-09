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
SILLON = E("CHAIR3B_SILLON", 0.6)  # hauteur du sillon entre deux crêtes (fraction de la hauteur locale)
D_COLL = E("CHAIR3B_D_COLL", 0.32)  # étendue de la collerette depuis le bord de la paupière
PAS_CRETE = E("CHAIR3B_PAS_CRETE", 0.022)  # demi-écart crête → sillon
D_ENV0, D_ENV = E("CHAIR3B_D_ENV0", 0.08), E("CHAIR3B_D_ENV", 0.55)  # enveloppe : plate jusqu'à D_ENV0, nulle à +D_ENV
K_ASP = E("CHAIR3B_K_ASP", 0.85)  # hauteur ≤ K_ASP × largeur locale
FERME = E("CHAIR3B_FERME", 0.016)  # fentes du dessin plus étroites que 2 × FERME : sillons, pas pierre

K_COLL = E("CHAIR3B_K_COLL", 0.8)  # les couleurs passent par le gain de la pose (× 2,4) : palette assombrie
K_BRAS = E("CHAIR3B_K_BRAS", 0.6)
C_COLL = K_COLL * np.array([84, 32, 32]) / 255  # collerette : rouge-brun sombre
C_COLL_CRETE = K_COLL * np.array([132, 66, 64]) / 255  # crêtes rosées
C_SILLON = K_COLL * np.array([16, 6, 8]) / 255  # sillons presque noirs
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
    return np.c_[x0 + (xx + 0.5) / 2, y0 + (yy + 0.5) / 2], dt[yy, xx]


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
def reconstruire(UU, VV, G, d_g):
    pts, r_px = axe_image()
    uv, s = transposer_uv(pts)
    r = r_px * s
    uv, part = recourber(uv, r, UU, VV, d_g, G)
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


# Cette méthode permet de poser la chair 3B sur la grille de la paupière : hauteur, couleur, distance au bord de la
# paupière (pour les zones et les mesures) ; m_out = paupière pleine (œil compris), m_in = ouverture.
def poser(UU, VV, G, m_out, m_in, d_pau, u_pau=None):
    import chair_veines as cv

    _, d_g, _ = cv.masque_lame(UU, VV)
    phi, R, info = reconstruire(UU, VV, G, d_g)
    # contour lissé : distance signée lissée (les trous et les bouts tiennent, les marches et les ergots partent)
    sig = LISSAGE / G
    phi_s = ndi.gaussian_filter(phi, sig)
    R_s = ndi.gaussian_filter(np.where(phi > -0.002, R, 0), 2.5) / np.maximum(ndi.gaussian_filter((phi > -0.002).astype(float), 2.5), 1e-3)
    F = (phi_s > 0) & ~m_in
    F = morphology.remove_small_objects(F, max_size=30)
    # masse : le dessin fermé sur ses fentes étroites (< ~0,03, des sillons entre cordons, pas de la pierre) et la
    # paupière comprise ; sa hauteur suit son épaisseur, les cordons sont des crêtes dessus, les vrais trous restent
    Fm = (ndi.binary_closing(F, structure=morphology.disk(int(round(FERME / G)))) | F | (m_out & ~m_in)) & ~m_in
    d_in = ndi.gaussian_filter(ndi.distance_transform_edt(Fm) * G, 1.0)
    sk = morphology.skeletonize(Fm)
    _, ind = ndi.distance_transform_edt(~sk, return_indices=True)
    Rl = ndi.gaussian_filter(d_in[ind[0], ind[1]], 3.0)
    Rl = np.maximum(Rl, d_in + 1e-4)
    s = np.clip(d_in / Rl, 0, 1)
    prof = (s * (2 - s)) ** 0.85  # section arrondie, base noyée (pente finie au bord)
    w = 2 * Rl
    fente = Fm & ~F & ~m_out
    H_w = H_DEPART * (w / W_DEPART) ** GAMMA
    H_cap = H_PAU * (0.92 - 0.12 * lisse(d_pau / 0.35))  # sous la crête de la paupière, un peu moins en s'éloignant
    # enveloppe : au départ, la masse est à ~0,8 × la paupière, puis descend en continu ; jamais plus haute que
    # K_ASP × sa largeur (pas d'ailerons)
    H_env = 0.8 * H_PAU * (1 - lisse((d_pau - D_ENV0) / D_ENV))
    Hm = np.minimum(np.maximum(H_w, np.minimum(H_env, K_ASP * w)), H_cap)
    # collerette : crêtes des cordons à la hauteur locale, sillons entre elles
    cr, n_cretes = dist_cretes(UU, VV, G)
    # les cordons entrent dans le flanc de la paupière : chaque crête qui touche le bord est prolongée vers l'œil
    contact = cr & ~m_out & (d_pau < 0.025)
    lab, n_c = ndi.label(contact, structure=np.ones((3, 3)))
    im = Image.fromarray(cr.astype(np.uint8))
    dr = ImageDraw.Draw(im)
    for k_ in range(1, n_c + 1):
        jj, ii = np.nonzero(lab == k_)
        j0, i0 = jj.mean(), ii.mean()
        uu, vv = UU[0, 0] + i0 * G, VV[0, 0] + j0 * G
        nr = np.hypot(uu, vv)
        L = 0.09 / G
        dr.line([(i0, j0), (i0 - uu / nr * L, j0 - vv / nr * L)], fill=1, width=1)
    cr = np.asarray(im).astype(bool) & ~m_in
    if u_pau is not None:  # deux cordons qui enveloppent la paupière dans son flanc extérieur (image : 2 à 3 tubes)
        pau = m_out & ~m_in
        for u_c in (0.7, 0.93):
            cr |= pau & (np.abs(u_pau - u_c) < 0.012)
    dc = ndi.distance_transform_edt(~cr) * G
    info["cretes_prolongees"] = int(n_c)
    w_coll = 1 - lisse((d_pau - D_COLL) / 0.12)
    mod = 1 - (1 - SILLON) * lisse(dc / PAS_CRETE) * w_coll
    h = Hm * prof * mod * np.where(fente, SILLON * 0.85, 1.0)
    F = Fm & ~m_out | (F & ~m_out)
    tout = F | (m_out & ~m_in)
    h = ndi.gaussian_filter(h * tout, 0.8) * ndi.binary_dilation(tout, iterations=1)
    # couleur : par distance à la paupière, crêtes rosées et sillons noirs dans la collerette, bouts sombres
    t = d_pau
    c_bras = np.where((t < 0.45)[..., None], C_SANG + (C_BORD - C_SANG) * lisse(t / 0.45)[..., None],
                      np.where((t < 1.1)[..., None], C_BORD + (C_VIOL - C_BORD) * lisse((t - 0.45) / 0.65)[..., None], C_VIOL))
    k_bout = lisse((0.036 - w) / 0.02)[..., None]
    c_bras = c_bras * (1 - k_bout) + C_BOUT * k_bout
    k_cr = lisse(1 - dc / PAS_CRETE)[..., None]
    c_coll = C_COLL * (1 - k_cr) + C_COLL_CRETE * k_cr
    k_si = np.clip(lisse(dc / PAS_CRETE) * w_coll + fente, 0, 1)[..., None]
    c_coll = c_coll * (1 - k_si) + C_SILLON * k_si
    wc = w_coll[..., None]
    col = c_coll * wc + c_bras * (1 - wc)
    col = col * (1 + 0.22 * prof)[..., None]  # dessus un peu plus clair
    col = col * (1 - 0.55 * lisse((0.3 - s) / 0.3))[..., None]  # ombre de contact peinte au pied
    info.update({"cretes": n_cretes, "gamma": round(float(GAMMA), 3), "surface_studs2": round(float(F.sum() * G * G), 3)})
    lab, n = ndi.label(~F)
    info["trous"] = int(n - 1)
    dist = np.where(F, d_pau, 9.0)
    return h, np.clip(col, 0, 1), dist, F, info


if __name__ == "__main__" and len(sys.argv) > 1 and sys.argv[1] == "apercu":
    os.environ["CHAIR_VEINES"] = "1"
    os.environ["CHAIR_3B"] = "1"
    sys.argv = ["chair_paupiere.py", "C3"]
    import runpy

    runpy.run_path(str(ICI / "chair_paupiere.py"), run_name="__main__")
