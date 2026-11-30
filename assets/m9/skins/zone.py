"""ZONE (#629, légendaire en réserve) : hommage à un film de 1979 sur une « Zone » interdite, sans rien en reprendre.
Illustration en linogravure quatre encres peinte par un modèle d'image sur le gabarit de la M9 (`gabarit.py`, source
`art/zone.png`, brief `art/zone.brief.md`) : le fond d'un ruisseau immobile vu d'en haut, un gros écrou rouillé au
talon (vu en 1P) où est nouée une bande de gaze blanche qui flotte vers la pointe, carreaux cassés, pièces, ressort,
algues vers la pointe, mousse près de la garde. Encres mates de papier, sombres éclaircis (métal sombre noir en jeu).

Marche au-dessus des exceptionnels : le manche est enroulé de bandes de gaze blanc cassé un peu salies, en hélice autour
de l'axe (une bande par tour, sans couture dessous) ; garde en acier rouillé, ocre de l'écrou de l'illustration,
rugueux ; pommeau en acier noirci satiné façon écrou, arêtes repolies.
"""

import numpy as np

import illustration
from common import fbm, smooth

DEFORM = False  # recalage rigide : 0,988 de recouvrement, rien à gagner à déformer (0,994, rendus identiques)
KEYLINE = np.array([0.09, 0.10, 0.06])  # vert-brun presque noir des tailles de l'illustration (cadre)
GAUZE = np.array([0.80, 0.76, 0.66])  # blanc cassé de la gaze, non métallique (un clair reste clair en jeu)
GRIME = np.array([0.52, 0.46, 0.34])  # salissure brun-vert de l'eau trouble
RUST = np.array([0.63, 0.38, 0.16])  # ocre rouille mesuré sur l'écrou de l'illustration
RUST_DARK = np.array([0.30, 0.15, 0.07])  # piqûres et croûtes de la rouille
BLACKENED = np.array([0.22, 0.22, 0.24])  # acier noirci : au moins ~0,2 sinon noir en jeu (cf. MUE, ORAGE)
STEEL_POLISHED = np.array([0.62, 0.62, 0.64])
PITCH = 0.11  # avance d'une bande de gaze par tour (unités le long de l'axe)
OVERLAP = 0.22  # part de la bande recouverte par la suivante : bord ombré, petit ressaut
WEAVE = 0.024  # pas de la trame de la gaze (unités, ~5 texels : plus serré, elle crénelle)


def blade(kn):
	"""Cette méthode permet d'imprimer la linogravure sur la lame : encres mates, sombres éclaircis, cadre de taille."""
	g, rgb, score = illustration.load(kn, illustration.source("zone"), deform=DEFORM)
	print(f"[zone] illustration recalée sur le gabarit, recouvrement {score:.3f}")
	col = illustration.sample(kn, g, rgb)
	illustration.print_blade(kn, col, rough=0.78, frame=0.012, frame_col=KEYLINE, dark_gain=1.5)
	kn.edge(0.1)


def grip(kn):
	"""Cette méthode permet d'enrouler le manche de gaze : une bande par tour en hélice (phase = t / pas + angle / 2π,
	continue sous le manche), bord recouvert ombré, trame fine et salissures de l'eau trouble."""
	m, z = kn.m, kn.grip
	f = (m.pos - kn.k.c) @ kn.k.flat
	ang = np.arctan2(f, kn.h)
	phase = kn.t / PITCH + ang / (2 * np.pi)
	p = phase - np.floor(phase)  # 0 : bord recouvert par la bande suivante, 1 : bord libre de la bande
	under = smooth(OVERLAP, 0.0, p)  # ombre sous le bord de la bande suivante
	seam = smooth(0.035, 0.0, np.minimum(p, 1 - p))  # fente sombre entre deux tours
	# trame : fils le long de la bande (angle) et en travers (phase), en profil cosinus doux
	# nombres entiers de fils sur un tour (rayon moyen ~0,15) et dans la largeur d'une bande : pas de couture
	n_around = np.round(2 * np.pi * 0.15 / WEAVE)
	n_across = np.round(PITCH / WEAVE)
	warp = 0.5 + 0.5 * np.cos(ang * n_around)
	weft = 0.5 + 0.5 * np.cos(2 * np.pi * p * n_across)
	weave = (warp * weft) ** 0.5
	dirt = m.field(lambda q: fbm(q * 9, 3, 629)) * 0.5 + 0.5
	stain = smooth(0.45, 0.8, dirt) * 0.55 + 0.35 * under
	col = GAUZE * (0.95 + 0.05 * weave)[..., None]  # trame à peine marquée : plus forte, elle fait papier quadrillé
	col = col * (1 - stain[..., None]) + GRIME * stain[..., None]
	col = col * (1 - 0.5 * under - 0.6 * seam)[..., None]
	m.normal[z] = (0.0, 0.0, 1.0)  # efface le quadrillage d'origine, l'enroulement le remplace
	kn.paint(z, col, 0.9, 0.0, detail=0.0, ao=0.5)
	# relief : chaque bande bombée, plus haute vers son bord libre (elle chevauche la précédente), trame en grain
	kn.height = kn.height + z * (0.45 * np.sqrt(p) - 0.3 * seam + 0.04 * (weave - 0.5))


def guard(kn):
	"""Cette méthode permet de rouiller la garde : ocre de l'illustration, croûtes sombres, rugueuse et non brillante."""
	m, z = kn.m, kn.guard
	n = m.field(lambda q: fbm(q * 14, 4, 31)) * 0.5 + 0.5
	pit = smooth(0.58, 0.72, m.field(lambda q: fbm(q * 40, 2, 77)) * 0.5 + 0.5)
	col = RUST * (0.8 + 0.35 * n)[..., None]
	kn.paint(z, col, 0.88, 0.0, detail=0.4, ao=0.5)
	kn.paint(z * pit, RUST_DARK, 0.95, 0.0, detail=0.2)
	kn.height = kn.height + z * (0.25 * n - 0.3 * pit)


def pommel(kn):
	"""Cette méthode permet de noircir le pommeau façon écrou : acier sombre satiné, arêtes repolies plus claires."""
	m, z = kn.m, kn.pommel
	worn = smooth(0.25, 0.75, m.edges)
	kn.paint(z, BLACKENED, 0.38, 1.0, detail=0.4, ao=0.4)
	kn.paint(z * worn, STEEL_POLISHED, 0.25, 1.0, detail=0.3)


def paint(kn):
	"""Cette méthode permet de peindre ZONE : linogravure sur la lame, gaze au manche, garde rouillée, pommeau noirci."""
	blade(kn)
	grip(kn)
	guard(kn)
	pommel(kn)
