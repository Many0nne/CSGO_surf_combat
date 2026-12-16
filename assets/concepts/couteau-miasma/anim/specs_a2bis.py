"""Poses de l'étape A2 bis (#694) : cinq repos (A à E) et les poses clés des cinq pistes sur le repos choisi.

Le repos se choisit par la variable d'environnement MIASMA_REPOS (A, B, C, D ou E ; défaut : REPOS_DEFAUT) : toutes les
pistes se recalculent dessus en une commande :
    MIASMA_REPOS=D uv run run_poses.py specs_a2bis.py <dossier>

Le repos porte l'attribution des prises : la main du côté où part la lame tient le manche contre la lame, l'autre contre
le pommeau, pour que les avant-bras ne se croisent pas au repos. Les prises ne changent pas d'une piste à l'autre (une
main ne glisse pas le long du manche), sauf dans l'inspect, où une main lâche le manche pour prendre la lame.

Les pistes sont écrites pour les repos « lame vers la gauche » (D, E : main gauche contre la lame, armé naturel par-dessus
l'épaule gauche) et retournées en miroir gauche-droite pour les repos « lame vers la droite » (A, B, C). Les poses de
tassement et de rebond sont des décalages du repos choisi.

H = centre des deux prises (espace caméra), donné par pos(u, v, profondeur) ; b = direction de la lame ; f = face de
l'œil ("gaze" : roulis qui tourne le regard au repos de l'œil vers le joueur). Temps en secondes depuis le début de la
piste ; « source » = extrait de Chivalry dont la pose prend l'esprit (A1), ou « original ».
"""

import os

import numpy as np

REPOS_DEFAUT = "E"

LAME = [0.0, 0.12, 0.0]  # prise contre la lame (repère de l'arme)
POMMEAU = [0.0, 1.38, 0.0]  # prise contre le pommeau
MID = [0.0, -3.0, 0.0]  # prise au milieu de la lame (inspect)
GRIPS_DROITE = {"grip_Right": LAME, "grip_Left": POMMEAU}  # lame vers la droite : main droite côté lame
GRIPS_GAUCHE = {"grip_Right": POMMEAU, "grip_Left": LAME}  # lame vers la gauche : main gauche côté lame


# Cette méthode permet de placer un point par sa position à l'écran (u, v, origine en haut à gauche) et sa profondeur
# lorsqu'on écrit une pose en pensant au cadrage.
def pos(u, v, depth):
    return [(2 * u - 1) * depth * 16 / 9, (1 - 2 * v) * depth, -depth]


REPOS = {
    "A": {"H": [-0.6, -1.7, -3.0], "b": [1, 0.3, -0.25], "scale": 0.75, **GRIPS_DROITE,
          "label": "A : en travers vers la droite, bas, échelle 0,75"},
    "B": {"H": [1.35, -1.7, -2.8], "b": [0.75, 0.6, 0.25], "scale": 0.7, **GRIPS_DROITE,
          "label": "B : sur l'épaule droite, échelle 0,7"},
    "C": {"H": [-0.5, -1.6, -2.8], "b": [1, 0.38, -0.3], "scale": 0.9, **GRIPS_DROITE,
          "label": "C : en travers vers la droite, plus grande (0,9)"},
    "D": {"H": pos(0.74, 0.9, 3.2), "b": [-1, 0.06, -0.12], "scale": 0.95, **GRIPS_GAUCHE,
          "label": "D : couchée en travers du bas, pointe à gauche (0,95)"},
    "E": {"H": pos(0.78, 0.92, 3.4), "b": [-0.9, 0.45, -0.12], "scale": 0.95, **GRIPS_GAUCHE,
          "label": "E : pointe vers le haut gauche (27°), sous le réticule (0,95)"},
}
CHOIX = os.environ.get("MIASMA_REPOS", REPOS_DEFAUT)
REST = {k: v for k, v in REPOS[CHOIX].items() if k != "label"}
MIROIR = REST["grip_Left"] == POMMEAU  # repos lame vers la droite : pistes retournées


# Cette méthode permet de retourner une pose en miroir gauche-droite (positions, directions, regard, mains) lorsque le
# repos choisi tient la lame vers la droite.
def mirror(d):
    d = dict(d)
    for key in ("H", "b"):
        if key in d:
            d[key] = [-d[key][0], d[key][1], d[key][2]]
    if isinstance(d.get("f"), list):
        d["f"] = [-d["f"][0], d["f"][1], d["f"][2]]
    if isinstance(d.get("gaze"), list):
        d["gaze"] = [-d["gaze"][0], d["gaze"][1]]
    for a, b in (("grip_Right", "grip_Left"), ("hide_Right", "hide_Left")):
        va, vb = d.pop(a, None), d.pop(b, None)
        if va is not None:
            d[b] = va
        if vb is not None:
            d[a] = vb
    return d


# Cette méthode permet d'écrire une pose clé absolue (frappe, armé, inspect), écrite pour un repos lame vers la gauche
# et retournée en miroir si besoin ; les prises sont celles du repos sauf mention.
def k(track, t, label, source, **kw):
    pose = {"grip_Right": POMMEAU, "grip_Left": LAME, "scale": REST["scale"]}
    pose.update(kw)
    if MIROIR:
        pose = mirror(pose)
    pose.update({"track": track, "t": t, "label": label, "source": source})
    return pose


