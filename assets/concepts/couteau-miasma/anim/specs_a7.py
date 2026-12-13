"""Attaque 1 de l'étape A7 (#694) : descente vers le bas gauche, levée tranchante, chute par le poids, relevé.

Retour de l'utilisateur (12/12) : la vue tourne avec le coup ; les bras et l'arme partent vraiment en bas à gauche, pointe
vers le sol, puis on l'arrache en diagonale vers le haut droit ; en haut elle ne revient pas en arrière, elle tombe par
son poids, puis on la resoulève jusqu'au repos. Les mains restent à la distance du repos (l'arme grande et proche), le
coude peut plier.

Construction :
- les mains (milieu des prises) suivent un trajet à l'écran calé sur la référence 05 (taille montante, 49,7 → 52,9 s),
  interpolé en PCHIP, toujours à la profondeur du repos (± 15 %) ;
- la lame est un pendule 3D accroché aux mains (direction d, vitesse angulaire ω) : gravité, accélération des mains,
  poignet qui la tire vers une intention (raideur variable : souple à la descente, ferme à la levée, presque nulle à la
  chute, moyenne au relevé), amortissement ; RK4 à 240 Hz, échantillonné à 30 i/s. La chute et le retard sortent du
  modèle ;
- roulis : le fil (-X) tourné vers le sens du mouvement quand la lame va vite, la face de l'œil vers le joueur quand
  elle va lentement ;
- la vue tourne et plonge avec le coup (lacet, tangage, roulis), le viewmodel est donné dans l'espace de la caméra.
"""

import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
from specs_a2bis import REST, pos  # noqa: E402

FPS = 30
HZ = 240
S = REST["scale"]
GRIPS = {"Right": np.array(REST["grip_Right"], float), "Left": np.array(REST["grip_Left"], float)}
G = 70.0
M_LAME, L_CM, L_LAME = 3.0, 3.1, 5.5  # masse, centre de masse depuis les mains, longueur (échelle 0,95)
I_PIVOT = M_LAME * (L_CM**2 + L_LAME**2 / 12)

# Trajet des mains (t, u, v, profondeur) : repos, descente bas gauche, levée en diagonale, haut droit, chute à droite,
# relevé. Profondeur du repos E : 3,4 (limite +15 % : 3,9).
MAINS = [
    (0.00, 0.78, 0.92, 3.4),
    (0.20, 0.55, 0.90, 3.2),
    (0.40, 0.33, 0.84, 3.0),
    (0.52, 0.33, 0.85, 3.0),
    (0.66, 0.45, 0.80, 3.2),
    (0.78, 0.66, 0.64, 3.4),
    (0.88, 0.78, 0.58, 3.5),
    (1.10, 0.86, 0.86, 3.4),
    (1.30, 0.84, 1.00, 3.2),
    (1.45, 0.82, 1.00, 3.1),
    (2.10, 0.78, 0.92, 3.4),
]
# Intention du poignet (t, direction visée par la lame, raideur) : la raideur dit à quel point les mains imposent la
# direction ; entre deux clés, direction en interpolation sphérique, raideur linéaire.
# La lame tourne dans le sens des aiguilles d'une montre vue du joueur (comme la référence 05 à 51,5 → 52,2 s) : pendue
# vers le bas gauche, elle passe par le haut gauche et le haut, arrive en haut à droite, puis continue de tourner du même
# côté en tombant à droite, devant : jamais de retour par le même chemin.
BAS_GAUCHE = [-0.62, -0.62, -0.48]  # pointe vers le sol, devant à gauche : la lame reste dans le cadre, couchée vers le bas gauche
HAUT_GAUCHE = [-0.62, 0.7, -0.35]
HAUT = [0.1, 0.92, -0.38]
HAUT_DROIT = [0.75, 0.55, -0.38]
BAS_DROIT_AVANT = [0.55, -0.5, -0.67]
# (t, direction visée, raideur, part du poids tenue par le poignet)
INTENTION = [
    (0.00, REST["b"], 260.0, 1.0),
    (0.12, BAS_GAUCHE, 70.0, 0.2),
    (0.45, BAS_GAUCHE, 120.0, 0.3),
    (0.52, BAS_GAUCHE, 220.0, 0.6),
    (0.62, HAUT_GAUCHE, 2400.0, 1.0),
    (0.72, HAUT, 2000.0, 1.0),
    (0.80, HAUT_DROIT, 1300.0, 0.8),
    (0.88, BAS_DROIT_AVANT, 60.0, 0.0),
    (1.30, BAS_DROIT_AVANT, 50.0, 0.0),
    (1.55, REST["b"], 600.0, 1.0),
    (2.10, REST["b"], 900.0, 1.0),
]
AMORT, ZETA = 8.0, 0.65  # amortissement propre, plus celui du poignet (fraction du critique) quand il tient
# Vue (t, lacet, tangage, roulis) en degrés : lacet positif = vers la gauche, tangage négatif = la vue plonge.
VUE = [
    (0.00, 0.0, 0.0, 0.0),
    (0.40, 6.0, -9.0, 4.0),
    (0.52, 6.0, -9.0, 4.0),
    (0.80, -10.0, 3.0, -5.0),
    (1.00, -13.0, 0.0, -6.0),
    (1.35, -8.0, -5.0, -3.0),
    (2.10, 0.0, 0.0, 0.0),
]
T_FIN = MAINS[-1][0]
# H1 : résistance de la cible à l'impact, (début, fin, amortissement ajouté au début, qui décroît jusqu'à 0 à la fin) ;
# vide par défaut (aucun effet)
FREIN = []
SUIVI_EPAULES = 0.2
ROULIS_MAX = math.radians(30)


