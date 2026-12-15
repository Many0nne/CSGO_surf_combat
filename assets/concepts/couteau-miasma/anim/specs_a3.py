"""Pistes de l'étape A3 (#694) : clés de l'arme sur le repos E (specs_a2bis.py, MIASMA_REPOS), temps en secondes.

Le poids vient du profil : départ immédiat, frappe en 1 à 3 images (clés toutes les 1/30 s), dépassement, pointe en
retard sur les mains, relevé lent, tassement sous le repos. Regard (règle de l'utilisateur, 12/12) : hors attaque
l'œil regarde le joueur ; pendant une attaque il se jette vers la cible en 1 à 2 images au départ du coup, la tient
pendant la frappe, puis revient vers le joueur pendant la récupération, en retard sur la lame. `regard(t)` = poids de
la cible (0 = le joueur, 1 = la cible) ; `cible` = point visé, espace caméra (portée de mêlée ≈ 6 studs devant).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from specs_a2bis import LAME, MID, POMMEAU, REST, k, near_rest, pos, rest  # noqa: E402

F = 1 / 30  # une image


# Cette méthode permet une transition douce de 0 à 1 entre deux instants lorsqu'on écrit un poids de regard ou de prise.
def smooth(t, a, b):
    if t <= a:
        return 0.0
    if t >= b:
        return 1.0
    x = (t - a) / (b - a)
    return x * x * (3 - 2 * x)


# Cette méthode permet d'écrire le poids du regard d'une attaque : saut vers la cible de t0 à t0 + 2 images, tenue
# jusqu'à t1, retour vers le joueur de t1 à t2.
def regard_attaque(t0, t1, t2):
    return lambda t: smooth(t, t0, t0 + 2 * F) * (1 - smooth(t, t1, t2))


REPOS = {
    "duree": 3.0,
    "respiration": (0.03, 3.0),
    "keys": [rest("Repos", 0.0), rest("Repos", 3.0)],
}

# Tailles (A3 bis) : la lame ne sort plus du cadre. Départ immédiat (image 1 : lame déjà repartie derrière l'épaule),
# frappe en arc de 5 images, de face, accélération au début, passage au centre à l'image 4 (marqueur « Stab Sound »,
# instant des dégâts dans WeaponSystem), fin de frappe basse du côté opposé, lame visible ; dépassement court, la
# pointe qui continue après l'arrêt des mains, rebond ; à 0,4 s la lame commence à se relever ; puis relevé lent.
# Shoot : de l'épaule gauche vers le bas droit (rotation de la lame dans le sens horaire, face au joueur).


# Cette méthode permet d'écrire les clés d'une taille en arc pour un côté (sx = 1 : de gauche à droite, -1 : miroir).
def taille(track, sx, source):
    def P(u, v, d):  # position miroir
        return pos(0.5 + sx * (u - 0.5), v, d)

    def B(x, y, z):  # direction miroir
        return [sx * x, y, z]

    return [
        rest(track, 0.0),
        k(track, 1 * F, "départ : lame repartie derrière l'épaule", source, H=P(0.36, 0.78, 3.6),
          b=B(-0.55, 0.8, 0.25), f="gaze"),
        k(track, 2 * F, "arc", source, H=P(0.4, 0.74, 3.5), b=B(-0.25, 0.95, -0.1), f=[0, 0, 1]),
        k(track, 3 * F, "arc", source, H=P(0.47, 0.72, 3.45), b=B(0.35, 0.92, -0.15), f=[0, 0, 1]),
        k(track, 4 * F, "arc : passage au centre (dégâts)", source, H=P(0.54, 0.74, 3.45), b=B(0.85, 0.45, -0.2),
          f=[0, 0, 1]),
        k(track, 5 * F, "fin d'arc : les mains freinent", source, H=P(0.57, 0.74, 3.05), b=B(0.996, -0.087, -0.02),
          f=[0, 0, 1]),
        # A3 ter : l'arrêt vit. Les mains freinent en se rapprochant (2,6 studs), la lame continue sa rotation de
        # 11° (la pointe passe devant les mains), est retenue, revient un peu, puis commence à remonter.
        k(track, 6 * F, "les mains freinent", source, H=P(0.572, 0.725, 2.85), b=B(0.978, -0.208, -0.02),
          f=[0, 0, 1]),
        k(track, 7 * F, "les mains s'arrêtent", source, H=P(0.576, 0.73, 2.72), b=B(0.946, -0.326, -0.02),
          f=[0, 0, 1]),
        k(track, 8 * F, "la lame continue", source, H=P(0.58, 0.734, 2.64), b=B(0.906, -0.423, -0.02),
          f=[0, 0, 1]),
        k(track, 9 * F, "la pointe passe devant les mains (+11°)", source, H=P(0.58, 0.736, 2.6), b=B(0.866, -0.500, -0.02),
          f=[0, 0, 1]),
        k(track, 10 * F, "retenue", source, H=P(0.58, 0.735, 2.6), b=B(0.906, -0.423, -0.02),
          f=[0, 0, 1]),
        k(track, 11 * F, "revient un peu", source, H=P(0.578, 0.732, 2.64), b=B(0.946, -0.326, -0.02),
          f=[0, 0, 1]),
        k(track, 12 * F, "0,4 s : commence à remonter", source, H=P(0.575, 0.728, 2.68), b=B(0.978, -0.208, -0.02),
          f=[0, 0, 1]),
    ]


SHOOT = {
    "duree": 1.0,
    "marqueur": 4 * F,
    "cible": pos(0.88, 0.8, 4.0),
    "regard": regard_attaque(0.0, 0.3, 0.8),
    "keys": taille("Shoot", 1, "04-C") + [
        k("Shoot", 17 * F, "relevé lent : la lame remonte par la droite", "02-E", H=pos(0.64, 0.84, 3.4),
          b=[0.9, 0.3, -0.3], f="gaze"),
        k("Shoot", 22 * F, "relevé", "02-E / 04-A", H=pos(0.7, 0.88, 3.4), b=[0.15, 0.97, -0.3], f="gaze"),
        near_rest("Shoot", 26 * F, "tassement", "04-A", dH=(0, -0.15, 0), tilt=4),
        rest("Shoot", 1.0),
    ],
}

SHOOT2 = {
    "duree": 32 * F,
    "marqueur": 4 * F,
    "cible": pos(0.12, 0.8, 4.0),
    "regard": regard_attaque(0.0, 0.3, 0.85),
    "keys": taille("Shoot2", -1, "04-C (miroir)") + [
        k("Shoot2", 18 * F, "relevé lent : la lame remonte par la gauche vers le repos", "02-E",
          H=pos(0.5, 0.9, 3.4), b=[-0.95, 0.1, -0.25], f="gaze"),
        k("Shoot2", 23 * F, "relevé", "02-E / 04-A", H=pos(0.68, 0.92, 3.4), b=[-0.9, 0.38, -0.15], f="gaze"),
        near_rest("Shoot2", 27 * F, "tassement", "04-A", dH=(0, -0.15, 0), tilt=4),
        rest("Shoot2", 32 * F),
    ],
}

# Stab : armé et récupération à plat gardés ; la frappe descend dans le cadre jusqu'à l'impact bas, visible ; le relevé
# bouge tout du long (remontée continue), puis la masse oscille en arrivant au repos.
STAB = {
    "duree": 1.2,
    "marqueur": 9 * F,
    "cible": pos(0.15, 0.85, 4.0),
    "regard": regard_attaque(0.0, 0.45, 1.0),
    "keys": [
        rest("Stab", 0.0),
        k("Stab", 1 * F, "armé", "04-C", H=pos(0.66, 0.8, 3.7), b=[-0.45, 0.8, 0.25], f="gaze"),
        k("Stab", 3 * F, "armé", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze"),
        k("Stab", 7.5 * F, "fin d'armé", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.7], f="gaze"),
        k("Stab", 8 * F, "frappe", "04-C", H=pos(0.6, 0.72, 3.9), b=[-0.55, 0.65, -0.5], f=[0.3, 0, 1]),
        k("Stab", 8.5 * F, "frappe", "04-C", H=pos(0.56, 0.66, 3.6), b=[-0.75, 0.25, -0.6], f=[0.2, 0, 1]),
        k("Stab", 9 * F, "frappe : passage au centre (dégâts)", "04-C", H=pos(0.52, 0.66, 3.45),
          b=[-0.9, -0.3, -0.25], f=[0.1, 0, 1]),
        k("Stab", 10 * F, "frappe", "04-C", H=pos(0.45, 0.76, 3.4), b=[-0.88, -0.45, -0.22], f=[0.05, 0, 1]),
        k("Stab", 11 * F, "impact bas, lame visible", "04-C", H=pos(0.4, 0.82, 3.4), b=[-0.9, -0.42, -0.2],
          f=[0, 0, 1]),
        k("Stab", 12.5 * F, "dépassement", "04-C", H=pos(0.44, 0.86, 3.35), b=[-0.95, -0.3, -0.2], f=[0, 0, 1]),
        k("Stab", 15 * F, "traîne à plat", "04-D", H=pos(0.6, 0.97, 3.2), b=[-1, -0.08, -0.2], f="gaze"),
        k("Stab", 19 * F, "relevé à plat, continu", "04-D / 02-E", H=pos(0.63, 0.965, 3.25), b=[-1, 0.02, -0.2],
          f="gaze"),
        k("Stab", 23.5 * F, "relevé à plat, continu", "04-D / 02-E", H=pos(0.67, 0.955, 3.28), b=[-1, 0.12, -0.19],
          f="gaze"),
        k("Stab", 27.5 * F, "relevé à plat", "04-D / 02-E", H=pos(0.72, 0.94, 3.32), b=[-1, 0.24, -0.17], f="gaze"),
        near_rest("Stab", 30.5 * F, "oscillation : sous le repos", "04-A", dH=(0, -0.12, 0), tilt=5),
        near_rest("Stab", 33.5 * F, "oscillation : un peu au-dessus", "04-A", dH=(0, 0.04, 0), tilt=-1.5),
        rest("Stab", 1.2),
    ],
}

# Stab B (A3 ter) : même piste et même verrou, armé raccourci (3 images vers l'arrière, tenue 1,5 image), passage au
# centre et dégâts à 0,20 s (6 images) au lieu de 0,30 s ; le temps gagné va à la récupération à plat.
STAB_B = {
    "duree": 1.2,
    "marqueur": 6 * F,
    "cible": pos(0.15, 0.85, 4.0),
    "regard": regard_attaque(0.0, 0.35, 1.0),
    "keys": [
        rest("StabB", 0.0),
        k("StabB", 1 * F, "armé", "04-C", H=pos(0.66, 0.8, 3.7), b=[-0.45, 0.8, 0.25], f="gaze"),
        k("StabB", 3 * F, "armé", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze"),
        k("StabB", 4.5 * F, "tenue courte", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.6], f="gaze"),
        k("StabB", 5 * F, "frappe", "04-C", H=pos(0.6, 0.72, 3.9), b=[-0.55, 0.65, -0.5], f=[0.3, 0, 1]),
        k("StabB", 5.5 * F, "frappe", "04-C", H=pos(0.56, 0.66, 3.6), b=[-0.75, 0.25, -0.6], f=[0.2, 0, 1]),
        k("StabB", 6 * F, "frappe : passage au centre (dégâts)", "04-C", H=pos(0.52, 0.66, 3.45),
          b=[-0.9, -0.3, -0.25], f=[0.1, 0, 1]),
        k("StabB", 7 * F, "frappe", "04-C", H=pos(0.45, 0.76, 3.4), b=[-0.88, -0.45, -0.22], f=[0.05, 0, 1]),
        k("StabB", 8 * F, "impact bas, lame visible", "04-C", H=pos(0.4, 0.82, 3.4), b=[-0.9, -0.42, -0.2],
          f=[0, 0, 1]),
        k("StabB", 9.5 * F, "dépassement", "04-C", H=pos(0.44, 0.86, 3.35), b=[-0.95, -0.3, -0.2], f=[0, 0, 1]),
        k("StabB", 12 * F, "traîne à plat", "04-D", H=pos(0.6, 0.97, 3.2), b=[-1, -0.08, -0.2], f="gaze"),
        k("StabB", 17 * F, "relevé à plat, continu", "04-D / 02-E", H=pos(0.63, 0.965, 3.25), b=[-1, 0.02, -0.2],
          f="gaze"),
        k("StabB", 22.5 * F, "relevé à plat, continu", "04-D / 02-E", H=pos(0.67, 0.955, 3.28), b=[-1, 0.12, -0.19],
          f="gaze"),
        k("StabB", 27.5 * F, "relevé à plat", "04-D / 02-E", H=pos(0.72, 0.94, 3.32), b=[-1, 0.24, -0.17], f="gaze"),
        near_rest("StabB", 30.5 * F, "oscillation : sous le repos", "04-A", dH=(0, -0.12, 0), tilt=5),
        near_rest("StabB", 33.5 * F, "oscillation : un peu au-dessus", "04-A", dH=(0, 0.04, 0), tilt=-1.5),
        rest("StabB", 1.2),
    ],
}

EQUIP = {
    "duree": 1.0,
    "keys": [
        k("Equip", 0.0, "entrée", "03-F", H=pos(0.85, 1.25, 2.9), b=[-0.15, 1, -0.35], f=[0, 0, 1], hide_Left=1),
        k("Equip", 3 * F, "montée", "03-F", H=pos(0.83, 1.05, 3.0), b=[-0.15, 1, -0.3], f=[0, 0, 1], hide_Left=1),
        k("Equip", 6 * F, "lame dressée", "03-F", H=pos(0.8, 0.86, 3.3), b=[-0.15, 1, -0.25], f="gaze", hide_Left=1,
          decal_Left=[0, -3.0, 1.0]),
        k("Equip", 9 * F, "la gauche arrive", "03-F", H=pos(0.76, 0.86, 3.3), b=[-0.6, 0.8, -0.2], f="gaze",
          decal_Left=[0, -1.2, 0.4]),
        near_rest("Equip", 13 * F, "la lame tombe sous le repos", "réception", dH=(0, -0.3, 0), tilt=12),
        near_rest("Equip", 18 * F, "rebond", "réception", dH=(0, 0.06, 0), tilt=-2),
        rest("Equip", 26 * F),
        rest("Equip", 1.0),
    ],
}

# Inspect : la main gauche (contre la lame au repos) passe sous la lame et la soutient, à plat ; la droite garde le
# manche. La lame vient près de la caméra, l'œil gros ; le joueur l'incline d'un côté puis de l'autre, l'œil ne le
# lâche pas du regard ; il se fige, approche encore (murmures), puis l'arme revient au repos : fin A calme, fin B sèche.
SOUS = [0.0, -3.0, 0.0]  # point de la lame que soutient la main gauche (repère de l'arme), balayé par search_inspect.py
DESSOUS = [0.0, -0.85, -0.3]  # la main est derrière la lame, juste sous son bord inférieur : seul l'avant-bras sous la lame se voit (espace caméra)
DERRIERE_MANCHE = [0.0, 0.0, -0.25]  # le bout du bras droit passe derrière le manche : le cuir reste visible


# Cette méthode permet d'écrire une clé de l'inspect (lame tenue des deux mains, main gauche dessous, face de l'œil
# tournée vers le joueur puis inclinée de `roll` degrés autour de la lame).
def ki(t, label, H, b, roll=0.0):
    return k("Inspect", t, label, "original", H=H, b=b, f="gaze", roll=roll, grip_Left=SOUS, decal_Left=DESSOUS,
             decal_Right=DERRIERE_MANCHE)


INSPECT_TRONC = [
    rest("Inspect", 0.0),
    k("Inspect", 0.35, "la main gauche glisse vers la lame", "04-D", H=pos(0.7, 0.84, 2.8), b=[-0.95, 0.3, -0.1],
      grip_Left=[0.0, -1.0, 0.0], decal_Left=[0.0, -0.2, 0.05]),
    ki(0.8, "lame amenée près, à plat", pos(0.7, 0.7, 2.05), [-1, 0.06, -0.1]),
    ki(1.1, "tenue", pos(0.7, 0.68, 1.9), [-1, 0.05, -0.1]),
    ki(2.0, "inclinée d'un côté : un bord vient vers la caméra", pos(0.72, 0.67, 1.9), [-1, 0.1, -0.3], roll=26),
    ki(3.0, "inclinée de l'autre", pos(0.68, 0.7, 1.9), [-1, -0.03, 0.2], roll=-26),
    ki(3.7, "revient de face, se fige (murmure 1)", pos(0.7, 0.68, 1.88), [-1, 0.05, -0.1]),
    ki(4.4, "approche encore (murmure 2)", pos(0.69, 0.665, 1.65), [-1, 0.05, -0.1]),
    ki(4.9, "tenue, emprise (murmure 3)", pos(0.69, 0.662, 1.6), [-1, 0.052, -0.1]),
]

INSPECT_A = {  # fin calme
    "duree": 6.2,
    "keys": INSPECT_TRONC + [
        k("Inspect", 5.5, "redescend lentement", "02-E", H=pos(0.72, 0.88, 2.8), b=[-0.95, 0.35, -0.12],
          grip_Left=[0.0, -1.0, 0.0], decal_Left=[0.0, -0.2, 0.05]),
        rest("Inspect", 6.2),
    ],
}
INSPECT_B = {  # fin sèche : le joueur se reprend et rabat l'arme d'un coup
    "duree": 5.75,
    "keys": INSPECT_TRONC + [
        k("Inspect", 5.05, "le joueur se reprend : l'arme est rabattue", "02-E", H=pos(0.72, 0.98, 3.0),
          b=[-0.9, 0.2, -0.2], grip_Left=[0.0, -0.4, 0.0], decal_Left=[0.0, -0.1, 0.0]),
        near_rest("Inspect", 5.35, "tassement", "02-E", dH=(0, -0.15, 0), tilt=4),
        rest("Inspect", 5.75),
    ],
}

PISTES = {
    "Repos": REPOS,
    "Equip": EQUIP,
    "Shoot": SHOOT,
    "Shoot2": SHOOT2,
    "Stab": STAB,
    "StabB": STAB_B,
    "InspectA": INSPECT_A,
    "InspectB": INSPECT_B,
}
