"""Étape H3 (#694) : H2 gardée, bras au style du jeu sur toute la piste.

Retour de l'utilisateur sur H2 : « le moment où ça passe au-dessus de la tête et où ça s'abat, on voit des blocs en plus
des bras du viewmodel ». Dans le jeu (#664, #680), on ne voit qu'un avant-bras droit du bord de l'écran à l'arme, sans
coude ni main, d'environ 0,12 de la largeur d'écran ; le haut du bras existe dans le rig mais reste hors champ.

Construction : l'arme, la vue et les temps sont ceux de H2 (rien d'autre ne change). Seuls les bras sont refaits : à
chaque image, on cherche l'épaule (décalage autour de celle de la tenue) et la direction du coude (rig, vers l'extérieur,
vers l'extérieur et le haut) qui tiennent ensemble :
- aucun haut de bras (épaule → coude) ni coude dans le cadre (contrainte dure, avec la demi-section en marge) ;
- avant-bras d'au plus 0,12 de la largeur d'écran là où il se voit ;
- couverture des deux avant-bras d'au plus 25 % de l'écran ;
puis un chemin continu d'une image à l'autre (Viterbi sur les meilleurs candidats de chaque image, comme
`specs_a10.epaules_continues`), lissé.
"""

import copy
import os
import sys

import numpy as np

os.environ["H2_VOIES"] = ""  # on reprend la construction de H2 sans ses pistes
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
import specs_a10 as a10  # noqa: E402
import specs_a7 as a7  # noqa: E402
import specs_h1 as h1  # noqa: E402
import specs_h2 as h2  # noqa: E402

FPS, S, CIBLE = h2.FPS, h2.S, h2.CIBLE
CENTRE, distance_reticule, part_roulis = h2.CENTRE, h2.distance_reticule, h2.part_roulis  # pour les contrôles
SECOUSSE = os.environ.get("H3_SECOUSSE", "B")
# mains, arme, vue et temps de H2 tels quels (essai du 13/12 : avancer les mains dans la montée et la chute abîmait la
# lame, fil à 21° et poignet inversé)
VOIE = {**h2.VOIE, "titre": "H3 : bras du viewmodel seulement"}

U, L = pl.UPPER, pl.LOWER
ALLONGE = (U + L) * pl.MAX_REACH
DEMI = 0.47  # demi-section des bras (0,85) avec l'arrondi, en marge des contrôles de visibilité
LARGEUR_MAX = float(os.environ.get("H3_LARGEUR", 0.12))
COUVERTURE_MAX = float(os.environ.get("H3_COUVERTURE", 0.25))
# directions du coude essayées (bras droit ; le gauche en miroir) : rig, vers l'extérieur, extérieur et haut, extérieur
# et arrière, haut
POLES = [None, (1.0, 0.0, 0.3), (1.0, 0.6, 0.2), (1.0, -0.4, 0.8), (0.3, 1.0, 0.0)]
DX = np.arange(-0.5, 3.51, 0.5)  # décalage de l'épaule vers l'extérieur
DY = np.arange(-2.5, 1.51, 0.25)
DZ = np.arange(-1.0, 1.51, 0.25)
K = 120  # candidats gardés par image pour le chemin continu
EPAULES_REPOS = {}  # épaules de la tenue validée (corrigées par `specs_a10`), remplies par `voie_h3`
LIEN = 3.0  # poids de la continuité (carré du saut d'épaule)
LIEN_POLE = 4.0  # poids d'un changement de direction du coude


# Cette méthode permet de dire, pour des points (N, 3) de l'espace caméra, s'ils touchent le cadre 16:9 au FOV 90° avec
# une marge (rayon) lorsqu'on contrôle qu'un segment épais n'entre pas dans l'écran.
def dans_cadre(P, marge=0.0):
    d = -P[..., 2]
    return (d > -marge) & (np.abs(P[..., 0]) < 16 / 9 * d + marge * 2.04) & (np.abs(P[..., 1]) < d + marge * 1.42)


# Cette méthode permet de calculer les coudes de candidats (épaules (N, 3), un poignet, une direction de coude) comme
# `pose_lib.elbow_of`, d'un seul coup ; renvoie aussi l'allonge (distance épaule → poignet).
def coudes(sh, wrist, pole):
    to = wrist[None, :] - sh
    d = np.linalg.norm(to, axis=1)
    dr = to / d[:, None]
    a = (U**2 - L**2 + d * d) / (2 * d)
    h = np.sqrt(np.maximum(U**2 - a * a, 0.0))
    side = pole[None, :] - dr * (dr @ pole)[:, None]
    n = np.linalg.norm(side, axis=1)
    side = side / np.maximum(n, 1e-6)[:, None]
    return sh + dr * a[:, None] + side * h[:, None], d