# Cette méthode permet de normaliser un vecteur lorsqu'on construit une direction.
def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


# Cette méthode permet d'interpoler le trajet des mains (PCHIP sur les positions caméra des clés) et ses dérivées.
def trajet_mains():
    ts = [k[0] for k in MAINS]
    P = np.array([pos(u, v, d) for _, u, v, d in MAINS])
    f = PchipInterpolator(ts, P, axis=0)
    return f, f.derivative(), f.derivative(2)


# Cette méthode permet de lire l'intention du poignet à l'instant t (direction visée, raideur, part du poids tenue).
def intention(t):
    ts = [k[0] for k in INTENTION]
    i = min(max(np.searchsorted(ts, t) - 1, 0), len(ts) - 2)
    t0, d0, k0, c0 = INTENTION[i]
    t1, d1, k1, c1 = INTENTION[i + 1]
    a = min(max((t - t0) / (t1 - t0), 0.0), 1.0)
    a = a * a * (3 - 2 * a)
    d0, d1 = unit(d0), unit(d1)
    ang = math.acos(np.clip(d0.dot(d1), -1, 1))
    if ang < 1e-6:
        d = d0
    else:
        d = (math.sin((1 - a) * ang) * d0 + math.sin(a * ang) * d1) / math.sin(ang)
    return unit(d), k0 + (k1 - k0) * a, c0 + (c1 - c0) * a


_VUE_CACHE = {}


# Cette méthode permet de lire la rotation de la vue à l'instant t (lacet, tangage, roulis, PCHIP) ; H1 : interpolation
# gardée en cache tant que la table VUE ne change pas (même résultat, simulation bien plus rapide).
def vue(t):
    cle = tuple(tuple(k) for k in VUE)
    f = _VUE_CACHE.get(cle)
    if f is None:
        ts = [k[0] for k in VUE]
        f = _VUE_CACHE[cle] = [PchipInterpolator(ts, [k[j] for k in VUE]) for j in (1, 2, 3)]
    return [float(g(t)) for g in f]


# Cette méthode permet de simuler la lame (pendule 3D accroché aux mains) : gravité dans l'espace de la caméra tournée,
# accélération des mains, poignet vers l'intention, amortissement ; renvoie la direction de la lame et sa vitesse
# angulaire à chaque pas ; A8 : départ à t0 depuis la direction d0 (avant t0, la lame est posée par la piste) ;
# S2 : avec la vitesse angulaire w0 (reprise d'une simulation en cours), nulle par défaut.
def simulate(t0=0.0, d0=None, w0=None):
    _, _, acc = trajet_mains()
    d = unit(REST["b"] if d0 is None else d0)
    w = np.zeros(3) if w0 is None else np.asarray(w0, float) - d * d.dot(w0)

    # Cette méthode permet de calculer les dérivées (d', ω') à l'instant t.
    def deriv(t, d, w):
        d = unit(d)
        yaw, pitch, roll = vue(t)
        Vr = Rotation.from_euler("yxz", [yaw, pitch, roll], degrees=True).as_matrix()
        g = Vr.T @ np.array([0.0, -G, 0.0])  # gravité vue depuis la caméra tournée
        a_h = acc(min(t, T_FIN))
        tau = M_LAME * L_CM * np.cross(d, g - a_h)
        tgt, k, comp = intention(t)
        tau -= comp * M_LAME * L_CM * np.cross(tgt, g)  # le poignet porte (une part de) le poids de la lame tenue
        axis = np.cross(d, tgt)
        s = np.linalg.norm(axis)
        if s > 1e-9:
            tau += k * math.atan2(s, d.dot(tgt)) * axis / s
        tau -= (AMORT + 2 * ZETA * math.sqrt(k * I_PIVOT)) * w
        for f0, f1, c in FREIN:  # H1 : la lame traverse la cible, qui en absorbe une part de l'élan (résistance dégressive)
            if f0 <= t < f1:
                tau -= c * (1 - (t - f0) / (f1 - f0)) * w
        wd = tau / I_PIVOT
        wd -= d * d.dot(wd)  # pas de rotation autour de l'axe de la lame
        return np.cross(w, d), wd

    dt = 1 / HZ
    out = []
    for i in range(int(round(t0 * HZ)), int(T_FIN * HZ) + 1):
        t = i * dt
        out.append((t, d.copy(), w.copy()))
        k1 = deriv(t, d, w)
        k2 = deriv(t + dt / 2, d + dt / 2 * k1[0], w + dt / 2 * k1[1])
        k3 = deriv(t + dt / 2, d + dt / 2 * k2[0], w + dt / 2 * k2[1])
        k4 = deriv(t + dt, d + dt * k3[0], w + dt * k3[1])
        d = unit(d + dt / 6 * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0]))
        w = w + dt / 6 * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1])
        w -= d * d.dot(w)
    return out


