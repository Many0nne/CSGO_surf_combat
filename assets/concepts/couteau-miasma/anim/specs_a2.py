"""Poses de l'étape A2 (#694) : trois repos (A, B, C) et les poses clés des cinq pistes sur le repos recommandé.

H = centre des deux prises (espace caméra), donné par pos(u, v, profondeur) ; b = direction de la lame ; f = face de
l'œil ("gaze" : roulis qui tourne le regard au repos de l'œil vers le joueur). Temps en secondes depuis le début de
la piste ; « source » = extrait de Chivalry dont la pose prend l'esprit (A1), ou « original ».
"""


# Cette méthode permet de placer un point par sa position à l'écran (u, v, origine en haut à gauche) et sa profondeur
# lorsqu'on écrit une pose en pensant au cadrage.
def pos(u, v, depth):
    return [(2 * u - 1) * depth * 16 / 9, (1 - 2 * v) * depth, -depth]


S = 0.75  # échelle de l'arme dans le viewmodel (repos recommandé A)
REST = {"H": [-0.6, -1.7, -3.0], "b": [1, 0.3, -0.25], "scale": S}


# Cette méthode permet de dériver une pose du repos recommandé lorsqu'une pose clé n'en change que quelques champs.
def k(track, t, label, source, **kw):
    d = dict(REST)
    d.update(kw)
    d.update({"track": track, "t": t, "label": label, "source": source})
    return d


REPOS = [
    ("ReposA", {**REST, "track": "Repos", "t": 0, "label": "A : en travers, bas, échelle 0,75", "source": "original"}),
    (
        "ReposB",
        {
            "H": [1.35, -1.7, -2.8],
            "b": [0.75, 0.6, 0.25],
            "scale": 0.7,
            "track": "Repos",
            "t": 0,
            "label": "B : sur l'épaule droite, échelle 0,7",
            "source": "original",
        },
    ),
    (
        "ReposC",
        {
            "H": [-0.5, -1.6, -2.8],
            "b": [1, 0.38, -0.3],
            "scale": 0.9,
            "track": "Repos",
            "t": 0,
            "label": "C : en travers, plus grande (0,9), plus relevée",
            "source": "original",
        },
    ),
]

SHOOT = [
    ("Shoot_1", k("Shoot", 0.0, "repos", "—")),
    (
        "Shoot_2",
        k("Shoot", 0.033, "départ : mains au bord droit, lame levée (1 image)", "04-C",
          H=pos(0.95, 0.52, 2.6), b=[-0.6, 0.78, 0.0], f=[0.2, 0.2, 1]),
    ),
    (
        "Shoot_3",
        k("Shoot", 0.067, "frappe : diagonale vers le bas gauche", "04-C",
          H=pos(0.55, 0.6, 3.3), b=[-0.85, -0.45, -0.1], f=[0, 0, 1]),
    ),
    (
        "Shoot_4",
        k("Shoot", 0.133, "dépassement : sort en bas à gauche", "04-C",
          H=pos(0.3, 0.9, 3.0), b=[-0.6, -0.75, -0.1], f=[0, 0, 1]),
    ),
    (
        "Shoot_5",
        k("Shoot", 0.33, "traîne : hors champ, pointe en retard", "04-C / 02-E",
          H=pos(0.2, 1.15, 2.6), b=[-0.9, -0.3, -0.35], f=[0, 0.3, 1]),
    ),
    (
        "Shoot_6",
        k("Shoot", 0.6, "relevé : la lame se redresse, lente", "02-E / 04-A",
          H=pos(0.42, 0.95, 3.0), b=[0.25, 1, -0.35], f="gaze"),
    ),
    (
        "Shoot_7",
        k("Shoot", 0.85, "tassement : sous le repos, puis repos à 1,0 s", "04-A",
          H=pos(0.42, 0.85, 3.0), b=[1, 0.18, -0.25]),
    ),
]

SHOOT2 = [
    ("Shoot2_1", k("Shoot2", 0.0, "repos", "—")),
    (
        "Shoot2_2",
        k("Shoot2", 0.033, "départ : mains au centre, lame dressée derrière", "01-B",
          H=pos(0.6, 0.6, 3.1), b=[0.05, 0.85, 0.5], f=[1, 0, 0.6]),
    ),
    (
        "Shoot2_3",
        k("Shoot2", 0.067, "frappe : la lame tombe au centre, bras tendus", "01-B",
          H=pos(0.5, 0.7, 3.4), b=[0.1, 0.45, -0.9], f=[0.6, 0, 0.8]),
    ),
    (
        "Shoot2_4",
        k("Shoot2", 0.117, "dépassement : sort par le bas", "01-B",
          H=pos(0.5, 0.95, 3.0), b=[0.03, -0.8, -0.6], f=[1, 0, 0.3]),
    ),
    (
        "Shoot2_5",
        k("Shoot2", 0.35, "traîne : hors champ en bas, pointe plantée", "01-B",
          H=pos(0.5, 1.2, 2.6), b=[0.1, -0.6, -1], f=[1, 0, 0.3]),
    ),
    (
        "Shoot2_6",
        k("Shoot2", 0.62, "relevé : remonte en biais, face au joueur", "01-C / 02-E",
          H=pos(0.45, 0.97, 3.0), b=[0.6, 0.8, -0.3], f="gaze"),
    ),
    (
        "Shoot2_7",
        k("Shoot2", 0.9, "tassement : sous le repos, puis repos à 1,07 s", "04-A",
          H=pos(0.42, 0.85, 3.0), b=[1, 0.18, -0.25]),
    ),
]

