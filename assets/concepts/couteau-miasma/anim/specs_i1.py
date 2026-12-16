# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Étape I1 (#694) : Inspect de MIASMA, trois propositions de mise en scène (A, B, C), sans référence vidéo.

Demande (14/12) : main droite sur le manche, main gauche sous la lame, on rapproche la lame pour comprendre l'œil ; l'œil
erre puis se fixe sur le joueur ; chaque murmure rapproche un peu plus ; à la fin, un sursaut : on repousse l'arme d'un
coup sec, elle retombe, on la resoulève jusqu'à la tenue R2 (`specs_a9.py`, raccord exact à la première et à la
dernière image). Pas d'effet visuel.

Trois idées, même cadre (prise, examen, regard qui se fixe, sursaut, retour) :
- A « la lame tire » : à chaque murmure, la lame se jette vers le visage d'un à-coup (0,1 s), les mains la retiennent et
  reprennent un tiers du terrain ; elle finit tout près, on la repousse.
- B « la main glisse » : la lame dérive lentement vers nous ; à chaque murmure la main gauche glisse sous le dos de la
  lame vers l'œil, puis quitte le dos et monte devant la face jusqu'à presque le toucher ; le sursaut l'en arrache.
- C « le regard qui ne lâche pas » : on tourne la lame pour l'examiner, la pupille contre-tourne et ne quitte pas le
  joueur ; puis la vue elle-même se penche vers l'œil, qui vient prendre le réticule ; la tête se rejette en arrière.

Construction (principes de la reprise) :
- les mains (centre du manche) suivent des clés PCHIP dans l'espace de la caméra ; la direction de la lame est un pendule
  accroché aux mains (gravité, accélération des mains, poignet qui la tire vers une intention de raideur variable,
  part du poids tenue), simulé à 240 Hz comme `specs_a7.simulate` : rien ne s'arrête net, la chute du sursaut sort du
  modèle ;
- la face : tournée vers le joueur pendant l'examen (c'est ce qu'on veut voir), raccordée à la face de R2 au départ et à
  l'arrivée par un roulis lissé d'un seul sens ;
- main droite au pommeau (prise de R2) ; main gauche : lâche le manche, passe sous la lame et la reçoit sous le dos
  (bord +X), y reste (A, C) ou glisse (B) ; au sursaut elle s'arrache vers le bas puis revient prendre le manche ;