# Cette méthode permet de noter les candidats d'un bras sur une image : coût dur si un haut de bras ou un coude entre
# dans le cadre, coût de l'avant-bras trop large, couverture de l'avant-bras (part de l'écran), écart à l'épaule de la
# tenue ; renvoie (coût, couverture, largeur max, haut de bras visible) par candidat.
def noter(side, wrist, base, offs, pole):
    sgn = 1.0 if side == "Right" else -1.0
    sh = base[None, :] + offs * np.array([sgn, 1.0, 1.0])[None, :]
    pv = pl.POLE[side] if pole is None else np.array([sgn * pole[0], pole[1], pole[2]])
    el, d = coudes(sh, wrist, pv)
    ok = d <= ALLONGE
    t = np.linspace(0, 1, 9)[None, :, None]
    haut = sh[:, None, :] + (el - sh)[:, None, :] * t
    haut_vu = dans_cadre(haut, DEMI).any(axis=1)
    tf = np.linspace(0, 1, 24)[None, :, None]
    av = el[:, None, :] + (wrist[None, None, :] - el[:, None, :]) * tf
    vu = dans_cadre(av)
    prof = np.maximum(-av[..., 2], 1e-3)
    larg = np.where(vu, 0.85 / (prof * 2 * 16 / 9), 0.0)
    lmax = larg.max(axis=1)
    # longueur à l'écran (en largeurs d'écran) de chaque pas visible, puis aire ≈ largeur × longueur × 16/9
    u_ = av[..., 0] / (prof * 16 / 9) / 2
    v_ = -av[..., 1] / prof / 2
    pas = np.hypot(np.diff(u_, axis=1), np.diff(v_, axis=1) * 9 / 16)
    vu2 = vu[:, 1:] & vu[:, :-1]
    couv = (0.5 * (larg[:, 1:] + larg[:, :-1]) * pas * vu2).sum(axis=1) * 16 / 9
    # bras contre la caméra (le rig le refuse)
    proche = np.minimum.reduce([np.linalg.norm(av[:, k, :], axis=1) for k in range(av.shape[1])])
    cout = (0.3 * np.linalg.norm(offs, axis=1) + 1e4 * haut_vu + 300 * np.maximum(lmax - LARGEUR_MAX, 0)
            + 300 * np.maximum(couv - COUVERTURE_MAX / 2, 0) + 2.0 * couv + 1e4 * (proche < 0.7) + 1e5 * ~ok)
    return cout, sh, couv, lmax, haut_vu


# Cette méthode permet de construire le chemin continu des épaules et des coudes d'un bras sur toute la piste.
def chemin_bras(side, frames):
    offs = np.array([(x, y, z) for x in DX for y in DY for z in DZ])
    etats = []
    for fr in frames:
        wrist = a10.poignets(fr)[side]
        H = np.asarray(fr["H"], float)
        dH = H - h1.H_REPOS
        base = pl.SHOULDER[side] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])
        cand = []
        # épaule de la tenue (trajectoire continue de `specs_a10`, coudes du rig) : préférée là où elle tient déjà
        d0 = ((np.asarray(fr["epaules"][side], float) - base) * np.array([1.0 if side == "Right" else -1.0, 1.0, 1.0]))
        c0, sh0, couv0, l0, hv0 = noter(side, wrist, base, d0[None, :], None)
        if c0[0] < 1.0:
            cand.append((c0[0] - 0.5, sh0[0], 0, couv0[0], l0[0], hv0[0]))
        # épaule du repos validé (attaque 1, image 0) : préférée là où elle tient (début et fin de la piste)
        d1 = ((np.asarray(EPAULES_REPOS[side], float) - base) * np.array([1.0 if side == "Right" else -1.0, 1.0, 1.0]))
        c1, sh1, couv1, l1, hv1 = noter(side, wrist, base, d1[None, :], None)
        if c1[0] < 1.0:
            cand.append((c1[0] - 1.0, sh1[0], 0, couv1[0], l1[0], hv1[0]))
        for k, pole in enumerate(POLES):
            c, sh, couv, lmax, hv = noter(side, wrist, base, offs, None if pole is None else np.array(pole))
            for j in np.argsort(c)[:K]:
                cand.append((c[j], sh[j], k, couv[j], lmax[j], hv[j]))
        cand.sort(key=lambda x: x[0])
        cand = cand[:K]
        etats.append(cand)
    # Viterbi
    prev = np.array([c[0] for c in etats[0]])
    retours = []
    for i in range(1, len(etats)):
        A = np.array([c[1] for c in etats[i - 1]])
        B = np.array([c[1] for c in etats[i]])
        pa = np.array([c[2] for c in etats[i - 1]])
        pb = np.array([c[2] for c in etats[i]])
        saut = LIEN * ((B[:, None, :] - A[None, :, :]) ** 2).sum(-1) + LIEN_POLE * (pb[:, None] != pa[None, :])
        tot = prev[None, :] + saut
        arg = tot.argmin(axis=1)
        retours.append(arg)
        prev = np.array([c[0] for c in etats[i]]) + tot[np.arange(len(B)), arg]
    k = int(prev.argmin())
    choix = [k]
    for arg in reversed(retours):
        k = int(arg[k])
        choix.append(k)
    choix.reverse()
    return [etats[i][j] for i, j in enumerate(choix)]


