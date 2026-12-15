"""Clic gauche de l'étape A5 (#694) : une taille montante simulée, bras tendus, l'arme qui emporte le corps.

Retour de l'utilisateur (12/12) : « c'est comme si on avait les bras tendus tellement l'arme est lourde ». Le geste
n'est plus dessiné clé par clé, il sort d'un modèle physique plan (docs/animations.md, « Un geste original », point 2) :

- trois segments dans le plan de coupe, autour d'un pivot sous la poitrine : le buste (un rotor, seul à recevoir le
  couple qui monte puis lâche), les bras tendus (une tige de longueur fixe reliée au buste par l'épaule, raide), la
  lame (une masse au bout des bras, reliée par un poignet souple et lourd) ; gravité projetée dans le plan, amortissement
  faible ; intégration RK4 à 240 Hz, échantillonnage à 30 i/s ;
- la mise en retard de la lame au départ, l'élan après l'impact, la retombée par son propre poids et le balancement final
  sortent du modèle ; on règle seulement le couple, sa durée, la masse de la lame, la raideur du poignet et
  l'amortissement ;
- la lame tourne dans le plan de coupe, fil (-X) en tête ; le viewmodel entier suit le buste (roulis et translation) ;
- entrée : les premières images passent du repos E à l'état simulé ; sortie : retour au repos après le balancement.
"""

import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pose_lib as pl  # noqa: E402
from specs_a2bis import REST  # noqa: E402

FPS = 30
HZ = 240
S = REST["scale"]
GRIPS = {"Right": np.array(REST["grip_Right"], float), "Left": np.array(REST["grip_Left"], float)}
G = 70.0  # gravité en studs/s² (bras de 4,4 studs ≈ 0,6 m : 1 stud ≈ 0,14 m)

# Géométrie (espace caméra avant le mouvement du corps)
PIVOT = np.array([0.2, -2.7, -0.2])  # sous la poitrine, derrière et sous la caméra
R_BRAS = 4.6  # du pivot au milieu des prises : bras tendus
L_LAME = 3.1  # du milieu des prises au centre de masse de la lame (échelle 0,95)


# Cette méthode permet de normaliser un vecteur lorsqu'on construit le plan de coupe.
def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