- bras : à chaque image, épaule et direction du coude cherchées comme `specs_h3` (aucun haut de bras ni coude dans le
  cadre, avant-bras ≤ 0,12 de l'écran, couverture bornée), chemin continu (Viterbi), épaules de la tenue validée aux
  deux bouts ;
- regard : au repos la pupille regarde le joueur ; pendant l'examen elle erre par saccades (2 images) dans son
  débattement ; elle se fixe sur le joueur au premier murmure et ne le quitte plus jusqu'au sursaut.

Usage (dossier anim) : uv run specs_i1.py <dossier_sortie> [A B C]  → poses.json, rapport.json, mesures par image
"""

import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import motion  # noqa: E402
import pose_lib as pl  # noqa: E402
import secousse as sec  # noqa: E402
from specs_a2bis import pos  # noqa: E402

FPS, HZ = 30, 240
S = 0.95
_R2 = json.load(open(os.path.join(HERE, "inspect_i1", "repos_r2.json"), encoding="utf-8"))  # repos_r2.py
H_R2 = np.array(_R2["H"], float)
R_R2 = np.array(_R2["R"], float)
B_R2 = -R_R2[:, 1]
EP_R2 = {s: np.array(v, float) for s, v in _R2["epaules"].items()}
GM = (pl.GRIP["Right"] + pl.GRIP["Left"]) / 2  # (0 ; 0,75 ; 0) : centre du manche, point suivi par les mains
POMMEAU = np.array([0.0, 1.38, 0.0])
MANCHE_G = np.array([0.0, 0.12, 0.0])
OEIL = np.array(pl.REP["OeilCentre"], float)
GLOBE = 0.74  # diamètre du globe (miasma.json), repère de l'arme
# dos de la lame (bord +X) selon la hauteur sur la lame, relevé sur LameBords.fbx (enveloppe, repère de l'arme)
DOS = [(-4.0, 0.41), (-3.5, 0.66), (-3.0, 0.87), (-2.5, 0.99), (-2.0, 1.12), (-1.5, 1.27), (-1.2, 1.34), (-0.5, 1.41)]

# pendule de la lame (valeurs de specs_a7)
G, M_LAME, L_CM, L_LAME = 70.0, 3.0, 3.1, 5.5
I_PIVOT = M_LAME * (L_CM**2 + L_LAME**2 / 12)
AMORT, ZETA = 8.0, 0.65


# Cette méthode permet de normaliser un vecteur.
def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


# Cette méthode permet de lisser un paramètre de 0 à 1 (départ et arrivée à vitesse nulle).
def lisse(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de donner le point de contact sous le dos de la lame à une hauteur yw (repère de l'arme).
def sous_dos(yw, ecart=0.02):
    ys, xs = zip(*DOS)
    return np.array([float(np.interp(yw, ys, xs)) + ecart, yw, 0.0])


# Cette méthode permet de construire l'orientation de l'arme pour une direction de lame et une face visée (la face est
# projetée perpendiculairement à la lame).
def repere(d, face):
    y = -unit(d)
    z = unit(face - y * np.dot(face, y))
    return np.column_stack([np.cross(y, z), y, z])


# Cette méthode permet de construire la matrice de l'arme (repère arme → caméra) depuis le centre du manche H.
def matrice(H, R):
    M = np.eye(4)
    M[:3, :3] = R * S
    M[:3, 3] = np.asarray(H, float) - S * R @ GM
    return M


# Cette méthode permet de calculer le centre du manche qui met l'œil à (u, v, profondeur) pour une lame de direction b
# dont la face regarde le joueur, lorsqu'on écrit une clé en pensant au cadrage de l'œil.
def H_oeil(u, v, prof, b, roulis=0.0, recline=0.0):
    # recalage global (mesure du réticule sur le rendu v5 : le bord haut de la lame passait sur le réticule pendant
    # l'examen) : œil plus bas et à gauche, d'autant plus bas qu'il est proche (le bord s'écarte de l'œil en 1/prof)
    u, v = u + DU, v + DV * EX["d"] / prof
    e = np.array(pos(u, v, prof))
    R = repere(b, incliner(-e, recline))
    if roulis:
        R = Rotation.from_rotvec(R[:, 1] * math.radians(roulis)).as_matrix() @ R
    return e - S * R @ (OEIL - GM)


# Cette méthode permet d'incliner une direction vers le haut de `deg` degrés (I2 : face de la lame renversée en arrière,
# comme posée sur un pupitre, pour que son dos et les mains soient plus loin que l'œil).
def incliner(v, deg):
    v = unit(v)
    if not deg:
        return v
    axe = np.cross(v, [0.0, 1.0, 0.0])
    return Rotation.from_rotvec(unit(axe) * math.radians(deg)).apply(v)


# Cette méthode permet de tourner une direction autour d'un axe (degrés).
def tourne(v, axe, deg):
    return Rotation.from_rotvec(unit(axe) * math.radians(deg)).apply(np.asarray(v, float))


# --------------------------------------------------------------------------------------------------------------------
# Variantes : clés des mains (t, H), intention du poignet (t, direction, raideur, part du poids tenue), roulis de la face
# (t, degrés autour de la lame, ajouté à « face vers le joueur »), vue (t, lacet, roulis, tangage : ordre de
# motion.build_frames_track), regard (t, cible) et main gauche (phases).
# Direction d'examen : celle de R2 (pointe vers le haut gauche, 27°), un peu plus vers le fond ; seule la face tourne
# vers le joueur. Le dos de la lame regarde alors le bas gauche : la main gauche, dessous, reste dans le cadre (lame
# presque à plat, essai v1 : le dos, à 1,3 stud sous l'œil, sortait par le bas avec la main).
B_EX = unit([-0.87, 0.45, -0.2])
EX = {"u": 0.56, "v": 0.74, "d": 2.75}  # œil pendant l'examen avant recalage (repos : 0,63 ; 0,76 ; 3,62)
DU, DV = float(os.environ.get("I1_DU", -0.04)), float(os.environ.get("I1_DV", 0.045))
# contour approximatif de la lame (repère de l'arme), pour mesurer où son bord coupe la verticale du réticule
CONTOUR = [(0.2, -5.76), (-0.45, -4.5), (-0.53, -4.0), (-0.62, -3.5), (-0.71, -3.0), (-0.83, -2.5), (-0.91, -2.0),
           (-1.0, -1.5), (-1.08, -1.0), (-1.2, -0.5), (-1.25, 0.0), (1.4, 0.0), (1.41, -0.5), (1.34, -1.2), (1.12, -2.0),
           (0.99, -2.5), (0.87, -3.0), (0.66, -3.5), (0.41, -4.0), (0.25, -4.5)]


# Cette méthode permet d'écrire le début commun : la gauche lâche le manche, la lame tenue d'une main s'affaisse un peu,
# la droite la monte et la rapproche en tournant la face vers le joueur, la gauche la reçoit sous le dos (0,78 s).
def debut():
    h_ex = H_oeil(EX["u"], EX["v"], EX["d"], B_EX)
    mains = [(0.0, H_R2), (0.10, H_R2), (0.24, H_R2 + [0.0, -0.05, 0.0]),
             (0.78, h_ex + [0.0, -0.04, 0.0]), (0.92, h_ex)]
    inten = [(0.0, B_R2, 900.0, 1.0), (0.10, B_R2, 900.0, 1.0), (0.26, tourne(B_R2, [0, 0, 1], 4), 650.0, 0.85),
             (0.55, B_EX, 900.0, 0.95), (0.80, B_EX, 1500.0, 1.0)]
    return h_ex, mains, inten


# Cette méthode permet d'écrire la fin commune à partir de l'instant du sursaut ts : poussée du corps (0,16 s), la gauche
# s'arrache, la lame retombe par son poids, la gauche reprend le manche, on resoulève jusqu'à R2.
def fin(ts, H_avant, b_avant, pousse=(0.45, -0.55, -1.1)):
    H_p = np.asarray(H_avant, float) + np.array(pousse)
    mains = [(ts + 0.16, H_p), (ts + 0.45, H_p + [0.15, -0.35, 0.2]), (ts + 0.75, H_R2 + [0.1, -0.45, 0.0]),
             (ts + 1.25, H_R2 + [0.0, 0.03, 0.0]), (ts + 1.5, H_R2)]
    inten = [(ts, b_avant, 1500.0, 1.0), (ts + 0.12, tourne(b_avant, [0, 0, 1], -8), 900.0, 1.0),
             (ts + 0.22, tourne(b_avant, [0, 0, 1], -8), 40.0, 0.0), (ts + 0.55, tourne(B_R2, [0, 0, 1], 35), 60.0, 0.1),
             (ts + 0.7, B_R2, 700.0, 1.0), (ts + 1.5, B_R2, 900.0, 1.0)]
    return mains, inten


# Cette méthode permet de construire la variante A (la lame tire par à-coups, les mains retiennent).
def variante_A():
    h_ex, mains, inten = debut()
    # examen : on rapproche un peu et on incline la lame pour la regarder de biais, puis on revient
    b2 = tourne(B_EX, [0, 1, 0], -9)  # pointe un peu vers nous
    mains += [(1.35, H_oeil(0.55, 0.73, 2.65, b2)), (1.85, H_oeil(0.56, 0.74, 2.62, B_EX))]
    inten += [(1.0, B_EX, 1500.0, 1.0), (1.35, b2, 1300.0, 1.0), (1.85, B_EX, 1300.0, 1.0)]
    # verrou du regard à 2,0 s (murmure 1) : on se fige ; à-coups à 2,8 et 3,6 s (murmures 2, 3)
    h_fixe = H_oeil(0.56, 0.74, 2.62, B_EX)
    mains += [(2.8, h_fixe)]
    d1 = unit(-np.array(pos(0.56 + DU, 0.74 + DV * EX["d"] / 2.62, 2.62)) + [0.0, -0.18, 0.0])  # vers le visage, un peu
    # vers le bas : l'œil descend en approchant, pour que le bord haut de la lame reste sous le réticule
    mains += [(2.89, h_fixe + d1 * 0.36), (3.25, h_fixe + d1 * 0.24), (3.6, h_fixe + d1 * 0.24)]
    mains += [(3.69, h_fixe + d1 * 0.66), (4.05, h_fixe + d1 * 0.50), (4.4, h_fixe + d1 * 0.56)]
    bt = tourne(B_EX, [0, 1, 0], -12)  # pointe tirée vers le visage
    inten += [(2.8, B_EX, 1300.0, 1.0), (2.86, bt, 500.0, 1.0), (3.2, B_EX, 1300.0, 1.0), (3.6, B_EX, 1300.0, 1.0),
              (3.66, tourne(B_EX, [0, 1, 0], -15), 450.0, 1.0), (4.0, tourne(B_EX, [0, 1, 0], -4), 1300.0, 1.0)]
    ts = 4.42
    H_av = h_fixe + d1 * 0.56
    m2, i2 = fin(ts, H_av, tourne(B_EX, [0, 1, 0], -4))
    mains += [(ts, H_av)] + m2
    inten += [(ts - 0.02, tourne(B_EX, [0, 1, 0], -4), 1500.0, 1.0)] + i2[1:]
    return {
        "titre": "A : la lame tire par à-coups",
        "mains": mains, "intention": inten, "duree": ts + 1.5,
        "roulis": [(0.0, None), (0.8, 0.0), (ts, 0.0), (ts + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (ts, 0, 0, 0), (ts + 0.1, -1.0, 0.5, 2.5), (ts + 0.6, 0, 0, 0), (ts + 1.5, 0, 0, 0)],
        "regard": [(0.0, "joueur"), (0.55, (24, 6)), (0.95, (-20, 12)), (1.3, (6, -26)), (1.7, (-26, -4)),
                   (1.97, "joueur")],
        "gauche": {"lache": 0.10, "prise": 0.78, "chemin": [(0.0, sous_dos(-3.0))], "arrache": ts + 0.02,
                   "reprise": ts + 0.62},
        "murmures": [2.0, 2.8, 3.6], "sursaut": ts,
    }


# Cette méthode permet de construire la variante B (la lame dérive, la main gauche glisse vers l'œil puis monte devant
# la face, le sursaut l'arrache).
def variante_B():
    h_ex, mains, inten = debut()
    mains += [(1.4, H_oeil(0.56, 0.74, 2.68, B_EX)), (2.0, H_oeil(0.56, 0.74, 2.62, B_EX))]
    inten += [(1.0, B_EX, 1500.0, 1.0), (2.0, B_EX, 1500.0, 1.0)]
    # dérive lente vers le visage, sans à-coup (fascination)
    # (la main devant la face est 0,45 stud plus près que l'œil : œil à ≥ 2,45 pour garder l'avant-bras à 0,12)
    mains += [(3.0, H_oeil(0.56, 0.72, 2.58, B_EX)), (3.8, H_oeil(0.56, 0.70, 2.5, B_EX)),
              (4.38, H_oeil(0.56, 0.70, 2.45, B_EX))]
    # la main gauche quitte le dos à 2,8 s : la lame, tenue par la droite seule, s'affaisse un peu (la droite
    # remonte les mains pour garder l'œil à sa hauteur)
    bs = B_EX
    inten += [(2.8, B_EX, 1500.0, 1.0), (3.1, bs, 1000.0, 0.9), (4.38, bs, 1000.0, 0.9)]
    ts = 4.42
    H_av = H_oeil(0.56, 0.70, 2.45, B_EX)
    m2, i2 = fin(ts, H_av, bs)
    mains += [(ts, H_av)] + m2
    inten += i2[1:]
    return {
        "titre": "B : la main glisse vers l'œil",
        "mains": mains, "intention": inten, "duree": ts + 1.5,
        "roulis": [(0.0, None), (0.8, 0.0), (ts, 0.0), (ts + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (ts, 0, 0, 0), (ts + 0.1, -1.0, 0.5, 2.5), (ts + 0.6, 0, 0, 0), (ts + 1.5, 0, 0, 0)],
        "regard": [(0.0, "joueur"), (0.55, (24, 6)), (0.95, (-20, 12)), (1.3, (6, -26)), (1.7, (-26, -4)),
                   (1.97, "joueur")],
        # au murmure 2 (2,8 s) la main quitte le dos et passe devant la face ; elle glisse vers l'œil par pas
        # (murmure 3 à 3,5 s, puis 3,95 s) et s'arrête à un doigt de lui (bord de l'avant-bras à ≈ 0,15 du globe)
        "gauche": {"lache": 0.10, "prise": 0.78,
                   "chemin": [(0.0, sous_dos(-3.0)), (2.8, sous_dos(-3.0)), (2.97, [1.05, -2.8, 0.35]),
                              (3.15, [0.95, -2.55, 0.5]), (3.5, [0.95, -2.5, 0.5]), (3.8, [0.68, -2.0, 0.5]),
                              (3.95, [0.66, -1.95, 0.5]), (4.3, [0.46, -1.62, 0.5]), (4.42, [0.45, -1.6, 0.5])],
                   "arrache": ts + 0.02, "reprise": ts + 0.62},
        "murmures": [2.0, 2.8, 3.5], "sursaut": ts,
    }


# Cette méthode permet de construire la variante C (on tourne la lame, la pupille contre-tourne ; la vue se penche
# vers l'œil, qui prend le réticule ; la tête se rejette en arrière).
def variante_C():
    h_ex, mains, inten = debut()
    mains += [(1.5, H_oeil(0.56, 0.74, 2.7, B_EX)), (2.1, H_oeil(0.56, 0.74, 2.66, B_EX))]
    inten += [(1.0, B_EX, 1500.0, 1.0), (2.1, B_EX, 1500.0, 1.0)]
    # on se penche : la vue plonge (tangage -8°) et l'œil monte vers le réticule en se rapprochant
    mains += [(3.3, H_oeil(0.555, 0.72, 2.55, B_EX)), (4.3, H_oeil(0.53, 0.62, 2.12, B_EX)),
              (4.4, H_oeil(0.53, 0.615, 2.1, B_EX))]
    inten += [(3.3, B_EX, 1500.0, 1.0), (4.3, B_EX, 1500.0, 1.0)]
    ts = 4.42
    H_av = H_oeil(0.53, 0.615, 2.1, B_EX)
    m2, i2 = fin(ts, H_av, B_EX, pousse=(0.45, -0.85, -1.1))
    mains += [(ts, H_av)] + m2
    inten += i2[1:]
    return {
        "titre": "C : le regard ne lâche pas, la vue se penche",
        "mains": mains, "intention": inten, "duree": ts + 1.5,
        # examen : on fait tourner la lame sur elle-même (+24° puis -20°) ; après le verrou, on la tourne encore (+26°)
        # et la pupille contre-tourne pour rester sur le joueur
        "roulis": [(0.0, None), (0.8, 0.0), (1.0, 0.0), (1.45, 24.0), (1.95, -20.0), (2.35, 0.0), (2.6, 0.0),
                   (3.15, 26.0), (3.6, 26.0), (4.1, 4.0), (ts, 0.0), (ts + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (3.3, 0, 0, 0), (4.3, 0, 0, -8.0), (ts, 0, 0, -8.0), (ts + 0.12, -1.5, 0.8, 3.0),
                (ts + 0.6, 0, 0, -0.5), (ts + 1.5, 0, 0, 0)],
        "regard": [(0.0, "joueur"), (0.55, (24, 6)), (1.0, (-22, 12)), (1.5, (8, -26)), (2.0, "joueur")],
        "gauche": {"lache": 0.10, "prise": 0.78, "chemin": [(0.0, sous_dos(-3.0))], "arrache": ts + 0.02,
                   "reprise": ts + 0.62},
        "murmures": [2.0, 2.6, 3.4], "sursaut": ts,
    }


VARIANTES = {"A": variante_A, "B": variante_B, "C": variante_C}


# --------------------------------------------------------------------------------------------------------------------
# Cette méthode permet d'interpoler les clés des mains (PCHIP), avec leurs dérivées, lorsqu'on simule la lame.
def trajet(mains):
    mains = sorted(mains, key=lambda k: k[0])
    ts = [k[0] for k in mains]
    f = PchipInterpolator(ts, np.array([np.asarray(k[1], float) for k in mains]), axis=0)
    return f, f.derivative(2)


# Cette méthode permet de lire l'intention du poignet à l'instant t (direction en interpolation sphérique, raideur et
# part du poids tenue lissées), comme specs_a7.intention.
def intention(inten, t):
    inten = sorted(inten, key=lambda k: k[0])
    ts = [k[0] for k in inten]
    i = min(max(int(np.searchsorted(ts, t)) - 1, 0), len(ts) - 2)
    t0, d0, k0, c0 = inten[i]
    t1, d1, k1, c1 = inten[i + 1]
    a = lisse((t - t0) / (t1 - t0)) if t1 > t0 else 1.0
    d0, d1 = unit(d0), unit(d1)
    ang = math.acos(np.clip(d0.dot(d1), -1, 1))
    d = d0 if ang < 1e-6 else (math.sin((1 - a) * ang) * d0 + math.sin(a * ang) * d1) / math.sin(ang)
    return unit(d), k0 + (k1 - k0) * a, c0 + (c1 - c0) * a


# Cette méthode permet de lire une table de valeurs scalaires ou vectorielles (PCHIP) à l'instant t.
def table(cles, t, j):
    ts = [k[0] for k in cles]
    if len(ts) == 1:
        return cles[0][j]
    return float(PchipInterpolator(ts, [k[j] for k in cles])(min(max(t, ts[0]), ts[-1])))


# Cette méthode permet de lire la vue (lacet, roulis, tangage) à l'instant t.
def vue(var, t):
    yaw, roll, pitch = [table(var["vue"], t, j) for j in (1, 2, 3)]
    # I2 : petite secousse de vue à chaque à-coup (saccade puis oscillation amortie de secousse.py, ≤ 1,5°)
    for tm, amp in var.get("secousses", []):
        a = sec.secousse(t, amp, 0.16, tm)
        pitch, yaw, roll = pitch + sec.AXE[0] * a, yaw + sec.AXE[1] * a, roll + sec.AXE[2] * a
    return [yaw, roll, pitch]


# Cette méthode permet de simuler la lame (pendule 3D accroché aux mains) sur toute la piste ; renvoie la direction de
# la lame à chaque image.
def simuler(var):
    _, acc = trajet(var["mains"])
    T = var["duree"]
    d, w = unit(B_R2), np.zeros(3)

    # Cette méthode permet de calculer les dérivées (d', ω') à l'instant t.
    def deriv(t, d, w):
        d = unit(d)
        yaw, roll, pitch = vue(var, t)
        Vr = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
        g = Vr.T @ np.array([0.0, -G, 0.0])
        tau = M_LAME * L_CM * np.cross(d, g - acc(min(t, T)))
        tgt, k, comp = intention(var["intention"], t)
        tau -= comp * M_LAME * L_CM * np.cross(tgt, g)
        axis = np.cross(d, tgt)
        s = np.linalg.norm(axis)
        if s > 1e-9:
            tau += k * math.atan2(s, d.dot(tgt)) * axis / s
        tau -= (AMORT + 2 * ZETA * math.sqrt(k * I_PIVOT)) * w
        wd = tau / I_PIVOT
        wd -= d * d.dot(wd)
        return np.cross(w, d), wd

    dt = 1 / HZ
    out = []
    n = int(round(T * FPS)) + 1
    for i in range(int(round(T * HZ)) + 1):
        t = i * dt
        if i % (HZ // FPS) == 0 and len(out) < n:
            out.append(d.copy())
        k1 = deriv(t, d, w)
        k2 = deriv(t + dt / 2, d + dt / 2 * k1[0], w + dt / 2 * k1[1])
        k3 = deriv(t + dt / 2, d + dt / 2 * k2[0], w + dt / 2 * k2[1])
        k4 = deriv(t + dt, d + dt * k3[0], w + dt * k3[1])
        d = unit(d + dt / 6 * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0]))
        w = w + dt / 6 * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1])
        w -= d * d.dot(w)
    while len(out) < n:
        out.append(d.copy())
    return out


# Cette méthode permet de calculer l'angle signé (degrés) qui amène a sur b autour de l'axe y.
def angle_autour(a, b, y):
    return math.degrees(math.atan2(np.cross(a, b).dot(y), a.dot(b)))


# Cette méthode permet de poser l'arme image par image : direction simulée, face tournée vers le joueur avec le roulis
# de la variante, raccord à la face de R2 aux deux bouts, et R2 exact à la première et à la dernière image.
def poser_arme(var, dirs):
    f, _ = trajet(var["mains"])
    n = len(dirs)
    cles = var["roulis"]
    # roulis de raccord : écart entre « face vers le joueur » et la face de R2 au premier instant et au dernier
    out = []
    for i, d in enumerate(dirs):
        t = i / FPS
        H = f(t)
        y = -unit(d)
        eye = H + d * S * (GM[1] - OEIL[1])
        fc = incliner(-eye, table(var["recline"], t, 1)) if var.get("recline") else -eye
        if var.get("lacet_face"):  # I2 : face tournée autour de la verticale (lame dressée vue de profil)
            fc = tourne(fc, [0.0, 1.0, 0.0], table(var["lacet_face"], t, 1))
        zc = unit(fc - y * np.dot(fc, y))
        out.append({"t": t, "H": H, "d": d, "y": y, "zc": zc})
    z_r2 = R_R2[:, 2]
    r0 = angle_autour(out[0]["zc"], unit(z_r2 - out[0]["y"] * z_r2.dot(out[0]["y"])), out[0]["y"])
    r1 = angle_autour(out[-1]["zc"], unit(z_r2 - out[-1]["y"] * z_r2.dot(out[-1]["y"])), out[-1]["y"])
    vals = [(t, r0 if v is None and t < 1 else (r1 if v is None else v)) for t, v in cles]
    ts = [v[0] for v in vals]
    rf = PchipInterpolator(ts, [v[1] for v in vals])
    poses = []
    for i, o in enumerate(out):
        rl = float(rf(min(o["t"], ts[-1])))
        z = tourne(o["zc"], o["y"], rl)
        R = np.column_stack([np.cross(o["y"], z), o["y"], z])
        poses.append({"t": o["t"], "H": o["H"], "R": R, "roulis": rl})
    # raccords exacts
    poses[0]["H"], poses[0]["R"] = H_R2.copy(), R_R2.copy()
    for k in range(1, 6):
        i = n - 1 - k
        a = k / 6
        poses[i]["R"] = Slerp([0, 1], Rotation.from_matrix([R_R2, poses[i]["R"]]))([a]).as_matrix()[0]
    poses[-1]["H"], poses[-1]["R"] = H_R2.copy(), R_R2.copy()
    return poses


# Cette méthode permet de donner le point de la main gauche sur l'arme (repère de l'arme) à l'instant t, le long de son
# chemin (PCHIP) : sous le dos, ou devant la face (B).
def point_gauche(g, t):
    cles = g["chemin"]
    if len(cles) == 1:
        return np.asarray(cles[0][1], float)
    ts = [k[0] for k in cles]
    return PchipInterpolator(ts, np.array([np.asarray(k[1], float) for k in cles]), axis=0)(min(max(t, ts[0]), ts[-1]))


# Cette méthode permet de placer le poignet gauche à chaque image : sur le manche, en vol libre (lâcher, prise sous le
# dos, arrachement, reprise du manche), ou sur son chemin le long de l'arme.
def poignets_gauches(var, poses):
    g = var["gauche"]
    Ms = [matrice(p["H"], p["R"]) for p in poses]
    n = len(poses)

    # Cette méthode permet de donner le point d'attache sur l'arme à l'image i (repère caméra).
    def attache(i):
        t = i / FPS
        if t < g["lache"] or t >= g["reprise"]:
            return pl.apply(Ms[i], MANCHE_G)
        p = point_gauche(g, t)
        return pl.apply(Ms[i], p)

    i_l, i_p = int(round(g["lache"] * FPS)), int(round(g["prise"] * FPS))
    i_a, i_r = int(round(g["arrache"] * FPS)), int(round(g["reprise"] * FPS))
    out = []
    for i in range(n):
        if i_l < i < i_p:
            # lâcher → prise : descend sous la lame, la longe vers la gauche, remonte sous le dos
            s = (i - i_l) / (i_p - i_l)
            A, B = attache(i_l), attache(i_p)
            p = A + (B - A) * lisse(s) + 0.5 * Ms[i][:3, 0] / S * math.sin(math.pi * s)
        elif i_a < i < i_r:
            # arrachement : la main part d'un coup vers le bas (hors champ), puis remonte prendre le manche
            A, B = attache(i_a), attache(i_r)
            bas = A + np.array([-0.2, -1.6, 0.35])
            s = (i - i_a) / (i_r - i_a)
            if s < 0.3:
                e = 1 - (1 - s / 0.3) ** 3
                p = A + (bas - A) * e
            else:
                e = lisse((s - 0.3) / 0.7)
                p = bas + (B - bas) * e + np.array([0.0, -0.3, 0.0]) * math.sin(math.pi * e)
        else:
            p = attache(i)
        out.append(p)
    return out, Ms


# --------------------------------------------------------------------------------------------------------------------
# Bras au style du jeu : reprise de la recherche de specs_h3 (fonctions copiées, specs_h3 calcule sa piste à l'import).
U, L = pl.UPPER, pl.LOWER
ALLONGE = (U + L) * pl.MAX_REACH
DEMI = 0.47
LARGEUR_MAX = 0.12
COUVERTURE_MAX = 0.25
POLES = [None, (1.0, 0.0, 0.3), (1.0, 0.6, 0.2), (1.0, -0.4, 0.8), (0.3, 1.0, 0.0), (0.6, -1.0, 0.3)]
DX = np.arange(-0.5, 3.51, 0.5)
DY = np.arange(-3.5, 1.51, 0.25)
DZ = np.arange(-2.5, 1.51, 0.25)
K = 100
LIEN, LIEN_POLE = 3.0, 4.0


# Cette méthode permet de dire si des points (N, 3) de l'espace caméra touchent le cadre 16:9 au FOV 90° (avec marge).
def dans_cadre(P, marge=0.0):
    d = -P[..., 2]
    return (d > -marge) & (np.abs(P[..., 0]) < 16 / 9 * d + marge * 2.04) & (np.abs(P[..., 1]) < d + marge * 1.42)


# Cette méthode permet de calculer les coudes de candidats (épaules (N, 3), un poignet, une direction de coude).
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


# Cette méthode permet de noter les candidats d'un bras sur une image (comme specs_h3.noter) : haut de bras ou coude
# dans le cadre exclu, avant-bras trop large et couverture pénalisés, écart à l'épaule de base compté.
def noter(side, wrist, base, offs, pole):
    sgn = 1.0 if side == "Right" else -1.0
    sh = base[None, :] + offs * np.array([sgn, 1.0, 1.0])[None, :]
    pv = pl.POLE[side] if pole is None else np.array([sgn * pole[0], pole[1], pole[2]])
    el, d = coudes(sh, wrist, pv)
    ok = (d <= ALLONGE) & (d >= (U + L) * pl.MIN_REACH)
    t = np.linspace(0, 1, 9)[None, :, None]
    haut = sh[:, None, :] + (el - sh)[:, None, :] * t
    haut_vu = dans_cadre(haut, DEMI).any(axis=1)
    tf = np.linspace(0, 1, 24)[None, :, None]
    av = el[:, None, :] + (wrist[None, None, :] - el[:, None, :]) * tf
    vu = dans_cadre(av)
    prof = np.maximum(-av[..., 2], 1e-3)
    larg = np.where(vu, 0.85 / (prof * 2 * 16 / 9), 0.0)
    lmax = larg.max(axis=1)
    u_ = av[..., 0] / (prof * 16 / 9) / 2
    v_ = -av[..., 1] / prof / 2
    pas = np.hypot(np.diff(u_, axis=1), np.diff(v_, axis=1) * 9 / 16)
    vu2 = vu[:, 1:] & vu[:, :-1]
    couv = (0.5 * (larg[:, 1:] + larg[:, :-1]) * pas * vu2).sum(axis=1) * 16 / 9
    proche = np.minimum.reduce([np.linalg.norm(av[:, k, :], axis=1) for k in range(av.shape[1])])
    cout = (0.3 * np.linalg.norm(offs, axis=1) + 1e4 * haut_vu + 300 * np.maximum(lmax - LARGEUR_MAX, 0)
            + 300 * np.maximum(couv - COUVERTURE_MAX / 2, 0) + 2.0 * couv + 1e4 * (proche < 0.7) + 1e5 * ~ok)
    return cout, sh, couv, lmax, haut_vu


# Cette méthode permet de chercher le chemin continu des épaules et des coudes d'un bras (Viterbi), épaule et coude de
# la tenue validée imposés à la première et à la dernière image.
def chemin_bras(side, poignets, Hs):
    offs = np.array([(x, y, z) for x in DX for y in DY for z in DZ])
    sgn = np.array([1.0 if side == "Right" else -1.0, 1.0, 1.0])
    n = len(poignets)
    etats = []
    for i, (wrist, H) in enumerate(zip(poignets, Hs)):
        dH = np.asarray(H) - H_R2
        base = EP_R2[side] + 0.2 * np.array([dH[0], dH[1], 0.0])
        d_rep = ((EP_R2[side] - base) * sgn)[None, :]
        c0, sh0, cv0, l0, hv0 = noter(side, wrist, base, d_rep, None)
        if i == 0 or i == n - 1:
            etats.append([(c0[0], sh0[0], 0, cv0[0], l0[0], hv0[0])])
            continue
        cand = [(c0[0] - 1.0, sh0[0], 0, cv0[0], l0[0], hv0[0])] if c0[0] < 1.0 else []
        for k, pole in enumerate(POLES):
            c, sh, cv, lm, hv = noter(side, wrist, base, offs, None if pole is None else np.array(pole))
            for j in np.argsort(c)[:K]:
                cand.append((c[j], sh[j], k, cv[j], lm[j], hv[j]))
        cand.sort(key=lambda x: x[0])
        etats.append(cand[:K])
    prev = np.array([c[0] for c in etats[0]])
    retours = []
    for i in range(1, n):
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
    return [etats[i][j] for i, j in enumerate(choix)], etats


# Cette méthode permet de chercher l'avant-bras gauche « en travers » d'une image (I2) : directions autour de celle
# demandée, épaules derrière le coude ; garde le bras valide le plus fin, proche de la direction demandée et de celle de
# l'image précédente ; mêlé à celui de la recherche générale selon le poids demandé.
def travers_cherche(side, wrist, arm0, force, d_prec):
    base, w = pl.unit(force[0]), force[1]
    d0 = pl.unit(arm0["elbow"] - arm0["wrist"])
    best = None
    for pitch in (-10, -5, 0, 5, 10, 15, 20):
        for vers in (0, 6, 12, 18, 24, 30):
            dd = tourne(tourne(base, [0.0, 0.0, 1.0], pitch), [0.0, 1.0, 0.0], vers)
            fd = pl.unit((1 - w) * d0 + w * dd)
            coude = wrist + fd * pl.LOWER
            for o in ((0.3, -0.3, 1.5), (0.0, -1.0, 1.0), (0.8, -0.5, 1.2), (-0.5, -0.8, 1.2), (0.0, -1.5, 0.3)):
                a2 = pl.solve_arm(side, wrist, coude + np.array(o), pl.POLE[side], fd)
                if pl.check_arm(a2):
                    continue
                cout = (largeur_reelle(a2) + 0.002 * (abs(pitch) + vers)
                        + (0.5 * float(np.linalg.norm(fd - d_prec)) if d_prec is not None else 0.0))
                if best is None or cout < best[0]:
                    best = (cout, a2)
    return best[1] if best else arm0


# Cette méthode permet de résoudre les deux bras de toutes les images (épaules lissées quand le lissage ne crée pas de
# défaut) ; renvoie les bras et le rapport par image.
def bras(poignets, Hs, force=None):
    res = {s: [] for s in ("Right", "Left")}
    rapport = {}
    prec = {}
    for side in ("Right", "Left"):
        ch, etats = chemin_bras(side, poignets[side], Hs)
        sh = np.array([c[1] for c in ch])
        p = np.pad(sh, ((2, 2), (0, 0)), mode="edge")
        noyau = np.array([1, 4, 6, 4, 1], float) / 16
        lis = sum(noyau[j] * p[j:j + len(sh)] for j in range(5))
        lis[0], lis[-1] = sh[0], sh[-1]
        for i, (c, s_) in enumerate(zip(ch, lis)):
            sgn = 1.0 if side == "Right" else -1.0
            pole = pl.POLE[side] if POLES[c[2]] is None else np.array([sgn * POLES[c[2]][0], POLES[c[2]][1], POLES[c[2]][2]])
            arm = pl.solve_arm(side, poignets[side][i], s_, pole)
            if pl.check_arm(arm):
                arm = pl.solve_arm(side, poignets[side][i], c[1], pole)
            if pl.check_arm(arm):
                # le contrôle du rig (boîtes) est plus strict que la note : candidat valide le plus proche de l'épaule
                # choisie, à la même direction de coude si possible
                for cc in sorted(etats[i], key=lambda e: (e[2] != c[2], np.linalg.norm(e[1] - c[1]))):
                    pc = pl.POLE[side] if POLES[cc[2]] is None else np.array([sgn * POLES[cc[2]][0], POLES[cc[2]][1],
                                                                              POLES[cc[2]][2]])
                    a2 = pl.solve_arm(side, poignets[side][i], cc[1], pc)
                    if not pl.check_arm(a2):
                        arm = a2
                        break
            if side == "Left" and force and force[i][1] > 0:
                # I2 : avant-bras gauche en travers sous la lame : on cherche, autour de la direction demandée
                # (inclinaison -10..+20°, vers la caméra 0..30°), la direction et l'épaule du bras valide le plus fin
                arm = travers_cherche(side, poignets[side][i], arm, force[i], prec.get(i - 1))
                prec[i] = pl.unit(arm["elbow"] - arm["wrist"])
            res[side].append(arm)
        rapport[side] = [{"couverture": round(float(c[3]), 3), "largeur": round(float(c[4]), 3),
                          "haut_de_bras_vu": bool(c[5]), "pole": c[2]} for c in ch]
    return res, rapport


# --------------------------------------------------------------------------------------------------------------------
# Cette méthode permet de donner la direction du regard (espace caméra) à l'instant t : le joueur, ou un décalage
# (lacet, tangage en degrés) depuis la normale de la face ; saccades de 2 images entre deux cibles.
def regard(var, t, R, eye):
    cles = var["regard"]

    # Cette méthode permet de convertir une cible en direction (espace caméra).
    def dir_de(c):
        if c == "joueur":
            return unit(-eye)
        yaw, pitch = map(math.radians, c)
        g = Rotation.from_euler("yx", [yaw, pitch]).apply(pl.IRIS_GAZE0)
        return unit(R @ g)

    i = max(k for k, c in enumerate(cles) if c[0] <= t + 1e-9)
    cur = dir_de(cles[i][1])
    if i == 0:
        return cur
    prev = dir_de(cles[i - 1][1])
    a = lisse((t - cles[i][0]) / 0.067)
    return unit((1 - a) * prev + a * cur)


# Cette méthode permet de construire une variante : simulation, arme, poignets, bras, pupille, mesures par image.
def construire(nom):
    var = VARIANTES[nom]()
    dirs = simuler(var)
    poses = poser_arme(var, dirs)
    gauches, Ms = poignets_gauches(var, poses)
    droits = [pl.apply(M, POMMEAU) for M in Ms]
    Hs = [p["H"] for p in poses]
    force = None
    if var.get("avant_bras_gauche"):
        force = [var["avant_bras_gauche"](i / FPS) for i in range(len(poses))]
    arms, rap = bras({"Right": droits, "Left": gauches}, Hs, force)
    frames, mes = [], []
    for i, p in enumerate(poses):
        t = p["t"]
        R, M = p["R"], Ms[i]
        eye = pl.apply(M, OEIL)
        piv = pl.apply(M, pl.REP["PivotOeil"])
        gdir = regard(var, t, R, eye)
        P, asked = motion.pupil_toward(R, piv, gdir)
        yaw, roll, pitch = vue(var, t)
        V = np.eye(4)
        V[:3, :3] = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
        a = {s: arms[s][i] for s in ("Right", "Left")}
        frames.append({"t": t, "M": M, "R": R, "vue": V, "arms": a, "pupil": P, "asked": asked, "w": 0.0})
        gaze = R @ P @ pl.IRIS_MODEL
        u, v, _ = pl.project(eye)
        croix = []
        pts = [pl.project(pl.apply(M, [x, y, 0.0])) for x, y in CONTOUR]
        for (u0, v0, _), (u1, v1, _) in zip(pts, pts[1:] + pts[:1]):
            if (u0 - 0.5) * (u1 - 0.5) <= 0 and u0 != u1:
                croix.append(v0 + (v1 - v0) * (0.5 - u0) / (u1 - u0))
        dedans = len(croix) >= 2 and min(croix) <= 0.5 <= max(croix)
        mes.append({
            "image": i, "t": round(t, 3),
            "bord_au_centre_v": round(min(croix), 3) if croix else None, "reticule_dans_lame": bool(dedans),
            "oeil_uv": [round(u, 3), round(v, 3)], "oeil_prof": round(float(-eye[2]), 3),
            "oeil_pct_hauteur": round(100 * GLOBE * S / (2 * -eye[2]), 1),
            "pupille_joueur_deg": round(math.degrees(math.acos(np.clip(gaze.dot(unit(-eye)), -1, 1))), 1),
            "pupille_demandee_deg": round(asked, 1),
            "largeur_droit": round(float(pl.apparent_width(a["Right"]) or 0.0), 3),
            "largeur_gauche": round(float(pl.apparent_width(a["Left"]) or 0.0), 3),
            "largeur_droit_max": rap["Right"][i]["largeur"], "largeur_gauche_max": rap["Left"][i]["largeur"],
            "couverture_bras": round(rap["Right"][i]["couverture"] + rap["Left"][i]["couverture"], 3),
            "defauts": pl.check_arm(a["Right"]) + pl.check_arm(a["Left"]),
            "pointe_uv": [round(x, 3) for x in pl.project(pl.apply(M, pl.REP["Pointe"]))[:2]],
            "roulis": round(p["roulis"], 1), "vue": [round(x, 2) for x in (yaw, roll, pitch)],
            "face_cos": round(float(R[:, 2].dot(unit(-eye))), 3),
            "largeur_reelle_droit": largeur_reelle(a["Right"]), "largeur_reelle_gauche": largeur_reelle(a["Left"]),
        })
    return var, frames, mes


# Cette méthode permet de mesurer la largeur max d'un avant-bras à l'écran (part de la largeur d'écran) sur sa partie
# dans le cadre (comme controle_h3) ; 0 s'il est hors du cadre.
def largeur_reelle(a):
    best = 0.0
    for t in np.linspace(0, 1, 40):
        p = a["wrist"] + (a["elbow"] - a["wrist"]) * t
        if pl.project(p)[2]:
            best = max(best, 0.85 / (-p[2] * 2 * 16 / 9))
    return round(best, 3)


# Cette méthode permet de résumer les mesures d'une variante (tableau du compte rendu).
def resume(var, frames, mes):
    i_fix = int(round(var["murmures"][0] * FPS)) + 3
    i_s = int(round(var["sursaut"] * FPS))
    fixe = mes[i_fix:i_s]
    ang = [0.0]
    for a, b in zip(frames, frames[1:]):
        ang.append(math.degrees(Rotation.from_matrix(a["R"].T @ b["R"]).magnitude()))
    tip = np.array([pl.apply(f["M"], pl.REP["Pointe"]) for f in frames])
    vt = np.r_[0, np.linalg.norm(np.diff(tip, axis=0), axis=1) * FPS]
    return {
        "titre": var["titre"], "duree_s": round(var["duree"], 2), "images": len(frames),
        "murmures_s": var["murmures"], "sursaut_s": var["sursaut"],
        "oeil_repos_pct": mes[0]["oeil_pct_hauteur"], "oeil_max_pct": max(m["oeil_pct_hauteur"] for m in mes),
        "oeil_uv_au_plus_proche": max(mes, key=lambda m: m["oeil_pct_hauteur"])["oeil_uv"],
        "pupille_joueur_fixe_max_deg": max(m["pupille_joueur_deg"] for m in fixe),
        "pupille_demandee_max_deg": max(m["pupille_demandee_deg"] for m in mes),
        "avant_bras_max": max(max(m["largeur_droit_max"], m["largeur_gauche_max"]) for m in mes),
        "images_avant_bras_plus_de_0_12": [m["image"] for m in mes if max(m["largeur_droit_max"], m["largeur_gauche_max"]) > 0.125],
        "couverture_bras_max": max(m["couverture_bras"] for m in mes),
        "defauts": [(m["image"], m["defauts"]) for m in mes if m["defauts"]],
        "rotation_arme_max_deg_image": round(max(ang), 1),
        "images_rotation_plus_de_15": [i for i, a in enumerate(ang) if a > 15],
        "pointe_vitesse_max": round(float(vt.max()), 1),
        "bord_au_centre_v_min_avant_sursaut": min((m["bord_au_centre_v"] for m in mes[:i_s] if m["bord_au_centre_v"]),
                                                  default=None),
        "images_reticule_dans_lame": [m["image"] for m in mes if m["reticule_dans_lame"]],
        "reticule_dans_lame_s": round(sum(m["reticule_dans_lame"] for m in mes) / FPS, 2),
        "avant_bras_reel_max": max(max(m["largeur_reelle_droit"], m["largeur_reelle_gauche"]) for m in mes),
        "images_avant_bras_reel_plus_de_0_125": [m["image"] for m in mes
                                                 if max(m["largeur_reelle_droit"], m["largeur_reelle_gauche"]) > 0.125],
        "face_cos_min_tenue": min(m["face_cos"] for m in mes[int(0.9 * FPS):i_s]),
        "face_cos_au_plus_proche": max(mes, key=lambda m: m["oeil_pct_hauteur"])["face_cos"],
        # à-coups : gain de taille de l'œil (points de hauteur d'écran) dans les 3 images (0,10 s) qui suivent chaque murmure
        "acoups_gain_pts_012s": [round(max(mes[min(int(round(tm * FPS)) + k, len(mes) - 1)]["oeil_pct_hauteur"]
                                           for k in range(4)) - mes[int(round(tm * FPS))]["oeil_pct_hauteur"], 1)
                                 for tm in var["murmures"]],
    }


if __name__ == "__main__":
    out = sys.argv[1]
    noms = sys.argv[2:] or list(VARIANTES)
    os.makedirs(out, exist_ok=True)
    poses, rapports = [], {}
    for nom in noms:
        var, frames, mes = construire(nom)
        poses += motion.to_json("Inspect" + nom, frames)
        rapports[nom] = {"resume": resume(var, frames, mes), "par_image": mes}
        print(nom, json.dumps(rapports[nom]["resume"], ensure_ascii=False))
    json.dump(poses, open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(rapports, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1,
              default=float)