# Cette méthode permet de poser sur les images les épaules et les coudes choisis : épaules lissées, sauf sur les images
# où le lissage ferait entrer un haut de bras dans le cadre ou élargirait l'avant-bras (on garde alors le choix brut).
def poser_bras(frames):
    rapport = {}
    for side in ("Right", "Left"):
        ch = chemin_bras(side, frames)
        sh = np.array([c[1] for c in ch])
        p = np.pad(sh, ((2, 2), (0, 0)), mode="edge")
        noyau = np.array([1, 4, 6, 4, 1], float) / 16
        lisse = sum(noyau[j] * p[j:j + len(sh)] for j in range(5))
        sgn = 1.0 if side == "Right" else -1.0
        for fr, c, s_ in zip(frames, ch, lisse):
            pole = None if POLES[c[2]] is None else np.array(POLES[c[2]])
            wrist = a10.poignets(fr)[side]
            dH = np.asarray(fr["H"], float) - h1.H_REPOS
            base = pl.SHOULDER[side] + a7.SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])
            cout_l = noter(side, wrist, base, ((s_ - base) * np.array([sgn, 1.0, 1.0]))[None, :], pole)[0][0]
            if cout_l > c[0] + 0.5:
                s_ = c[1]
            fr.setdefault("epaules", {})[side] = np.asarray(s_, float).tolist()
            fr.setdefault("poles", {})[side] = (pl.POLE[side] if pole is None
                                                else np.array([sgn * pole[0], pole[1], pole[2]])).tolist()
        rapport[side] = [{"cout": round(float(c[0]), 2), "couverture": round(float(c[3]), 3),
                          "largeur": round(float(c[4]), 3), "haut_de_bras_vu": bool(c[5]), "pole": c[2]} for c in ch]
    return rapport


# Cette méthode permet de construire la voie H3 : H2 sans ses bras, puis les bras cherchés image par image.
def voie_h3():
    fr, et, tp, face, piste, deg = h2.voie_sur_cible(VOIE, epaules=False)
    # épaules de la tenue validée : la correction de `specs_a10` appliquée à l'image de repos seule
    EPAULES_REPOS.update(a10.epaules_continues([copy.deepcopy(fr[0]) for _ in range(3)])[0]["epaules"])
    a10.epaules_continues(fr)  # épaules de la tenue, gardées là où elles tiennent (repos, relevé)
    rapport = poser_bras(fr)
    return fr, et, tp, face, {**piste, "frames": fr}, deg, rapport


PISTES, INFOS = {}, {}
if os.environ.get("H3_VOIES", "H3"):
    _fr, _et, _tp, _face, _piste, _deg, _rap = voie_h3()
    INFOS["H3"] = {"etats": _et, "temps": _tp, "face": _face.tolist(), "image_degats": _deg, "bras_recherche": _rap,
                   "vues_sans_secousse": copy.deepcopy([f["vue"] for f in _fr]),
                   "secousse": sec.appliquer(_fr, SECOUSSE, _deg, FPS)}
    PISTES["LourdH3"] = _piste
