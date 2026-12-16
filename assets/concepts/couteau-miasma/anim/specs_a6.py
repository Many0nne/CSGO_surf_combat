"""Clic gauche de l'étape A6 (#694) : la taille simulée d'A5, corrigée, rendue selon trois voies à montrer en vidéo.

Simulation (reprise d'A5, docs/animations.md « Un geste original », point 2) : pendule plan entraîné, autour d'un pivot
sous la poitrine : buste (rotor, seul à recevoir le couple), bras tendus (tige reliée au buste par une épaule raide),
lame (masse au bout, poignet souple et lourd) ; gravité dans le plan ; RK4 à 240 Hz, échantillonné à 30 i/s.

Corrections A6 :
- l'armé fait partie de la simulation : le buste part de la pose de repos projetée et tire les bras vers le bas gauche
  par une consigne douce (plus de mélange de poses rapide à l'entrée, qui donnait la plus forte vitesse des mains) ;
- un couple plus long et plus doux, un poignet plus amorti : une seule bosse de vitesse des bras ;
- butée du buste progressive (ressort qui durcit au carré à partir de `butee`), et la gravité fait le reste ;
- roulis du poignet : la lame est à plat quand elle va lentement (armé, fin d'élan), sur la tranche quand elle va vite
  (fil en tête, angle avec le plan de la lame ≤ 15° pendant la frappe).

Voies (même simulation, même coup) :
- A1 / A2 : la vue tourne avec le buste (lacet ≈ 8° ou ≈ 15°, un peu de roulis), mains basses ; pistes VueTourneA1/A2 ;
- B : vue fixe, mains dans la moitié basse ; piste VueFixeMainsBasses ;
- C : bras tendus vue fixe, l'essai p3 d'A5 (ce qui bloque) ; piste BrasTendusVueFixe.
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
G = 70.0  # gravité en studs/s² (bras de 4,4 studs ≈ 0,6 m)
L_LAME = 3.1  # du milieu des prises au centre de masse de la lame (échelle 0,95)


# Cette méthode permet de normaliser un vecteur lorsqu'on construit le plan de coupe.
def unit(v):
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


# Cette méthode permet de lisser un passage de 0 à 1 lorsqu'on mélange deux états.
def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# Cette méthode permet de construire la base orthonormée du plan de coupe (a : devant, b : vers le haut droit, n).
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


# Cette méthode permet de calculer les couples de gravité sur les bras et la lame (Q = -dV/dθ).
def gravity_q(p, gp, R_bras, th1, th2):
    m1, c1, m2 = p["m_bras"], R_bras * 0.5, p["m_lame"]
    de1 = np.array([-math.sin(th1), math.cos(th1)])
    de2 = np.array([-math.sin(th2), math.cos(th2)])
    return np.array([(m1 * c1 + m2 * R_bras) * gp.dot(de1), m2 * L_LAME * gp.dot(de2)])


# Cette méthode permet de calculer la rotation imposée du buste pendant l'armé (profil à jerk minimal du repos vers
# l'armé) lorsque t < t_lance ; renvoie angle, vitesse et accélération.
def arme_buste(p, t, phi_rest):
    T = p["t_arme"]
    x = min(max(t / T, 0.0), 1.0)
    d = p["phi_arme"] - phi_rest
    s = 10 * x**3 - 15 * x**4 + 6 * x**5
    ds = (30 * x**2 - 60 * x**3 + 30 * x**4) / T
    dds = (60 * x - 180 * x**2 + 120 * x**3) / T**2
    return phi_rest + d * s, d * ds, d * dds


# Cette méthode permet de calculer le couple du buste après l'armé : il porte encore le poids un instant, impulsion
# longue qui monte puis lâche (le poids n'est plus porté), butée progressive, reprise douce en fin de balancement.
def buste_couple(p, t, th0, w0, phi_rest, comp):
    tau = comp if t < p["t_lache_poids"] else 0.0
    t1 = t - p["t_lance"]
    dur = p["montee"] + p["tient"] + p["lache"]
    if 0 <= t1 < dur:
        if t1 < p["montee"]:
            f = math.sin(math.pi / 2 * t1 / p["montee"]) ** 2
        elif t1 < p["montee"] + p["tient"]:
            f = 1.0
        else:
            f = math.cos(math.pi / 2 * (t1 - p["montee"] - p["tient"]) / p["lache"]) ** 2
        tau += p["couple"] * f
    x = th0 - p["butee"]
    if x > 0:  # butée progressive : douce au début, puis de plus en plus ferme
        tau -= p["k_butee"] * x * x + p["c_butee"] * x * max(w0, 0.0)
    t2 = t - p["t_reprise"]
    if t2 > 0:
        k = ease(t2 / p["reprise_montee"])
        tau += k * (p["kp_fin"] * (p["phi_fin"] - th0) - p["kd_fin"] * w0 + comp)
    return tau


# Cette méthode permet de simuler le pendule buste → bras → lame (RK4 à 240 Hz) depuis la pose de repos projetée dans le
# plan ; renvoie l'état (t, angles, vitesses, couple) à chaque pas.
def simulate(p, geo, a, b, phi_rest, phi2_rest, duree):
    R_bras = geo["R_bras"]
    g = np.array([0.0, -G, 0.0])
    gp = np.array([g.dot(a), g.dot(b)])
    m1, c1, I1 = p["m_bras"], R_bras * 0.5, p["m_bras"] * R_bras**2 / 12
    m2, I2 = p["m_lame"], p["m_lame"] * 5.5**2 / 12
    I0 = p["I_buste"]
    d_rest = phi2_rest - phi_rest

    # Cette méthode permet de calculer les dérivées de l'état et le couple du buste à l'instant t.
    def dynamics(t, y):
        th0, th1, th2, w0, w1, w2 = y
        c12 = m2 * R_bras * L_LAME
        M = np.array([[m1 * c1**2 + I1 + m2 * R_bras**2, c12 * math.cos(th1 - th2)],
                      [c12 * math.cos(th1 - th2), m2 * L_LAME**2 + I2]])
        h = np.array([c12 * math.sin(th1 - th2) * w2**2, -c12 * math.sin(th1 - th2) * w1**2])
        q_g = gravity_q(p, gp, R_bras, th1, th2)
        # poignet : de la tenue du repos à la lame en retard de l'armé, puis consigne alignée sur les bras
        d2 = p["retard_lame"] * (1 - ease((t - p["t_lance"]) / 0.25))
        rel = th2 - th1
        k_s = p["k_epaule"] * (th1 - th0) + p["c_epaule"] * (w1 - w0)
        k_w = p["k_poignet"] * (rel - d2) + p["c_poignet"] * (w2 - w1)
        lim = p["poignet_lim"]
        if abs(rel) > lim:
            k_w += p["k_poignet"] * 6 * (rel - math.copysign(lim, rel))
        comp = -(q_g[0] + q_g[1])  # le corps porte le poids tant qu'il ne l'a pas lâché
        tau = buste_couple(p, t, th0, w0, phi_rest, comp)
        a0 = (tau + k_s - p["amort"] * w0) / I0
        Q = np.array([q_g[0] - k_s + k_w, q_g[1] - k_w]) - h
        acc = np.linalg.solve(M, Q)
        return np.array([w0, w1, w2, a0, acc[0], acc[1]]), tau

    # Cette méthode permet de poser l'état de l'armé (imposé) à l'instant t : buste et bras ensemble, lame en retard.
    def arme_etat(t):
        th, w, _ = arme_buste(p, t, phi_rest)
        x = min(max(t / p["t_arme"], 0.0), 1.0) ** 1.4  # la lame vient en retard sur les bras
        sx = 10 * x**3 - 15 * x**4 + 6 * x**5
        d = d_rest + (p["retard_lame"] - d_rest) * sx
        return np.array([th, th, th + d, w, w, w])

    dt = 1 / HZ
    out = []
    y = arme_etat(0.0)
    for i in range(int(duree * HZ) + 1):
        t = i * dt
        if t < p["t_lance"]:
            y = arme_etat(t)
            if i:
                y[3:] = (y[:3] - arme_etat(t - dt)[:3]) / dt
            out.append((t, *y, 0.0))
            continue
        k1, tau = dynamics(t, y)
        out.append((t, *y, tau))
        k2, _ = dynamics(t + dt / 2, y + dt / 2 * k1)
        k3, _ = dynamics(t + dt / 2, y + dt / 2 * k2)
        k4, _ = dynamics(t + dt, y + dt * k3)
        y = y + dt / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
    return np.array(out)


PARAM = {
    "I_buste": 70.0,
    "m_bras": 2.0,
    "m_lame": 3.0,
    "k_epaule": 40000.0,
    "c_epaule": 900.0,
    "k_poignet": 3000.0,
    "c_poignet": 450.0,
    "poignet_lim": math.radians(45),
    "amort": 4.0,
    "phi_arme": math.radians(-22),
    "retard_lame": math.radians(-30),
    "t_arme": 0.38,
    "t_lance": 0.29,
    "t_lache_poids": 0.40,
    "couple": 12500.0,
    "montee": 0.12,
    "tient": 0.08,
    "lache": 0.12,
    "butee": math.radians(20),
    "k_butee": 90000.0,
    "c_butee": 20000.0,
    "t_reprise": 0.70,
    "reprise_montee": 0.4,
    "phi_fin": math.radians(30),
    "kp_fin": 1500.0,
    "kd_fin": 260.0,
    "roulis_max": 50.0,  # roulis du poignet quand la lame va lentement (degrés)
    "roulis_w": 3.0,  # vitesse angulaire (rad/s) où le roulis est réduit de moitié
}

# Géométries des voies : pivot (sous la poitrine), longueur des bras tendus, plan de coupe, épaules.
GEO_BAS = {  # mains dans la moitié basse, V des avant-bras venus du bas (voies A et B)
    "pivot": [0.2, -3.0, -0.6], "R_bras": 4.6, "avant": [0.0, 0.42, -1.0], "diag": [0.95, 0.3, 0.0],
    "epaules": {"Right": [1.3, -3.1, -0.4], "Left": [-1.3, -3.1, -0.4]},
}
GEO_P3 = {  # l'essai p3 d'A5, tel quel (bras tendus qui montent vers le haut droit)
    "pivot": [0.2, -2.7, -0.2], "R_bras": 4.6, "avant": [0.0, 0.35, -1.0], "diag": [0.82, 0.57, 0.0],
    "epaules": {"Right": [1.3, -2.9, -0.1], "Left": [-1.3, -2.9, -0.1]},
}


# Cette méthode permet de construire les images de la taille (centre des prises, orientation, corps, vue) à partir de
# la simulation : entrée depuis le repos (l'écart hors du plan se résorbe), roulis du poignet, sortie vers le repos.
def taille_simulee(geo, p=PARAM, vue_max=0.0, n_frames=43, f_entree=8, t_sortie=1.05):
    a, b, n = plane_basis(geo["avant"], geo["diag"])
    pivot = np.asarray(geo["pivot"], float)
    f_rest = pl.gaze_face(REST["H"], REST["b"], S, 0.0)
    M_rest = pl.weapon_matrix(REST["H"], REST["b"], f_rest, S)
    H_rest, R_rest = np.asarray(REST["H"], float), M_rest[:3, :3] / S
    phi_rest = angle_in_plane(H_rest - pivot, a, b)
    phi2_rest = angle_in_plane(np.asarray(REST["b"], float), a, b)
    sim = simulate(p, geo, a, b, phi_rest, phi2_rest, n_frames / FPS)
    # sens du roulis qui tourne la face de l'œil vers la caméra à l'armé
    sgn = 1.0
    frames, etats = [], []
    f_sortie = int(round(t_sortie * FPS))
    span = p["butee"] - p["phi_arme"]
    i_lance = int(round(p["t_lance"] * HZ))
    th_lance, th_max = sim[i_lance][1], max(sim[i_lance:, 1])  # buste au lancer et au plus loin (la vue s'y cale)
    for f in range(n_frames):
        row = sim[min(int(round(f / FPS * HZ)), len(sim) - 1)]
        t, th0, th1, th2, w0, w1, w2, tau = row
        H = pivot + geo["R_bras"] * e_of(th1, a, b)
        blade = e_of(th2, a, b)
        tangent = -math.sin(th2) * a + math.cos(th2) * b
        y = -blade
        x = -unit(tangent - y * tangent.dot(y))  # fil (-X) vers le sens de la taille
        R = np.column_stack([x, y, np.cross(x, y)])
        roll = p["roulis_max"] / (1 + (w2 / p["roulis_w"]) ** 2)
        if f == 0:
            c = H + blade * 2.9
            for s_ in (1.0, -1.0):
                Rr = R @ Rotation.from_euler("y", s_ * roll, degrees=True).as_matrix()
                if Rr[:, 2].dot(unit(-c)) > 0:
                    sgn = s_
        R = R @ Rotation.from_euler("y", sgn * roll, degrees=True).as_matrix()
        dphi = th0 - math.radians(0)
        corps = np.array([-10.0 * dphi / span, 0.15 * dphi, 0.08 * dphi, 0.0, 0.0])
        # la vue suit le buste : un peu vers la gauche pendant l'armé, puis vers la droite avec la taille (lacet négatif
        # = vers la droite), roulis dans le même sens
        x_arme = min(t / p["t_arme"], 1.0)
        a_arme = 0.25 * (10 * x_arme**3 - 15 * x_arme**4 + 6 * x_arme**5)
        sp = (th0 - th_lance) / (th_max - th_lance) if t >= p["t_lance"] else 0.0
        yaw = vue_max * (a_arme * (1 - min(sp, 1.0)) - sp)
        vue = [yaw, 0.3 * yaw]
        if f < f_entree:  # entrée : seul l'écart hors du plan (repos ↔ plan de coupe) se résorbe
            w = ease((f + 1) / (f_entree + 1))
            H0 = pivot + geo["R_bras"] * e_of(sim[0][2], a, b)
            H = H + (H_rest - H0) * (1 - w)
            R = Slerp([0, 1], Rotation.from_matrix([R_rest, R]))([w]).as_matrix()[0]
            corps = corps * w
        if f > f_sortie:  # sortie : retour au repos après le balancement
            w = ease((f - f_sortie) / (n_frames - 1 - f_sortie))
            H = H + (H_rest - H) * w  # depuis l'état simulé courant : pas de cassure de vitesse
            R = Slerp([0, 1], Rotation.from_matrix([R, R_rest]))([w]).as_matrix()[0]
            corps = corps * (1 - w)
            vue = [v * (1 - w) for v in vue]
        frames.append({"H": list(H), "R": R.tolist(), "corps": tuple(float(c) for c in corps),
                       "vue": [float(v) for v in vue]})
        etats.append({"t": float(t), "buste": float(th0), "bras": float(th1), "lame": float(th2), "w_buste": float(w0),
                      "w_bras": float(w1), "w_lame": float(w2), "couple": float(tau), "roulis": float(sgn * roll)})
    return frames, etats


REG = lambda t: 1.0 if 0.12 < t < 0.75 else 0.0  # noqa: E731


# Cette méthode permet de décrire une piste de voie (bras tendus, épaules de la géométrie, regard vers la cible).
def piste(frames, geo):
    return {"scale": S, "grips": GRIPS, "frames": frames, "bras_tendus": 0.985, "epaules": geo["epaules"],
            "cible": [0, 0, -6], "regard": REG}


# voie A : la vue prend une part de la rotation du buste, le viewmodel garde un arc plus court (bras en V en bas)
ARC_COURT = {"phi_arme": math.radians(-12), "butee": math.radians(6), "couple": 10500.0, "phi_fin": math.radians(10)}
VOIES = {
    "VueTourneA1": (GEO_BAS, 8.0, ARC_COURT),
    "VueTourneA2": (GEO_BAS, 15.0, ARC_COURT),
    "VueFixeMainsBasses": (GEO_BAS, 0.0, {}),
    "BrasTendusVueFixe": (GEO_P3, 0.0, {}),
}
SIMS = {k: taille_simulee(g, p={**PARAM, **o}, vue_max=v) for k, (g, v, o) in VOIES.items()}
PISTES = {k: piste(SIMS[k][0], VOIES[k][0]) for k in VOIES}
ETATS = SIMS["VueFixeMainsBasses"][1]

if __name__ == "__main__":
    for e, fr in zip(ETATS, SIMS["VueTourneA2"][0]):
        print(f"{e['t']:.3f} buste {math.degrees(e['buste']):6.1f} bras {math.degrees(e['bras']):6.1f} "
              f"lame {math.degrees(e['lame']):6.1f}  w {e['w_buste']:5.1f} {e['w_bras']:5.1f} {e['w_lame']:5.1f} "
              f"roulis {e['roulis']:5.1f} vue {fr['vue'][0]:5.1f}")