STAB = [
    ("Stab_1", k("Stab", 0.0, "repos", "—")),
    (
        "Stab_2",
        k("Stab", 0.1, "armé : mains au bord droit, lame dressée au-dessus de l'épaule", "04-C (armé court)",
          H=pos(0.9, 0.6, 2.7), b=[-0.5, 0.85, 0.05], f=[0.3, 0.2, 1]),
    ),
    (
        "Stab_3",
        k("Stab", 0.25, "fin d'armé : encore plus haut et en arrière", "04-C",
          H=pos(0.94, 0.56, 2.7), b=[-0.4, 0.9, 0.15], f=[0.35, 0.2, 1]),
    ),
    (
        "Stab_4",
        k("Stab", 0.3, "frappe : grand fendoir à travers l'écran", "04-C",
          H=pos(0.52, 0.6, 3.4), b=[-0.85, -0.5, -0.15], f=[0.1, 0, 1]),
    ),
    (
        "Stab_5",
        k("Stab", 0.333, "impact : plonge en bas à gauche", "04-C",
          H=pos(0.22, 0.92, 2.8), b=[-0.45, -0.85, -0.25], f=[0.1, -0.2, 1]),
    ),
    (
        "Stab_6",
        k("Stab", 0.55, "traîne : à plat en bas, mains à gauche", "04-D",
          H=pos(0.25, 0.97, 2.8), b=[1, -0.05, -0.2], f="gaze"),
    ),
    (
        "Stab_7",
        k("Stab", 0.85, "relevé : à plat, remonte lentement", "04-D / 02-E",
          H=pos(0.33, 0.9, 2.9), b=[1, 0.15, -0.25], f="gaze"),
    ),
    (
        "Stab_8",
        k("Stab", 1.05, "tassement : sous le repos, puis repos à 1,2 s", "04-A",
          H=pos(0.4, 0.86, 3.0), b=[1, 0.22, -0.25]),
    ),
]

EQUIP = [
    (
        "Equip_1",
        k("Equip", 0.0, "entrée : sous le bord droit, main droite seule", "03-F",
          H=pos(0.85, 1.25, 2.6), b=[-0.15, 1, -0.35], f=[0, 0, 1], hide_Left=1, grip_Right=[0, 0.75, 0]),
    ),
    (
        "Equip_2",
        k("Equip", 0.2, "montée : lame dressée à droite, main droite seule", "03-F",
          H=pos(0.76, 0.85, 3.0), b=[0.1, 1, -0.25], f="gaze", hide_Left=1, grip_Right=[0, 0.75, 0]),
    ),
    (
        "Equip_3",
        k("Equip", 0.42, "la gauche prend le pommeau, la lame se couche et tombe", "03-F",
          H=pos(0.45, 0.92, 3.0), b=[1, 0.0, -0.3]),
    ),
    (
        "Equip_4",
        k("Equip", 0.6, "rebond : un peu au-dessus du repos", "réception (« Un geste original »)",
          H=pos(0.41, 0.8, 3.0), b=[1, 0.38, -0.25]),
    ),
    ("Equip_5", k("Equip", 0.85, "tassement : repos", "réception")),
]

TIP = [0.0, -4.3, 0.0]  # prise de la main droite sur la lame, près de la pointe (repère de l'arme)
INSPECT = [
    ("Inspect_1", k("Inspect", 0.0, "repos", "—")),
    (
        "Inspect_2",
        k("Inspect", 0.7, "bascule : lame à plat, main droite près de la pointe", "04-D (mains écartées)",
          H=pos(0.5, 0.74, 2.9), b=[1, 0.0, -0.05], f=[0, 0, 1], gaze=[-14, 8],
          grip_Right=TIP, grip_mid=None),
    ),
    (
        "Inspect_3",
        k("Inspect", 1.5, "l'œil regarde autour (pupille à gauche)", "original",
          H=pos(0.5, 0.72, 2.85), b=[1, 0.03, -0.05], f=[0, 0, 1], gaze=[16, -6], grip_Right=TIP),
    ),
    (
        "Inspect_4",
        k("Inspect", 2.3, "l'œil se fixe sur le joueur (murmure 1)", "original",
          H=pos(0.45, 0.72, 2.7), b=[1, 0.04, 0.08], f="gaze", gaze="camera", grip_Right=TIP),
    ),
    (
        "Inspect_5",
        k("Inspect", 3.2, "emprise : la lame se rapproche (murmure 2)", "original",
          H=pos(0.4, 0.7, 2.25), b=[1, 0.05, 0.1], f="gaze", gaze="camera", grip_Right=TIP),
    ),
    (
        "Inspect_6",
        k("Inspect", 4.0, "à-coup : encore plus près (murmure 3)", "original",
          H=pos(0.38, 0.69, 2.0), b=[1, 0.07, 0.15], f="gaze", gaze="camera", grip_Right=TIP),
    ),
    (
        "Inspect_7",
        k("Inspect", 4.35, "sursaut : l'arme repart d'un coup sec", "02-E (récupération)",
          H=pos(0.38, 0.97, 3.1), b=[1, -0.1, -0.3], gaze=[-17, 0]),
    ),
    ("Inspect_8", k("Inspect", 5.2, "repos", "02-E")),
]

# Vues de près de la prise (caméra externe, aperçu Blender seulement) : repos A et frappe de Shoot, vues de 3/4 avant.
PRES = [
    ("Prise_repos", {**REST, "track": "Prise", "t": 0, "label": "repos A, vue de près (3/4 avant-bas)",
                     "source": "original", "cam_view": [0.4, 3.6, -1.2]}),
    ("Prise_frappe", {**dict(SHOOT[2][1]), "track": "Prise", "t": 0.067, "label": "frappe de Shoot, vue de près",
                      "source": "04-C", "cam_view": [0.4, 3.6, -1.2]}),
]

SPECS = REPOS + SHOOT + SHOOT2 + STAB + EQUIP + INSPECT + PRES