# Cette méthode permet d'écrire une pose comme un décalage du repos (position du manche en studs, inclinaison de la
# lame en degrés : positive = pointe plus basse) lorsqu'elle doit suivre le repos choisi (tassement, rebond, retour).
def near_rest(track, t, label, source, dH=(0, 0, 0), tilt=0.0, **kw):
    d = dict(REST)
    d["H"] = list(np.add(REST["H"], dH))
    b = np.asarray(REST["b"], dtype=float)
    a = np.radians(tilt if b[0] < 0 else -tilt)
    c, s = np.cos(a), np.sin(a)
    d["b"] = [c * b[0] - s * b[1], s * b[0] + c * b[1], b[2]]
    d.update(kw)
    d.update({"track": track, "t": t, "label": label, "source": source})
    return d


# Cette méthode permet de reprendre le repos choisi tel quel comme pose d'une piste (début, fin).
def rest(track, t, label="repos", source="—"):
    return near_rest(track, t, label, source)


REPOS_POSES = [
    (f"Repos{n}", {**{k2: v for k2, v in r.items() if k2 != "label"}, "track": "Repos", "t": 0, "label": r["label"],
                  "source": "original"})
    for n, r in REPOS.items()
]

# Shoot : diagonale de l'épaule gauche vers le bas droit (04-C, côté de la main tenue contre la lame). Le départ garde
# les mains basses et loin (balayage search_arme.py), seule la lame se dresse derrière l'épaule.
SHOOT = [
    ("Shoot_1", rest("Shoot", 0.0)),
    ("Shoot_2", k("Shoot", 0.033, "départ : mains basses et loin, lame dressée derrière l'épaule gauche (1 image)", "04-C",
                  H=pos(0.38, 0.76, 3.9), b=[0.25, 0.75, 0.45], f="gaze")),
    ("Shoot_3", k("Shoot", 0.067, "frappe : diagonale vers le bas droit", "04-C",
                  H=pos(0.45, 0.6, 3.3), b=[0.85, -0.45, -0.1], f=[0, 0, 1])),
    ("Shoot_4", k("Shoot", 0.133, "dépassement : sort en bas à droite", "04-C",
                  H=pos(0.7, 0.9, 3.0), b=[0.6, -0.75, -0.1], f=[0, 0, 1])),
    ("Shoot_5", k("Shoot", 0.33, "traîne : hors champ en bas à droite, pointe en retard", "04-C / 02-E",
                  H=pos(0.84, 1.15, 2.6), b=[0.9, -0.3, -0.35], f=[0, 0.3, 1])),
    ("Shoot_6", k("Shoot", 0.6, "relevé : la lame se dresse en revenant vers la gauche, lentement", "02-E / 04-A",
                  H=pos(0.74, 1.0, 3.3), b=[-0.35, 1, -0.3], f="gaze")),
    ("Shoot_7", near_rest("Shoot", 0.85, "tassement : sous le repos, puis repos à 1,0 s", "04-A", dH=(0, -0.18, 0), tilt=4)),
]

