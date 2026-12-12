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

SHOOT = {
    "duree": 1.0,
    "cible": pos(0.6, 0.6, 6.0),
    "regard": regard_attaque(0.0, 0.25, 0.75),
    "keys": [
        rest("Shoot", 0.0),
        k("Shoot", 1 * F, "départ", "04-C", H=pos(0.38, 0.76, 3.9), b=[0.25, 0.75, 0.45], f="gaze"),
        k("Shoot", 2 * F, "frappe", "04-C", H=pos(0.45, 0.6, 3.3), b=[0.85, -0.45, -0.1], f=[0, 0, 1]),
        k("Shoot", 3 * F, "frappe", "04-C", H=pos(0.58, 0.75, 3.1), b=[0.75, -0.62, -0.1], f=[0, 0, 1]),
        k("Shoot", 4 * F, "dépassement", "04-C", H=pos(0.7, 0.9, 3.0), b=[0.6, -0.75, -0.1], f=[0, 0, 1]),
        k("Shoot", 6 * F, "dépassement", "04-C", H=pos(0.8, 1.02, 2.8), b=[0.7, -0.6, -0.3], f=[0, 0.2, 1]),
        k("Shoot", 10 * F, "traîne", "02-E", H=pos(0.84, 1.15, 2.6), b=[0.9, -0.3, -0.35], f=[0, 0.3, 1]),
        k("Shoot", 14 * F, "relevé", "02-E", H=pos(0.84, 1.1, 2.9), b=[0.5, 0.2, -0.85], f=[0, 0.6, 0.6]),
        k("Shoot", 18 * F, "relevé", "02-E / 04-A", H=pos(0.76, 1.0, 3.3), b=[-0.35, 1, -0.3], f="gaze"),
        k("Shoot", 22 * F, "relevé", "04-A", H=pos(0.76, 0.95, 3.4), b=[-0.8, 0.6, -0.15], f="gaze"),
        near_rest("Shoot", 26 * F, "tassement", "04-A", dH=(0, -0.18, 0), tilt=4),
        rest("Shoot", 1.0),
    ],
}

SHOOT2 = {
    "duree": 32 * F,
    "cible": pos(0.4, 0.6, 6.0),
    "regard": regard_attaque(0.0, 0.25, 0.8),
    "keys": [
        rest("Shoot2", 0.0),
        k("Shoot2", 1 * F, "départ", "04-C (miroir)", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze"),
        k("Shoot2", 2 * F, "frappe", "04-C (miroir)", H=pos(0.55, 0.6, 3.3), b=[-0.85, -0.45, -0.1], f=[0, 0, 1]),
        k("Shoot2", 3 * F, "frappe", "04-C (miroir)", H=pos(0.42, 0.75, 3.1), b=[-0.75, -0.62, -0.1], f=[0, 0, 1]),
        k("Shoot2", 4 * F, "dépassement", "04-C (miroir)", H=pos(0.3, 0.9, 3.0), b=[-0.6, -0.75, -0.1], f=[0, 0, 1]),
        k("Shoot2", 6 * F, "dépassement", "04-C (miroir)", H=pos(0.22, 1.02, 2.8), b=[-0.7, -0.6, -0.3], f=[0, 0.2, 1]),
        k("Shoot2", 10 * F, "traîne", "02-E", H=pos(0.18, 1.15, 2.6), b=[-0.9, -0.3, -0.35], f=[0, 0.3, 1]),
        k("Shoot2", 15 * F, "relevé", "02-E", H=pos(0.35, 1.08, 3.1), b=[-0.95, 0.0, -0.3], f="gaze"),
        k("Shoot2", 21 * F, "relevé", "02-E / 04-A", H=pos(0.6, 1.0, 3.3), b=[-0.9, 0.3, -0.15], f="gaze"),
        near_rest("Shoot2", 27 * F, "tassement", "04-A", dH=(0, -0.18, 0), tilt=4),
        rest("Shoot2", 32 * F),
    ],
}

STAB = {
    "duree": 1.2,
    "cible": pos(0.45, 0.62, 6.0),
    "regard": regard_attaque(0.0, 0.4, 1.0),
    "keys": [
        rest("Stab", 0.0),
        k("Stab", 1 * F, "armé", "04-C", H=pos(0.66, 0.8, 3.7), b=[-0.45, 0.8, 0.25], f="gaze"),
        k("Stab", 3 * F, "armé", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze"),
        k("Stab", 7.5 * F, "fin d'armé", "04-C", H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.7], f="gaze"),
        k("Stab", 8 * F, "frappe", "04-C", H=pos(0.6, 0.72, 3.9), b=[-0.4, 0.55, -0.75], f=[0.6, 0, 0.8]),
        k("Stab", 8.5 * F, "frappe", "04-C", H=pos(0.56, 0.62, 3.6), b=[-0.75, 0.0, -0.65], f=[0.2, 0, 1]),
        k("Stab", 9 * F, "frappe", "04-C", H=pos(0.52, 0.6, 3.4), b=[-0.85, -0.5, -0.15], f=[0.1, 0, 1]),
        k("Stab", 10 * F, "impact", "04-C", H=pos(0.22, 0.92, 3.2), b=[-0.45, -0.85, -0.25], f=[0.1, -0.2, 1]),
        k("Stab", 12 * F, "dépassement", "04-C", H=pos(0.3, 1.05, 3.0), b=[-0.8, -0.5, -0.3], f=[0, 0, 1]),
        k("Stab", 13.5 * F, "traîne à plat", "04-D", H=pos(0.62, 0.98, 3.2), b=[-1, -0.05, -0.2], f="gaze"),
        k("Stab", 27.5 * F, "relevé à plat, lent", "04-D / 02-E", H=pos(0.7, 0.94, 3.3), b=[-1, 0.2, -0.18], f="gaze"),
        near_rest("Stab", 32.5 * F, "tassement", "04-A", dH=(0, -0.15, 0), tilt=3),
        rest("Stab", 1.2),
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
DESSOUS = [0.0, -0.35, 0.1]  # la main est sous la lame (décalage espace caméra)


# Cette méthode permet d'écrire une clé de l'inspect (lame tenue des deux mains, main gauche dessous, face de l'œil
# tournée vers le joueur puis inclinée de `roll` degrés autour de la lame).
def ki(t, label, H, b, roll=0.0):
    return k("Inspect", t, label, "original", H=H, b=b, f="gaze", roll=roll, grip_Left=SOUS, decal_Left=DESSOUS)


INSPECT_TRONC = [
    rest("Inspect", 0.0),
    k("Inspect", 0.35, "la main gauche glisse vers la lame", "04-D", H=pos(0.7, 0.84, 2.8), b=[-0.95, 0.3, -0.1],
      grip_Left=[0.0, -1.0, 0.0], decal_Left=[0.0, -0.2, 0.05]),
    ki(0.8, "lame amenée près, à plat", pos(0.7, 0.7, 2.05), [-1, 0.06, -0.1]),
    ki(1.1, "tenue", pos(0.7, 0.68, 1.9), [-1, 0.05, -0.1]),
    ki(2.0, "inclinée d'un côté", pos(0.71, 0.68, 1.9), [-1, 0.1, -0.12], roll=22),
    ki(3.0, "inclinée de l'autre", pos(0.69, 0.69, 1.9), [-1, 0.0, -0.08], roll=-22),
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
    "InspectA": INSPECT_A,
    "InspectB": INSPECT_B,
}