# Cette méthode permet de lisser un passage de 0 à 1 lorsqu'on mélange le repos et l'état simulé.
def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de construire la base orthonormée du plan de coupe (a : bras droit devant, b : vers le haut
# droit, n : normale) lorsqu'on choisit la direction de la taille.
def plane_basis(avant, diag):
    a = unit(avant)
    b = unit(np.asarray(diag, float) - a * np.dot(diag, a))
    return a, b, np.cross(a, b)


# Cette méthode permet de calculer la direction d'angle phi dans le plan (0 = a, 90° = b).
def e_of(phi, a, b):
    return math.cos(phi) * a + math.sin(phi) * b


# Cette méthode permet de lire l'angle d'une direction projetée dans le plan lorsqu'on part du repos.
def angle_in_plane(v, a, b):
    return math.atan2(np.dot(v, b), np.dot(v, a))



# Cette méthode permet de calculer les couples de gravité sur les bras et la lame (Q = -dV/dθ) lorsqu'on simule la taille
# ou qu'on cherche l'équilibre de l'armé.
def gravity_q(p, gp, th1, th2):
    m1, c1 = p["m_bras"], R_BRAS * 0.5
    m2 = p["m_lame"]
    de1 = np.array([-math.sin(th1), math.cos(th1)])
    de2 = np.array([-math.sin(th2), math.cos(th2)])
    return np.array([(m1 * c1 + m2 * R_BRAS) * gp.dot(de1), m2 * L_LAME * gp.dot(de2)])


# Cette méthode permet de simuler le pendule entraîné buste → bras → lame (RK4 à 240 Hz) lorsqu'on calcule la taille.
# Départ immobile à l'armé (bras vers le bas gauche, lame en retard), tenu contre la gravité ; renvoie l'état à chaque pas.
def simulate(p, a, b, duree):
    g = np.array([0.0, -G, 0.0])
    gp = np.array([g.dot(a), g.dot(b)])  # gravité dans le plan
    m1, c1, I1 = p["m_bras"], R_BRAS * 0.5, p["m_bras"] * R_BRAS**2 / 12
    m2, I2 = p["m_lame"], p["m_lame"] * 5.5**2 / 12
    I0 = p["I_buste"]
    th_w, th2_w = p["phi_arme"], p["phi_arme"] + p["retard_lame"]
    q0 = gravity_q(p, gp, th_w, th2_w)
    # équilibre à l'armé : le poignet tient la lame (consigne décalée), le buste tient bras et lame (couple constant)
    d2 = p["retard_lame"] + q0[1] / p["k_poignet"]
    tenue = -(q0[0] + q0[1])

    def dynamics(t, y):
        th0, th1, th2, w0, w1, w2 = y
        M = np.array([[m1 * c1**2 + I1 + m2 * R_BRAS**2, m2 * R_BRAS * L_LAME * math.cos(th1 - th2)],
                      [m2 * R_BRAS * L_LAME * math.cos(th1 - th2), m2 * L_LAME**2 + I2]])
        h = np.array([m2 * R_BRAS * L_LAME * math.sin(th1 - th2) * w2**2,
                      -m2 * R_BRAS * L_LAME * math.sin(th1 - th2) * w1**2])
        q_g = gravity_q(p, gp, th1, th2)
        rel = th2 - th1
        k_s = p["k_epaule"] * (th1 - th0) + p["c_epaule"] * (w1 - w0)
        k_w = p["k_poignet"] * (rel - d2) + p["c_poignet"] * (w2 - w1)
        # butée du poignet (il ne plie pas au-delà de ±lim) : ressort doux qui ne s'engage qu'au-delà
        lim = p["poignet_lim"]
        if abs(rel) > lim:
            k_w += p["k_poignet"] * 10 * (rel - math.copysign(lim, rel))
        tau = buste_couple(p, t, th0, w0, tenue)
        a0 = (tau + k_s - p["amort"] * w0) / I0
        Q = np.array([q_g[0] - k_s + k_w, q_g[1] - k_w]) - h
        acc = np.linalg.solve(M, Q)
        return np.array([w0, w1, w2, a0, acc[0], acc[1]]), tau

    y = np.array([th_w, th_w, th2_w, 0.0, 0.0, 0.0])
    dt = 1 / HZ
    out = []
    for i in range(int(duree * HZ) + 1):
        t = i * dt
        k1, tau = dynamics(t, y)
        out.append((t, *y, tau))
        k2, _ = dynamics(t + dt / 2, y + dt / 2 * k1)
        k3, _ = dynamics(t + dt / 2, y + dt / 2 * k2)
        k4, _ = dynamics(t + dt, y + dt * k3)
        y = y + dt / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
    return np.array(out)


# Cette méthode permet de calculer le couple du buste à l'instant t : tenue du poids à l'armé, impulsion qui monte puis
# lâche, butée du corps en bout de course (on ne tourne pas plus loin), puis reprise douce de l'arme (pas de freinage sec).
def buste_couple(p, t, th0, w0, tenue):
    tau = tenue if t < p["t_reprise"] else 0.0
    t1 = t - p["t_lance"]
    if 0 <= t1 < p["montee"] + p["tient"] + p["lache"]:
        if t1 < p["montee"]:
            f = ease(t1 / p["montee"])
        elif t1 < p["montee"] + p["tient"]:
            f = 1.0
        else:
            f = 1 - ease((t1 - p["montee"] - p["tient"]) / p["lache"])
        tau += p["couple"] * f
    if th0 > p["butee"]:  # bout de course du buste
        tau -= p["k_butee"] * (th0 - p["butee"]) + p["c_butee"] * max(w0, 0.0)
    t2 = t - p["t_reprise"]
    if t2 > 0:
        k = ease(t2 / p["reprise_montee"])
        tau += k * (p["kp_fin"] * (p["phi_fin"] - th0) - p["kd_fin"] * w0) + (1 - k) * tenue
    return tau


PARAM = {
    "I_buste": 70.0,
    "m_bras": 2.0,
    "m_lame": 3.0,
    "k_epaule": 40000.0,
    "c_epaule": 900.0,
    "k_poignet": 1500.0,
    "c_poignet": 40.0,
    "poignet_lim": math.radians(50),
    "amort": 4.0,
    "phi_arme": math.radians(-42),
    "retard_lame": math.radians(-25),
    "t_lance": 0.06,
    "couple": 6000.0,
    "montee": 0.12,
    "tient": 0.06,
    "lache": 0.08,
    "butee": math.radians(34),
    "k_butee": 20000.0,
    "c_butee": 1500.0,
    "t_reprise": 0.55,
    "reprise_montee": 0.35,
    "phi_fin": math.radians(15),
    "kp_fin": 1500.0,
    "kd_fin": 200.0,
}
PLAN = {"avant": [0.0, 0.35, -1.0], "diag": [0.82, 0.57, 0.0]}
EPAULES = {"Right": [1.3, -2.9, -0.1], "Left": [-1.3, -2.9, -0.1]}  # bras tendus : épaules basses et écartées, hors champ


# Cette méthode permet de construire les images de la taille (centre des prises, orientation, corps) à partir de la
# simulation, avec l'entrée depuis le repos (la lame rejoint l'armé) et la sortie vers le repos après le balancement.
def taille_simulee(p=PARAM, plan=PLAN, n_frames=43, f_entree=6, t_sortie=1.05):
    a, b, n = plane_basis(plan["avant"], plan["diag"])
    f_rest = pl.gaze_face(REST["H"], REST["b"], S, 0.0)
    M_rest = pl.weapon_matrix(REST["H"], REST["b"], f_rest, S)
    H_rest, R_rest = np.asarray(REST["H"], float), M_rest[:3, :3] / S
    sim = simulate(p, a, b, n_frames / FPS)
    frames, etats = [], []
    f_sortie = int(round(t_sortie * FPS))
    for f in range(n_frames):
        row = sim[min(int(round(f / FPS * HZ)), len(sim) - 1)]
        t, th0, th1, th2, w0, w1, w2, tau = row
        H = PIVOT + R_BRAS * e_of(th1, a, b)
        blade = e_of(th2, a, b)
        tangent = -math.sin(th2) * a + math.cos(th2) * b  # sens de la taille (phi croissant)
        y = -blade
        x = -unit(tangent - y * tangent.dot(y))  # fil (-X) vers le sens de la taille
        R = np.column_stack([x, y, np.cross(x, y)])
        # le viewmodel suit le buste : roulis vers le côté où il tourne, translation dans le sens de la taille
        dphi = th0 - math.radians(5)
        corps = np.array([-p.get("roulis", 14.0) * dphi / math.radians(40), 0.2 * dphi, 0.1 * dphi, 0.0, 0.0])
        ks = 1.0
        if f < f_entree:  # entrée : du repos à l'état simulé
            w = ease((f + 1) / (f_entree + 1))
            H = H_rest + (H - H_rest) * w
            R = Slerp([0, 1], Rotation.from_matrix([R_rest, R]))([w]).as_matrix()[0]
            corps = corps * w
            ks = w
        if f > f_sortie:  # sortie : retour au repos après le balancement
            w = ease((f - f_sortie) / (n_frames - 1 - f_sortie))
            Hs, Rs = np.asarray(frames[f_sortie]["H"]), np.asarray(frames[f_sortie]["R"])
            cs = np.asarray(frames[f_sortie]["corps"])
            H = Hs + (H_rest - Hs) * w
            R = Slerp([0, 1], Rotation.from_matrix([Rs, R_rest]))([w]).as_matrix()[0]
            corps = cs * (1 - w)
            ks = 1 - w
        # les épaules tournent avec le buste autour du pivot (dans le plan de coupe) : les bras gardent leur V
        rot = Rotation.from_rotvec(n * th0 * ks).as_matrix()
        ep = {s: (PIVOT + rot @ (np.asarray(v, float) - PIVOT)).tolist() for s, v in EPAULES.items()}
        frames.append({"H": list(H), "R": R.tolist(), "corps": tuple(float(c) for c in corps), "epaules": ep})
        etats.append({"t": float(t), "buste": float(th0), "bras": float(th1), "lame": float(th2), "w_buste": float(w0),
                      "w_bras": float(w1), "w_lame": float(w2), "couple": float(tau)})
    return frames, etats


FRAMES, ETATS = taille_simulee()
PISTES = {
    "ClicGauche": {"scale": S, "grips": GRIPS, "frames": FRAMES, "bras_tendus": 0.985, "epaules": EPAULES, "avant_bras_lame": float(os.environ.get("A5_AVB", "nan")) if os.environ.get("A5_AVB") else None, "cible": [0, 0, -6],
                   "regard": lambda t: 1.0 if 0.1 < t < 0.7 else 0.0},
}

if __name__ == "__main__":
    for e in ETATS:
        print(f"{e['t']:.3f} buste {math.degrees(e['buste']):7.1f} bras {math.degrees(e['bras']):7.1f} "
              f"lame {math.degrees(e['lame']):7.1f}  w {e['w_buste']:6.1f} {e['w_bras']:6.1f} {e['w_lame']:6.1f} "
              f"couple {e['couple']:8.0f}")