# Shoot2 : diagonale miroir, de l'épaule droite vers le bas gauche ; l'avant-bras tenu contre la lame traverse.
SHOOT2 = [
    ("Shoot2_1", rest("Shoot2", 0.0)),
    ("Shoot2_2", k("Shoot2", 0.033, "départ : mains basses et loin, lame dressée derrière l'épaule droite", "04-C (miroir)",
                   H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze")),
    ("Shoot2_3", k("Shoot2", 0.067, "frappe : diagonale vers le bas gauche", "04-C (miroir)",
                   H=pos(0.55, 0.6, 3.3), b=[-0.85, -0.45, -0.1], f=[0, 0, 1])),
    ("Shoot2_4", k("Shoot2", 0.133, "dépassement : sort en bas à gauche", "04-C (miroir)",
                   H=pos(0.3, 0.9, 3.0), b=[-0.6, -0.75, -0.1], f=[0, 0, 1])),
    ("Shoot2_5", k("Shoot2", 0.35, "traîne : hors champ en bas à gauche", "02-E",
                   H=pos(0.18, 1.15, 2.6), b=[-0.9, -0.3, -0.35], f=[0, 0.3, 1])),
    ("Shoot2_6", k("Shoot2", 0.62, "relevé : à plat, remonte lentement vers le repos", "02-E / 04-A",
                   H=pos(0.6, 1.0, 3.3), b=[-0.9, 0.3, -0.15], f="gaze")),
    ("Shoot2_7", near_rest("Shoot2", 0.9, "tassement : sous le repos, puis repos à 1,07 s", "04-A", dH=(0, -0.18, 0), tilt=4)),
]

# Stab : coup lourd (04-C puis 04-D), armé par-dessus l'épaule droite, mains basses et loin (balayage search_arme.py :
# seule zone où l'avant-bras qui traverse reste sous 0,15 sans coude à l'écran), lame dressée lisible ; frappe en grande
# diagonale vers le bas gauche ; récupération à plat qui se relève lentement (0,47 s) jusqu'au repos.
STAB = [
    ("Stab_1", rest("Stab", 0.0)),
    ("Stab_2", k("Stab", 0.1, "armé : mains basses et loin, lame dressée derrière l'épaule droite", "04-C (armé court)",
                 H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.45], f="gaze")),
    ("Stab_3", k("Stab", 0.25, "fin d'armé : la lame part plus loin derrière l'épaule", "04-C",
                 H=pos(0.62, 0.76, 3.9), b=[-0.25, 0.75, 0.7], f="gaze")),
    ("Stab_4", k("Stab", 0.3, "frappe : grand fendoir à travers l'écran", "04-C",
                 H=pos(0.52, 0.6, 3.4), b=[-0.85, -0.5, -0.15], f=[0.1, 0, 1])),
    ("Stab_5", k("Stab", 0.333, "impact : plonge en bas à gauche", "04-C",
                 H=pos(0.24, 0.92, 3.2), b=[-0.45, -0.85, -0.25], f=[0.1, -0.2, 1])),
    ("Stab_6", k("Stab", 0.45, "traîne : à plat en bas, l'œil au joueur", "04-D",
                 H=pos(0.62, 0.98, 3.2), b=[-1, -0.05, -0.2], f="gaze")),
    ("Stab_7", k("Stab", 0.92, "relevé : à plat, remonte lentement (0,47 s)", "04-D / 02-E",
                 H=pos(0.7, 0.94, 3.3), b=[-1, 0.2, -0.18], f="gaze")),
    ("Stab_8", near_rest("Stab", 1.08, "tassement : sous le repos, puis repos à 1,2 s", "04-A", dH=(0, -0.15, 0), tilt=3)),
]

EQUIP = [
    ("Equip_1", k("Equip", 0.0, "entrée : sous le bord droit, main droite seule", "03-F",
                  H=pos(0.85, 1.25, 2.9), b=[-0.15, 1, -0.35], f=[0, 0, 1], hide_Left=1)),
    ("Equip_2", k("Equip", 0.2, "montée : lame dressée à droite, main droite seule", "03-F",
                  H=pos(0.8, 0.86, 3.3), b=[-0.15, 1, -0.25], f="gaze", hide_Left=1)),
    ("Equip_3", near_rest("Equip", 0.42, "la gauche prend le manche, la lame se couche et tombe sous le repos", "03-F",
                          dH=(0, -0.3, 0), tilt=12)),
    ("Equip_4", near_rest("Equip", 0.6, "rebond : un peu au-dessus du repos", "réception (« Un geste original »)",
                          dH=(0, 0.06, 0), tilt=-2)),
    ("Equip_5", rest("Equip", 0.85, "tassement : repos", "réception")),
]

# Inspect : lame à plat vers la gauche, main droite au pommeau, main gauche qui lâche le manche pour tenir le milieu de
# la lame (avant-bras qui arrive par le bas). Toute la lame reste dans le cadre ; l'œil grossit de 4 à 6.
INSP = {"grip_Right": POMMEAU, "grip_Left": MID}
INSPECT = [
    ("Inspect_1", rest("Inspect", 0.0)),
    ("Inspect_2", k("Inspect", 0.7, "bascule : lame à plat, main gauche sur la lame", "04-D (mains écartées)",
                    H=pos(0.7, 0.81, 3.3), b=[-1, 0.0, -0.05], f=[0, 0, 1], gaze=[14, 8], **INSP)),
    ("Inspect_3", k("Inspect", 1.5, "l'œil regarde autour (pupille vers la droite)", "original",
                    H=pos(0.7, 0.8, 3.25), b=[-1, 0.02, -0.05], f=[0, 0, 1], gaze=[-16, -6], **INSP)),
    ("Inspect_4", k("Inspect", 2.3, "l'œil se fixe sur le joueur (murmure 1)", "original",
                    H=pos(0.7, 0.79, 3.3), b=[-1, 0.03, 0.08], f="gaze", gaze="camera", **INSP)),
    ("Inspect_5", k("Inspect", 3.2, "emprise : la lame se rapproche (murmure 2)", "original",
                    H=pos(0.74, 0.8, 2.75), b=[-1, 0.03, -0.04], f="gaze", gaze="camera", **INSP)),
    ("Inspect_6", k("Inspect", 4.0, "à-coup : encore plus près (murmure 3)", "original",
                    H=pos(0.76, 0.8, 2.45), b=[-1, 0.04, -0.04], f="gaze", gaze="camera", **INSP)),
    ("Inspect_7", near_rest("Inspect", 4.35, "sursaut : l'arme repart d'un coup sec vers le bas", "02-E (récupération)",
                            dH=(0, -0.6, -0.3), tilt=-8, gaze=[17, 0])),
    ("Inspect_8", rest("Inspect", 5.2)),
]

SPECS = REPOS_POSES + SHOOT + SHOOT2 + STAB + EQUIP + INSPECT
