# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Étape I2 (#694) : Inspect de MIASMA, deux variantes après la relecture de I1 (construction de `specs_i1.py`).

Retours sur I1 : les idées ne se voyaient pas à ×1 (lame immobile dans le quart bas gauche, à-coups de 0,4 stud), on
n'examinait pas l'œil (face jamais présentée), œil trop petit (16 %), main gauche en bloc contre le bord.

- A2 « la combinaison » : la lame est présentée à plat (face vers le joueur, penchée de 18° (haut de la lame vers le joueur)),
  posée sur l'avant-bras gauche en travers ; l'œil au centre bas. À chaque murmure, un à-coup : la vue se penche d'un
  coup (secousse ≤ 1,5°) et l'œil grossit de plus de 2,5 points en 0,10 s ; les mains reprennent un peu de terrain.
  Au plus proche, œil ≥ 22 % au centre ; il couvre le réticule du dernier murmure au sursaut. Juste avant le sursaut,
  la main gauche quitte le dessous et monte vers l'œil ; le sursaut l'arrache.
- B2 « dressée, elle se tourne vers toi » : on dresse la lame droite devant soi à deux mains (la gauche sous la
  garde), l'œil de profil ; à chaque murmure elle pivote d'elle-même vers le joueur, les mains la ramènent un peu. Au
  dernier murmure elle lui fait face, l'œil au centre, et tremble contre les mains.

Pourquoi la face est renversée : à 22 %, l'œil est à 1,6 stud ; pour garder les avant-bras à 0,12 de l'écran, les
poignets doivent rester à ≥ 1,9 stud. Face penchée de 18° vers l'avant (dos de la lame plus loin que l'œil) et manche tourné de
9° vers le fond (pommeau plus loin), la normale reste à ≥ 0,9 de la direction du joueur.