# Cette méthode permet de construire l'orientation de l'arme pour une direction de lame : face de l'œil vers le joueur
# (lame lente) ou fil (-X) vers le mouvement (lame rapide), mélangés selon la vitesse de la pointe.
def orientation(H, d, v_tip, f_prev):
    y = -unit(d)
    f_face = pl.gaze_face(H, d, S, 0.0)
    z_face = unit(f_face - y * np.dot(f_face, y))
    vp = v_tip - y * v_tip.dot(y)
    sp = np.linalg.norm(vp)
    if sp > 1e-6:
        x_fil = -vp / sp  # fil (-X) vers le mouvement
        z_fil = np.cross(x_fil, y)
        w = sp**2 / (sp**2 + 12.0**2)  # au-delà de ~12 studs/s, la lame se présente par le fil
        zb = (1 - w) * z_face + w * z_fil
        # face et fil opposés à mi-chemin : on suit le fil (jamais de retournement du fil pour garder la face)
        z = unit(zb) if np.linalg.norm(zb) > 0.3 else z_fil
    else:
        z = z_face
    if f_prev is not None:
        # roulis limité à ROULIS_MAX par image : la lame tourne sur elle-même, elle ne saute pas
        zp = unit(f_prev - y * np.dot(f_prev, y))
        ang = math.atan2(np.dot(np.cross(zp, z), y), np.dot(zp, z))
        ang = max(-ROULIS_MAX, min(ROULIS_MAX, ang))
        z = Rotation.from_rotvec(y * ang).apply(zp)
    x = np.cross(y, z)
    return np.column_stack([x, y, z]), z


# Cette méthode permet de construire les images de l'attaque (centre des prises, orientation, vue) à 30 i/s.
def attaque1():
    f, _, _ = trajet_mains()
    sim = simulate()
    n = int(round(T_FIN * FPS)) + 1
    frames, etats = [], []
    f_rest = pl.gaze_face(REST["H"], REST["b"], S, 0.0)
    R_rest = pl.weapon_matrix(REST["H"], REST["b"], f_rest, S)[:3, :3] / S
    z_prev = R_rest[:, 2].copy()
    for i in range(n):
        t = i / FPS
        k = min(int(round(t * HZ)), len(sim) - 1)
        _, d, w = sim[k]
        H = f(t)
        tip = H + d * 5.0
        k2 = max(k - 8, 0)
        tip_prev = f(sim[k2][0]) + sim[k2][1] * 5.0
        v_tip = (tip - tip_prev) / max(sim[k][0] - sim[k2][0], 1e-6)
        R, z_prev = orientation(H, d, v_tip, z_prev)
        if i == 0 or i == n - 1:
            R = R_rest
        elif i < 3 or i > n - 6:  # les toutes premières et dernières images rejoignent exactement le repos
            a = min(i / 3, (n - 1 - i) / 5)
            R = Slerp([0, 1], Rotation.from_matrix([R_rest, R]))([a]).as_matrix()[0]
        # les épaules suivent une part du déplacement des mains (le buste accompagne) : les bras gardent leur allure du
        # repos au lieu de traverser l'écran quand les mains montent en haut à droite
        dH = H - np.asarray(REST["H"], float)
        ep = {s_: (pl.SHOULDER[s_] + SUIVI_EPAULES * np.array([dH[0], dH[1], 0.0])).tolist() for s_ in ("Right", "Left")}
        frames.append({"H": list(H), "R": R.tolist(), "vue": vue(t), "epaules": ep})
        etats.append({"t": t, "d": d.tolist(), "w": float(np.linalg.norm(w)), "k": intention(t)[1], "tenue": intention(t)[2],
                      "v_pointe": float(np.linalg.norm(v_tip))})
    return frames, etats


# Cette méthode permet d'écrire le regard de l'œil : la cible pendant la levée, le joueur sinon.
def regard(t):
    return 1.0 if 0.45 < t < 1.0 else 0.0


FRAMES, ETATS = attaque1()
PISTES = {
    "Attaque1": {"scale": S, "grips": GRIPS, "frames": FRAMES, "vue_camera": True, "cible": [0, 0, -6],
                 "regard": regard},
}

if __name__ == "__main__":
    for fr, e in zip(FRAMES, ETATS):
        H = np.array(fr["H"])
        u, v, _ = pl.project(H)
        tu, tv, ok = pl.project(H + np.array(e["d"]) * 5.0)
        print(f"{e['t']:.2f} mains ({u:.2f},{v:.2f}) prof {-H[2]:.2f} dist {np.linalg.norm(H):.2f}  pointe ({tu:.2f},"
              f"{tv:.2f}){'' if ok else '*'}  w {e['w']:5.1f} k {e['k']:6.0f} vp {e['v_pointe']:5.1f}  vue "
              f"{fr['vue'][0]:5.1f} {fr['vue'][1]:5.1f}")
