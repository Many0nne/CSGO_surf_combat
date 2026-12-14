# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Étape B3 (#694) : Inspect de MIASMA, finition de la variante B2 (`specs_i2.py`) choisie par l'utilisateur le 14/12.

Retours sur B2 :
1. l'œil restait à droite du réticule pendant les murmures 1 et 2, puis sautait au centre : B3 écrit d'abord la
   trajectoire de l'œil (u, v, taille), continue et monotone de la sortie de R2 jusqu'au dernier murmure, et en déduit
   les mains (corrigées après la simulation de la lame, pour que l'œil simulé suive la trajectoire écrite) ; les
   murmures sont des accents (pivot vers le joueur et petit gain de proximité), pas des sauts ;
2. pivots étalés sur 4 images (≤ 12° par image), puis les mains reprennent une partie du terrain ;
3. sursaut net : poussée en 0,12 s, les poignets rejettent la pointe vers le fond, la vue recule (tangage +2,5°), puis
   la lame lâchée tombe par son poids et on la resoulève jusqu'à R2 ;
4. gardés : lame dressée, œil de profil puis de face, mains qui retiennent, tremblement final, avant-bras fins,
   pupille sur le joueur, raccords avec R2 ;
5. passage du réticule à la montée (0,6-0,9 s en B2) : la pointe se lève en passant devant le joueur (vers la caméra)
   au lieu de balayer le centre de l'écran.

Usage (dossier anim) : uv run specs_i3.py <dossier_sortie>  → poses.json, rapport.json (B3)
"""

import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import CubicSpline, PchipInterpolator
from scipy.spatial.transform import Rotation, Slerp

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import specs_i1 as s1  # noqa: E402
import specs_i2 as s2  # noqa: E402  (cadrage direct : s1.DU = s1.DV = 0)

unit, tourne, lisse = s1.unit, s1.tourne, s1.lisse
FPS = s1.FPS
VERT = unit([0.0, 1.0, 0.0])
RECL_B = s2.RECL_B  # haut de la lame dressée un peu vers le joueur (-8°)
LACET0 = s2.LACET0  # face tournée au départ (œil de profil, -55°)

MURMURES = [2.0, 2.8, 3.5]
TS = 4.2  # sursaut
DEBUT = 0.10  # la lame quitte R2
FIN_APPROCHE = MURMURES[2] + 0.133  # l'œil arrive au centre à la fin du dernier accent

# œil : de R2 (mesuré sur la pose R2) au centre, à 2,05 de profondeur (17 % de la hauteur d'écran, comme B2)
E0 = None  # rempli au chargement (œil de R2)
E1 = (0.50, 0.50, 2.05)
# avancement de base (sans les accents), clés monotones ; les accents s'ajoutent aux murmures
BASE = [(DEBUT, 0.0), (0.35, 0.05), (0.9, 0.27), (1.5, 0.37), (2.0, 0.45), (2.8, 0.60), (MURMURES[2], 0.76),
        (FIN_APPROCHE + 0.1, 0.76)]
ACCENTS = [0.06, 0.07, 0.11]  # gain d'avancement à chaque murmure (0,76 + 0,24 = 1 au dernier)
PROFIL_ACCENT = [0.0, 0.30, 0.62, 0.87, 1.0]  # part de l'accent atteinte image après image (4 images, départ vif)
EXPO_U = float(os.environ.get("I3_EXPO_U", 2.5))  # u rejoint le centre un peu après v et la taille

# pivot de la face (lacet) : (début, de, à, retour des mains)
PIVOTS = [(MURMURES[0], LACET0, -31.0, -38.0), (MURMURES[1], -40.0, -14.0, -21.0), (MURMURES[2], -21.0, 2.0, 0.0)]
RETOUR = 0.33  # durée du retour des mains après un pivot
# montée : direction intermédiaire, pointe vers le joueur (la pointe passe devant la caméra, pas sur le réticule)
B_MONTEE = unit([float(v) for v in os.environ.get("I3_MONTEE", "-0.6,0.7,0.2").split(",")])


# Cette méthode permet de donner l'avancement de l'œil (0 = R2, 1 = centre) à l'instant t : base monotone (PCHIP)
# plus les accents des murmures, étalés sur 4 images avec un départ vif.
def avance(t):
    ts = [k[0] for k in BASE]
    s = float(PchipInterpolator(ts, [k[1] for k in BASE])(min(max(t, ts[0]), ts[-1])))
    for tm, a in zip(MURMURES, ACCENTS):
        x = (t - tm) * FPS
        if x > 0:
            s += a * float(np.interp(x, range(len(PROFIL_ACCENT)), PROFIL_ACCENT))
    return min(s, 1.0)


# Cette méthode permet de donner la position voulue de l'œil (u, v, profondeur) à l'instant t : droite de R2 vers le
# centre, inverse de la profondeur linéaire (taille à l'écran qui croît régulièrement).
def oeil_voulu(t):
    s = avance(t)
    su = s ** EXPO_U
    u = E0[0] + (E1[0] - E0[0]) * su
    v = E0[1] + (E1[1] - E0[1]) * s
    inv = 1 / E0[2] + (1 / E1[2] - 1 / E0[2]) * s
    return u, v, 1 / inv


# Cette méthode permet de donner le lacet de la face à l'instant t : profil pendant l'examen (petite oscillation de
# B2), pivot vers le joueur à chaque murmure sur 4 images, retour partiel des mains, tremblement final.
def lacet(t):
    if t < 0.3:
        return 0.0
    if t < 0.92:
        return LACET0 * lisse((t - 0.3) / 0.62)
    if t < MURMURES[0]:
        return LACET0 + 6.0 * math.sin(math.pi * min(max((t - 0.95) / 1.0, 0.0), 1.0))
    val = LACET0
    for tm, de, a, ret in PIVOTS:
        if t < tm:
            break
        x = (t - tm) * FPS
        if x <= 4:
            return de + (a - de) * float(np.interp(x, range(len(PROFIL_ACCENT)), PROFIL_ACCENT))
        y = (t - tm - 4 / FPS) / RETOUR
        val = a + (ret - a) * lisse(y)
    if t >= MURMURES[2] + 4 / FPS:
        # tremblement contre les mains (B2 : +3 / -2 / +2,5 / 0 sur 0,6 s), puis tenu jusqu'au sursaut
        cles = [(MURMURES[2] + 4 / FPS, 2.0), (3.75, 3.0), (3.9, -2.0), (4.05, 2.5), (4.18, 0.0), (TS + 0.6, 0.0)]
        return float(PchipInterpolator([k[0] for k in cles], [k[1] for k in cles])(min(t, TS + 0.6)))
    return val


# Cette méthode permet de donner la direction de la lame voulue à l'instant t pendant l'approche : R2, puis la
# montée (pointe qui passe devant le joueur), puis dressée.
def direction_voulue(t, inten):
    return s1.intention(inten, t)[0]


# Cette méthode permet de calculer le centre du manche qui met l'œil à (u, v, d) pour une lame de direction b, face
# vers le joueur, renversée et tournée (lacet) comme dans poser_arme.
def mains_pour(u, v, d, b, recl, la):
    return s2.P(u, v, d, b, recl, la)


# Cette méthode permet de construire B3 : clés des mains à chaque image jusqu'au sursaut (depuis la trajectoire de
# l'œil), puis la fin (poussée, chute, relevé) ; `correction` = écart (repère caméra) à ajouter aux mains par image.
def variante_B3(correction=None):
    inten = [(0.0, s1.B_R2, 900.0, 1.0), (DEBUT, s1.B_R2, 900.0, 1.0), (float(os.environ.get("I3_T_MONTEE", 0.45)), B_MONTEE, 700.0, 0.9),
             (float(os.environ.get("I3_T_VERT", 0.80)), VERT, 1100.0, 1.0), (0.95, VERT, 1500.0, 1.0), (TS - 0.02, VERT, 1500.0, 1.0)]
    recl = [(0.0, 0.0), (0.3, 0.0), (0.92, RECL_B), (TS, RECL_B), (TS + 0.6, 0.0), (TS + 1.5, 0.0)]
    i_s = int(round(TS * FPS))
    mains = []
    for i in range(i_s + 1):
        t = i / FPS
        if t <= DEBUT:
            H = s1.H_R2.copy()
        else:
            u, v, d = oeil_voulu(t)
            H = mains_pour(u, v, d, direction_voulue(t, inten), s1.table(recl, t, 1), lacet(t))
            # sortie de R2 : on part de la vraie tenue (l'œil voulu suppose la lame déjà orientée)
            H = s1.H_R2 + (H - s1.H_R2) * lisse((t - DEBUT) / 0.25) if t < DEBUT + 0.25 else H
        if correction is not None and DEBUT < t:
            H = H + correction[i]
        mains.append((t, H))
    H_av = mains[-1][1]
    # sursaut : poussée sèche (0,12 s) vers le fond et le bas droit ; la lame part, on la laisse tomber, on la reprend
    pousse = np.array([float(v) for v in os.environ.get("I3_POUSSE", "1.6,-1.0,-1.1").split(",")])
    H_p = H_av + pousse
    fin = [(TS, H_av), (TS + 0.12, H_p), (TS + 0.24, H_p + [0.12, -0.10, -0.08]),
           (TS + 0.48, H_p + [0.2, -0.25, 0.2]), (TS + 0.78, s1.H_R2 + [0.1, -0.3, 0.0]),
           (TS + 1.25, s1.H_R2 + [0.0, -0.04, 0.0]), (TS + 1.5, s1.H_R2)]
    f = PchipInterpolator([k[0] for k in fin], np.array([k[1] for k in fin]), axis=0)
    n = int(round((TS + 1.5) * FPS))
    mains += [(i / FPS, f(i / FPS)) for i in range(i_s + 1, n + 1)]
    # rejet : les poignets jettent la pointe vers le fond et la gauche (raide, 0,06 s), puis lâchent : elle tombe
    rejet = unit(tourne(tourne(VERT, [1.0, 0.0, 0.0], -38.0), [0.0, 0.0, 1.0],
                        float(os.environ.get("I3_REJET_Z", 0.0))))
    # chute retenue : elle tombe vers l'avant gauche jusqu'à l'horizontale à peu près (poignets lâches, pas pendue)
    tombe = unit([float(v) for v in os.environ.get("I3_TOMBE", "-0.55,-0.05,-0.83").split(",")])
    raid = float(os.environ.get("I3_RAID_CHUTE", 550.0))
    comp = float(os.environ.get("I3_COMP_CHUTE", 0.5))
    inten += [(TS, VERT, 1500.0, 1.0), (TS + 0.06, rejet, 3000.0, 1.0), (TS + 0.13, rejet, 1200.0, 0.6),
              (TS + 0.22, tombe, raid, comp), (TS + 0.5, tombe, raid, comp),
              (TS + 0.68, tourne(s1.B_R2, [0, 0, 1], 25), 500.0, 0.8),
              (TS + 0.9, s1.B_R2, 800.0, 1.0), (TS + 1.5, s1.B_R2, 900.0, 1.0)]
    lacets = [(i / FPS, lacet(i / FPS)) for i in range(i_s + 1)] + [(TS + 0.6, 0.0), (TS + 1.5, 0.0)]
    return {
        "titre": "B3 : dressée, elle se tourne vers toi",
        "mains": mains, "intention": inten, "duree": TS + 1.5,
        "recline": recl,
        "lacet_face": lacets,
        "roulis": [(0.0, None), (0.8, 0.0), (TS, 0.0), (TS + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (TS, 0, 0, 0), (TS + 0.1, -1.0, 0.5, 2.5), (TS + 0.6, 0, 0, 0), (TS + 1.5, 0, 0, 0)],
        "secousses": [(MURMURES[0], 1.0), (MURMURES[1], 1.2), (MURMURES[2], 1.5)],
        "regard": s2.REGARD,
        "gauche": {"lache": 99.0, "prise": 99.0, "chemin": [(0.0, s2.APPUI_B)], "arrache": 99.0, "reprise": 99.0},
        "murmures": MURMURES, "sursaut": TS, "transport": T_TRANSPORT,
    }


# Cette méthode permet d'interpoler des clés de mains denses (une par image) par une spline cubique (accélérations
# continues pour le pendule), et les clés éparses comme specs_i1 (PCHIP).
def trajet(mains):
    if len(mains) < 40:
        return _trajet_pchip(mains)
    mains = sorted(mains, key=lambda k: k[0])
    f = CubicSpline([k[0] for k in mains], np.array([np.asarray(k[1], float) for k in mains]), axis=0)
    return f, f.derivative(2)


_trajet_pchip = s1.trajet
s1.trajet = trajet

# montée : face de R2 transportée le long de la lame (aucun roulis) jusqu'à T_TRANSPORT[0], puis fondue vers la face
# « vers le joueur, de profil » jusqu'à T_TRANSPORT[1] (près de l'axe œil-caméra, « vers le joueur » tourne trop vite)
T_TRANSPORT = tuple(float(v) for v in os.environ.get("I3_TRANSPORT", "0,0").split(","))


# Cette méthode permet de poser l'arme comme specs_i1, puis de remplacer la face pendant la montée par la face de R2
# transportée le long de la lame (sans roulis), fondue vers la face voulue lorsque la lame est dressée.
def poser_arme(var, dirs):
    poses = _poser_arme(var, dirs)
    if not var.get("transport") or var["transport"][1] <= 0:
        return poses
    t_a, t_b = var["transport"]
    z = s1.R_R2[:, 2].copy()
    for p in poses:
        if p["t"] > t_b:
            break
        y = p["R"][:, 1]
        z = unit(z - y * z.dot(y))
        Rt = np.column_stack([np.cross(y, z), y, z])
        w = lisse((p["t"] - t_a) / (t_b - t_a))
        p["R"] = Rt if w <= 0 else Slerp([0, 1], Rotation.from_matrix([Rt, p["R"]]))([w]).as_matrix()[0]
    return poses


_poser_arme = s1.poser_arme
s1.poser_arme = poser_arme


# Cette méthode permet de simuler B3 et de corriger les mains jusqu'à ce que l'œil simulé suive la trajectoire écrite
# (l'écart vient de la lame simulée qui traîne derrière la direction voulue).
def construire_b3(passes=4):
    corr = None
    for k in range(passes):
        var = variante_B3(corr)
        s1.VARIANTES["B3"] = lambda v=var: v
        dirs = s1.simuler(var)
        poses = s1.poser_arme(var, dirs)
        i_s = int(round(TS * FPS))
        ecarts = []
        new = np.zeros((len(poses), 3)) if corr is None else corr.copy()
        for i in range(i_s + 1):
            t = i / FPS
            if t <= DEBUT:
                continue
            M = s1.matrice(poses[i]["H"], poses[i]["R"])
            e = motion.pl.apply(M, s1.OEIL)
            cible = np.array(s1.pos(*oeil_voulu(t)))
            w = lisse((t - DEBUT) / 0.25)
            new[i] += w * (cible - e)
            ecarts.append(float(np.linalg.norm(cible - e)))
        print(f"passe {k} : écart œil max {max(ecarts):.3f}, moyen {np.mean(ecarts):.3f}")
        corr = new
    return var


# Cette méthode permet de mesurer sans les bras (réglages) : œil, rotation par image, réticule dans le contour de la
# lame (élargi de MARGE / profondeur, recalage I2 sur le rendu), une ligne toutes les 2 images.
def mesures_rapides(var, marge=0.13):
    dirs = s1.simuler(var)
    poses = s1.poser_arme(var, dirs)
    prev, couv = None, 0
    for i, p in enumerate(poses):
        M = s1.matrice(p["H"], p["R"])
        e = motion.pl.apply(M, s1.OEIL)
        u, v, _ = motion.pl.project(e)
        rot = 0.0 if prev is None else math.degrees(
            np.arccos(np.clip((np.trace(prev.T @ p["R"]) - 1) / 2, -1, 1)))
        prev = p["R"]
        pts = [motion.pl.project(motion.pl.apply(M, [x, y, 0.0]))[:2] for x, y in s1.CONTOUR]
        dedans = _dans_poly(0.5, 0.5, pts)
        dist = min(_dist_seg(0.5, 0.5, a, b) for a, b in zip(pts, pts[1:] + pts[:1]))
        prof = -e[2]
        touche = dedans or dist < marge / prof / 2
        couv += touche
        if i % 2 == 0 or touche or rot > 12:
            print(f"{i:3d} {i / FPS:4.2f} œil ({u:.3f},{v:.3f}) {100 * s1.GLOBE * s1.S / (2 * prof):4.1f}% rot {rot:5.1f}"
                  f" {'RETICULE' if touche else ''} pointe {motion.pl.project(motion.pl.apply(M, motion.pl.REP['Pointe']))[:2]}")
    print("images réticule", couv, f"{couv / FPS:.2f} s")


# Cette méthode permet de dire si un point est dans un polygone (écran, v corrigé de l'aspect).
def _dans_poly(x, y, pts):
    c = False
    for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1]):
        if (y0 > y) != (y1 > y) and x < x0 + (x1 - x0) * (y - y0) / (y1 - y0):
            c = not c
    return c


# Cette méthode permet de donner la distance (hauteur d'écran) d'un point à un segment de l'écran.
def _dist_seg(x, y, a, b):
    ax, ay, bx, by = a[0] * 16 / 9, a[1], b[0] * 16 / 9, b[1]
    px = x * 16 / 9
    dx, dy = bx - ax, by - ay
    t = 0.0 if dx == dy == 0 else min(max(((px - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy), 0.0), 1.0)
    return math.hypot(px - ax - t * dx, y - ay - t * dy)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    E0 = (0.628, 0.757, s1.GLOBE * s1.S / (2 * 0.097))
    m0 = motion.pl.project(motion.pl.apply(s1.matrice(s1.H_R2, s1.R_R2), s1.OEIL))
    d0 = -motion.pl.apply(s1.matrice(s1.H_R2, s1.R_R2), s1.OEIL)[2]
    E0 = (m0[0], m0[1], d0)
    print("œil R2", E0)
    var = construire_b3()
    if os.environ.get("I3_RAPIDE"):
        mesures_rapides(var)
        sys.exit(0)
    s1.VARIANTES["B3"] = lambda: var
    var, frames, mes = s1.construire("B3")
    r = s1.resume(var, frames, mes)
    rap = {"B3": {"resume": r, "par_image": mes}}
    for m in mes:
        m["oeil_voulu"] = [round(x, 3) for x in oeil_voulu(m["t"])] if m["t"] <= TS else None
    print(json.dumps({k: r[k] for k in ("oeil_max_pct", "oeil_uv_au_plus_proche", "pupille_joueur_fixe_max_deg",
                                        "avant_bras_reel_max", "images_avant_bras_reel_plus_de_0_125",
                                        "reticule_dans_lame_s", "images_reticule_dans_lame", "defauts",
                                        "rotation_arme_max_deg_image", "images_rotation_plus_de_15")},
                     ensure_ascii=False, default=float))
    json.dump(motion.to_json("InspectB3", frames), open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(rap, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1,
              default=float)