Usage (dossier anim) : uv run specs_i2.py <dossier_sortie> [A2 B2]
"""

import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion  # noqa: E402
import specs_i1 as s1  # noqa: E402

s1.DU, s1.DV = 0.0, 0.0  # I2 : cadrage écrit directement (pas de recalage global de I1)
unit, tourne, sous_dos, lisse = s1.unit, s1.tourne, s1.sous_dos, s1.lisse
FPS = s1.FPS

RECL = float(os.environ.get("I2_RECL", -13.0))  # face penchée vers l'avant (haut vers le joueur) : son dos s'éloigne
APPUI = sous_dos(-3.0, ecart=0.47)  # A2 : appui sous le dos, côté pointe (l'avant-bras passe dessous, en travers)
APPUI_B = sous_dos(-1.6, ecart=0.47)  # B2 : contre le dos de la lame dressée, à hauteur de l'œil
REGARD = [(0.0, "joueur"), (0.55, (24, 6)), (0.95, (-20, 12)), (1.3, (6, -26)), (1.7, (-26, -4)), (1.97, "joueur")]


# Cette méthode permet de donner la direction de la lame : pointe à gauche relevée de `releve` degrés, partant vers le
# fond de `fond` degrés (côté pointe plus loin, pommeau plus près).
def bdir(releve, fond=12.0):
    r = math.radians(releve)
    return unit(tourne([-math.cos(r), math.sin(r), 0.0], [0.0, 1.0, 0.0], -fond))


# Cette méthode permet de placer les mains pour que l'œil soit à (u, v, profondeur), lame de direction b, face tournée
# vers le joueur, renversée de `recl` degrés et tournée de `lacet` degrés autour de la verticale.
def P(u, v, d, b, recl=RECL, lacet=0.0):
    e = np.array(s1.pos(u, v, d))
    f = tourne(s1.incliner(-e, recl), [0.0, 1.0, 0.0], lacet)
    R = s1.repere(b, f)
    return e - s1.S * R @ (s1.OEIL - s1.GM)


# Cette méthode permet de donner l'avant-bras gauche imposé (direction, poids) : en travers pendant la tenue, libre
# pendant les déplacements de la main ; `fin_travers` = instant où la main quitte l'appui.
def travers(t, fin_travers, direction):
    w = min(lisse((t - 0.78) / 0.15), 1.0 - lisse((t - fin_travers) / 0.15))
    return unit(direction), max(0.0, w)


# Cette méthode permet d'écrire le début commun de I2 : la gauche lâche le manche, la lame s'affaisse un peu, on la
# présente devant soi (face vers le joueur) et la gauche se place (0,8 s).
def debut(h_ex, b_ex):
    mains = [(0.0, s1.H_R2), (0.10, s1.H_R2), (0.24, s1.H_R2 + [0.0, -0.05, 0.0]),
             (0.78, h_ex + [0.0, -0.04, 0.0]), (0.92, h_ex)]
    inten = [(0.0, s1.B_R2, 900.0, 1.0), (0.10, s1.B_R2, 900.0, 1.0), (0.26, tourne(s1.B_R2, [0, 0, 1], 4), 650.0, 0.85),
             (0.55, b_ex, 900.0, 0.95), (0.80, b_ex, 1500.0, 1.0)]
    return mains, inten


# Cette méthode permet de construire A2 (présentation à plat, à-coups par la vue qui se penche, main vers l'œil).
def variante_A2():
    # pointe relevée de 20° et œil à gauche du réticule tant qu'il doit rester dégagé : le bord haut descend vers la
    # droite et passe sous le réticule (rendu I2 v7 : bord sur le réticule dès l'examen, 26 à 92 % couvert)
    b1, b3 = bdir(20, 9.0), bdir(30)
    mains, inten = debut(P(0.39, 0.745, 2.6, b1), b1)
    mains += [(1.45, P(0.38, 0.745, 2.55, b1)), (1.95, P(0.39, 0.745, 2.6, b1))]
    inten += [(1.0, b1, 1500.0, 1.0)]
    # à-coups (0,09 s), puis les mains reprennent un peu ; la vue plonge d'un cran à chaque fois ; au dernier, la lame
    # se relève vers le visage et l'œil vient au centre
    cles = [(2.0, (0.39, 0.745, 2.6), b1), (2.09, (0.37, 0.785, 1.96), b1), (2.45, (0.37, 0.785, 2.1), b1),
            (3.0, (0.37, 0.785, 2.1), b1), (3.09, (0.32, 0.815, 1.68), b1), (3.4, (0.32, 0.815, 1.8), b1),
            (3.6, (0.32, 0.815, 1.8), b1), (3.69, (0.50, 0.62, 1.47), b3), (3.95, (0.50, 0.62, 1.53), b3),
            (4.18, (0.50, 0.62, 1.53), b3)]
    mains += [(t, P(*k, b)) for t, k, b in cles]
    inten += [(3.6, b1, 1500.0, 1.0), (3.68, b3, 2200.0, 1.0)]
    ts = 4.2
    H_av = P(0.50, 0.62, 1.53, b3)
    m2, i2 = s1.fin(ts, H_av, b3)
    mains += [(ts, H_av)] + m2
    inten += [(ts - 0.02, b3, 1500.0, 1.0)] + i2[1:]
    return {
        "titre": "A2 : à-coups, la vue se penche sur l'œil",
        "mains": mains, "intention": inten, "duree": ts + 1.5,
        "recline": [(0.0, 0.0), (0.3, 0.0), (0.92, RECL), (ts, RECL), (ts + 0.6, 0.0), (ts + 1.5, 0.0)],
        "roulis": [(0.0, None), (0.8, 0.0), (ts, 0.0), (ts + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (2.0, 0, 0, 0), (2.09, 0, 0, -2.0), (3.0, 0, 0, -2.0), (3.09, 0, 0, -4.5),
                (3.6, 0, 0, -4.5), (3.69, 0, 0, -8.0), (ts, 0, 0, -8.0), (ts + 0.1, -1.0, 0.5, 2.5), (ts + 0.6, 0, 0, 0),
                (ts + 1.5, 0, 0, 0)],
        "secousses": [(2.0, 1.2), (3.0, 1.5), (3.6, 1.5)],
        "regard": REGARD,
        # sous le dos en travers ; à 3,85 s la main quitte l'appui et monte devant la face vers l'œil
        "gauche": {"lache": 0.10, "prise": 0.78,
                   "chemin": [(0.0, APPUI), (3.85, APPUI), (3.97, [1.05, -2.9, 0.4]), (4.15, [0.6, -2.0, 0.5]),
                              (4.2, [0.56, -1.95, 0.5])],
                   "arrache": ts + 0.02, "reprise": ts + 0.62},
        "avant_bras_gauche": lambda t: travers(t, 3.85, [-1.0, 0.05, 0.18]),
        "murmures": [2.0, 3.0, 3.6], "sursaut": ts,
    }


# Cette méthode permet de construire B2 (on dresse la lame devant soi à deux mains, l'œil de profil ; à chaque murmure
# elle pivote d'elle-même vers le joueur, les mains la ramènent un peu).
def variante_B2():
    vert = unit([0.0, 1.0, 0.0])
    mains, inten = debut(P(0.68, 0.56, 2.5, vert, RECL_B, LACET0), vert)
    mains += [(1.45, P(0.68, 0.55, 2.45, vert, RECL_B, LACET0 + 6)), (1.95, P(0.68, 0.56, 2.5, vert, RECL_B, LACET0))]
    inten += [(1.0, vert, 1500.0, 1.0)]
    # (instant, œil, lacet de la face) : la lame pivote d'un coup vers le joueur, les mains la ramènent un peu
    cles = [(2.0, (0.68, 0.56, 2.5), LACET0), (2.09, (0.67, 0.55, 2.3), -32.0), (2.45, (0.67, 0.55, 2.35), -40.0),
            (2.8, (0.67, 0.55, 2.35), -40.0), (2.89, (0.65, 0.53, 2.15), -14.0), (3.25, (0.65, 0.53, 2.2), -20.0),
            (3.5, (0.65, 0.53, 2.2), -20.0), (3.59, (0.50, 0.50, 2.05), 0.0), (3.75, (0.50, 0.50, 2.07), 3.0),
            (3.9, (0.50, 0.50, 2.05), -2.0), (4.05, (0.50, 0.50, 2.07), 2.5), (4.18, (0.50, 0.50, 2.05), 0.0)]
    mains += [(t, P(*k, vert, RECL_B, la)) for t, k, la in cles]
    ts = 4.2
    H_av = P(0.50, 0.50, 2.05, vert, RECL_B, 0.0)
    m2, i2 = s1.fin(ts, H_av, vert, pousse=(0.35, -1.0, -0.9))
    mains += [(ts, H_av)] + m2
    inten += [(ts - 0.02, vert, 1500.0, 1.0)] + i2[1:]
    lacets = [(0.0, 0.0), (0.3, 0.0), (0.92, LACET0), (1.45, LACET0 + 6), (1.95, LACET0)] + [(t, la) for t, _, la in cles]
    return {
        "titre": "B2 : dressée, elle se tourne vers toi",
        "mains": mains, "intention": inten, "duree": ts + 1.5,
        "recline": [(0.0, 0.0), (0.3, 0.0), (0.92, RECL_B), (ts, RECL_B), (ts + 0.6, 0.0), (ts + 1.5, 0.0)],
        "lacet_face": lacets + [(ts + 0.6, 0.0), (ts + 1.5, 0.0)],
        "roulis": [(0.0, None), (0.8, 0.0), (ts, 0.0), (ts + 0.6, None)],
        "vue": [(0.0, 0, 0, 0), (ts, 0, 0, 0), (ts + 0.1, -1.0, 0.5, 2.5), (ts + 0.6, 0, 0, 0), (ts + 1.5, 0, 0, 0)],
        "secousses": [(2.0, 1.0), (2.8, 1.2), (3.5, 1.5)],
        "regard": REGARD,
        # les deux mains restent sur la poignée, la gauche juste sous la garde (sous la lame dressée)
        "gauche": {"lache": 99.0, "prise": 99.0, "chemin": [(0.0, APPUI_B)], "arrache": 99.0, "reprise": 99.0},
        "murmures": [2.0, 2.8, 3.5], "sursaut": ts,
    }


RECL_B = float(os.environ.get("I2_RECL_B", -8.0))  # B2 : haut de la lame dressée un peu vers le joueur
LACET0 = float(os.environ.get("I2_LACET0", -55.0))  # B2 : face tournée au départ (œil de profil)


s1.VARIANTES.update({"A2": variante_A2, "B2": variante_B2})

if __name__ == "__main__":
    out = sys.argv[1]
    noms = sys.argv[2:] or ["A2", "B2"]
    os.makedirs(out, exist_ok=True)
    poses, rapports = [], {}
    for nom in noms:
        var, frames, mes = s1.construire(nom)
        poses += motion.to_json("Inspect" + nom, frames)
        rapports[nom] = {"resume": s1.resume(var, frames, mes), "par_image": mes}
        r = rapports[nom]["resume"]
        print(nom, json.dumps({k: r[k] for k in ("oeil_max_pct", "oeil_uv_au_plus_proche", "acoups_gain_pts_012s",
                                                 "face_cos_min_tenue", "face_cos_au_plus_proche", "avant_bras_reel_max",
                                                 "images_avant_bras_reel_plus_de_0_125", "reticule_dans_lame_s",
                                                 "images_reticule_dans_lame", "defauts", "rotation_arme_max_deg_image")},
                              ensure_ascii=False, default=float))
    json.dump(poses, open(os.path.join(out, "poses.json"), "w", encoding="utf-8"))
    json.dump(rapports, open(os.path.join(out, "rapport.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1,
              default=float)
