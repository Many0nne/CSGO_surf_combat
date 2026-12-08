# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Poses clés du karambit (#695, étape 4) : pose du couteau depuis des points mesurés à l'écran, main par la prise du
viewmodel, bras droit par IK à deux os. Sans Blender : tout est calculé dans le repère caméra du jeu (= HumanoidRootPart
du viewmodel ; X droite, Y haut, -Z avant ; studs), au FOV du jeu (90° vertical, 16:9).

Usage : uv run assets/karambit_viewmodel/build_poses.py <rig.json> <frames.json> [--report]
  rig.json : sortie de dump_rig.luau (viewmodel Karambit) ; frames.json : poses pour tools/anim/studio_render.luau
  (RECENTER_HANDLE = false) : { "<piste>_<n>": { "<pièce>": [12 composantes CFrame, repère caméra] } }.

Une pose = anneau R et pointe T relevés sur la vidéo (coordonnées 0..1 du cadre 16:9, 0,0 = haut gauche),
profondeur de l'anneau (studs), côté où bombe le dos de la lame à l'écran (`bend` : +1 à gauche de R→T, -1 à droite),
roulis visé (`roll` : 0 = plat de la lame face à la caméra) et, pendant les tours autour de l'index, `hand` = pose dont
la main garde l'orientation (le couteau tourne autour de l'anneau, la main ne suit pas) ; `arm` = angle de la manche à
l'écran, du poing vers le coude (degrés, 0 = vers la droite, 90 = vers le bas), relevé sur la même image ; `near` =
pointe plus proche de la caméra que l'anneau (lame qui pend devant la manche, sinon l'avant-bras la cache).
"""

import json
import math
import sys

import numpy as np

ASPECT, K = 16 / 9, 1.0  # FOV vertical 90° : tan(45°) = 1
STUD_PER_INCH = 0.3125
# Points du karambit dans le repère de la Handle (centre des plaquettes ; X épaisseur, Y dos, -Z vers la lame), en studs.
RING = np.array([0.0, -0.2112, 0.5203])
TIP = np.array([0.0, -0.7253, -1.3875])
SPINE_MID = np.array([0.0, -0.0971, -1.1094])  # dos au milieu de la lame : donne le sens de la courbe à l'écran
EDGE_MID = np.array([0.0, -0.3313, -0.9469])  # tranchant au même endroit : largeur apparente de la lame
SPINE_TANGENT = np.array([0.0, -0.57, -0.63])  # direction du dos au milieu de la lame (repère de la Handle)
# Repos (réf. 5:33, image agrandie) : anneau, pointe, largeur de la lame au milieu de la courbe (18 px sur 640).
REST_RING, REST_TIP, REST_BLADE_WIDTH = (0.556, 0.751), (542 / 640, 251 / 360), 18.0
FIST_OFFSET = 0.3  # recul de la main (et de l'avant-bras) derrière la poignée, en studs
REST_FOREARM_SLOPE = 33.0  # pente de l'avant-bras au repos à l'écran (réf. 5:33 : 30-35° sur l'horizontale)


def cf_matrix(c):
	"""Cette méthode permet de convertir 12 composantes de CFrame en matrice 4x4."""
	x, y, z, a, b, cc, d, e, f, g, h, i = c
	return np.array([[a, b, cc, x], [d, e, f, y], [g, h, i, z], [0, 0, 0, 1]], dtype=float)


def cf_list(m):
	"""Cette méthode permet de convertir une matrice 4x4 (rotation orthonormalisée) en 12 composantes de CFrame."""
	u, _, vt = np.linalg.svd(m[:3, :3])
	r = u @ vt
	return [float(v) for v in (*m[:3, 3], *r.reshape(-1))]


def frame(rot, pos):
	"""Cette méthode permet d'assembler une matrice 4x4 depuis une rotation 3x3 et une position."""
	m = np.eye(4)
	m[:3, :3], m[:3, 3] = rot, pos
	return m


def point(m, p):
	"""Cette méthode permet d'appliquer une matrice 4x4 à un point."""
	return m[:3, :3] @ p + m[:3, 3]


def ray(uv):
	"""Cette méthode permet de donner le rayon caméra (profondeur 1) d'un point de l'écran."""
	return np.array([(2 * uv[0] - 1) * ASPECT * K, (1 - 2 * uv[1]) * K, -1.0])


def project(p):
	"""Cette méthode permet de projeter un point du repère caméra sur l'écran (coordonnées 0..1)."""
	d = -p[2]
	return np.array([0.5 + p[0] / d / (2 * ASPECT * K), 0.5 - p[1] / d / (2 * K)])


def unit(v):
	"""Cette méthode permet de normaliser un vecteur."""
	return v / np.linalg.norm(v)


def swing(a, b):
	"""Cette méthode permet de donner la plus petite rotation 3x3 qui amène la direction a sur la direction b."""
	a, b = unit(a), unit(b)
	v, c = np.cross(a, b), float(np.dot(a, b))
	if np.linalg.norm(v) < 1e-9:
		return np.eye(3)
	vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
	return np.eye(3) + vx + vx @ vx * (1 / (1 + c))


def knife_pose(R, T, depth, bend, roll, far=True):
	"""Cette méthode permet de retrouver le repère de la Handle depuis l'anneau et la pointe à l'écran : la profondeur de
	l'anneau est donnée, la longueur anneau-pointe fixe la perspective, `bend` et `roll` fixent la rotation autour de l'axe."""
	P = ray(R) * depth
	rt = ray(T)
	L = np.linalg.norm(TIP - RING)
	a, b, c = rt @ rt, -2 * rt @ P, P @ P - L * L
	disc = b * b - 4 * a * c
	s = (-b + (1 if far else -1) * math.sqrt(disc)) / (2 * a) if disc > 0 else -b / (2 * a)
	axis = unit(rt * s - P)
	to_cam = unit(-P)
	u0 = unit(to_cam - axis * (axis @ to_cam))
	u1 = np.cross(axis, u0)
	e1 = unit(TIP - RING)
	e2 = np.array([1.0, 0.0, 0.0])
	E = np.column_stack([e1, e2, np.cross(e1, e2)])
	best = None
	for half in (0.0, 180.0):
		th = math.radians(roll + half)
		xw = u0 * math.cos(th) + u1 * math.sin(th)
		F = np.column_stack([axis, xw, np.cross(axis, xw)])
		rot = F @ E.T
		m = frame(rot, P - rot @ RING)
		# côté du dos à l'écran : signe du produit vectoriel (R→T) x (R→milieu du dos)
		r2, t2, s2 = project(point(m, RING)), project(point(m, TIP)), project(point(m, SPINE_MID))
		side = np.sign((t2[0] - r2[0]) * (r2[1] - s2[1]) - (r2[1] - t2[1]) * (s2[0] - r2[0]))
		if side == bend or best is None:
			best = m
			if side == bend:
				break
	return best


def blade_width_px(m, width=640):
	"""Cette méthode permet de mesurer la largeur apparente de la lame au milieu de la courbe (pixels sur 640),
	perpendiculairement au dos à l'écran."""
	scale = np.array([width, width * 9 / 16])
	s = project(point(m, SPINE_MID)) * scale
	t = unit(project(point(m, SPINE_MID + SPINE_TANGENT * 0.05)) * scale - s)
	d = project(point(m, EDGE_MID)) * scale - s
	return float(abs(t[0] * d[1] - t[1] * d[0]))


class Rig:
	"""Cette classe permet de lire le rig du viewmodel et de résoudre le bras droit pour une main donnée."""

	def __init__(self, path):
		"""Cette méthode permet de charger les pièces et les Motor6D du rig (repère caméra)."""
		data = json.load(open(path, encoding="utf-8"))
		self.parts = {k: cf_matrix(v["cf"]) for k, v in data["parts"].items()}
		self.motors = {m["name"]: (m["p0"], m["p1"], cf_matrix(m["c0"]), cf_matrix(m["c1"])) for m in data["motors"]}
		_, _, c0s, self.c1_shoulder = self.motors["RightShoulder"]
		_, _, self.c0_elbow, self.c1_elbow = self.motors["RightElbow"]
		_, _, self.c0_wrist, self.c1_wrist = self.motors["RightWrist"]
		self.c1_handle = self.motors["Handle"][3]
		self.shoulder = (self.parts["FakeCamera"] @ c0s)[:3, 3]
		ua, la, hand = self.parts["RightUpperArm"], self.parts["RightLowerArm"], self.parts["RightHand"]
		self.elbow_rest = (ua @ self.c0_elbow)[:3, 3]
		self.wrist_rest = (hand @ self.c1_wrist)[:3, 3]
		self.l1 = np.linalg.norm(self.shoulder - self.elbow_rest)
		self.l2 = np.linalg.norm(self.elbow_rest - self.wrist_rest)
		self.la_in_hand = np.linalg.inv(hand) @ la
		self.ua_in_la = np.linalg.inv(la) @ ua
		self.pole_dir = None

	def hand_of(self, knife):
		"""Cette méthode permet de donner le repère de la main qui tient la Handle (Handle = main · C1⁻¹), reculée de
		FIST_OFFSET le long de l'avant-bras (+Y local de la main = vers le coude) : sans poing visible, la poignée doit
		sortir du bout de l'avant-bras, sinon il cache le couteau (le poing de la référence est au-delà de la manche)."""
		back = np.eye(4)
		back[1, 3] = FIST_OFFSET
		return knife @ self.c1_handle @ back

	def elbow_for(self, wrist, psi):
		"""Cette méthode permet de placer le coude sur son cercle (angle psi autour de l'axe épaule-poignet)."""
		d = wrist - self.shoulder
		dist = min(np.linalg.norm(d), (self.l1 + self.l2) * 0.985)
		n = unit(d)
		a = (self.l1**2 - self.l2**2 + dist * dist) / (2 * dist)
		h = math.sqrt(max(0.0, self.l1**2 - a * a))
		ref = unit(np.cross(n, np.array([0.0, 0.0, 1.0])))
		ref2 = np.cross(n, ref)
		return self.shoulder + n * a + (ref * math.cos(psi) + ref2 * math.sin(psi)) * h, self.shoulder + n * dist

	def forearm_slope(self, wrist, elbow):
		"""Cette méthode permet de mesurer l'angle de l'avant-bras à l'écran, du poignet vers le coude (degrés : 0 = vers la
		droite, 90 = vers le bas), sur la partie visible (devant la caméra) : la perspective donne le poids au plus proche."""
		f = 0.7
		while f > 0.1 and (wrist + (elbow - wrist) * f)[2] > -0.35:
			f -= 0.05
		w2, p2 = project(wrist) * [16, 9], project(wrist + (elbow - wrist) * f) * [16, 9]
		return math.degrees(math.atan2(p2[1] - w2[1], p2[0] - w2[0]))

	def solve(self, hand, arm_angle):
		"""Cette méthode permet de résoudre le bras droit pour une main donnée, coude placé pour que l'avant-bras parte à
		l'écran selon arm_angle (mesuré sur la référence) ; renvoie les pièces (repère caméra) et l'angle obtenu."""
		wrist = (hand @ self.c1_wrist)[:3, 3]

		def miss(a):
			e = self.elbow_for(wrist, math.radians(a))[0]
			return abs((self.forearm_slope(wrist, e) - arm_angle + 180) % 360 - 180)

		best = min(range(0, 360, 2), key=miss)
		elbow, wrist_reached = self.elbow_for(wrist, math.radians(best))
		la = hand @ self.la_in_hand
		e_l = self.c1_elbow[:3, 3]
		w_l = self.c0_wrist[:3, 3]
		rot = swing(la[:3, :3] @ (w_l - e_l), wrist_reached - elbow) @ la[:3, :3]
		la = frame(rot, elbow - rot @ e_l)
		ua = la @ self.ua_in_la
		s_l = self.c1_shoulder[:3, 3]
		e_u = self.c0_elbow[:3, 3]
		rot = swing(ua[:3, :3] @ (e_u - s_l), elbow - self.shoulder) @ ua[:3, :3]
		ua = frame(rot, self.shoulder - rot @ s_l)
		return {"RightUpperArm": ua, "RightLowerArm": la, "RightHand": hand}, self.forearm_slope(wrist, elbow)


# Poses relevées sur references/anim/csgo-couteaux-toutes-animations.mp4 (karambit, 5:21-5:38), à l'œil sur des
# planches tools/anim/grid.py image par image (1/30 s). t = temps depuis le début du geste (s). « rest » = pose de repos.
TRACKS = {
	"Equip": {  # 331,85 → 332,55 (0,70 s) : main haute, couteau pendant, un tour autour de l'index, retour au repos
		"start": 331.85,
		"poses": [
			("E1", 0.00, dict(near=True, arm=68, R=(0.86, 0.52), T=(0.80, 0.98), depth=1.8, bend=-1, roll=0)),
			("E2", 0.17, dict(arm=57, R=(0.77, 0.52), T=(0.59, 0.11), depth=1.8, bend=-1, roll=0, hand="E1")),
			("E3", 0.23, dict(near=True, arm=60, R=(0.83, 0.55), T=(0.68, 0.76), depth=1.8, bend=1, roll=0, hand="E1")),
			("E4", 0.27, dict(near=True, arm=60, R=(0.80, 0.58), T=(0.76, 0.97), depth=1.8, bend=-1, roll=0, hand="E1")),
			("E5", 0.45, dict(arm=49, R=(0.70, 0.62), T=(0.88, 0.62), depth=1.9, bend=1, roll=0)),
			("E6", 0.70, "rest"),
		],
	},
	"Shoot": {  # 333,03 → 333,90 (0,87 s) : saut à gauche du centre, balayage vers la droite, sortie en bas à droite
		"start": 333.03,
		"poses": [
			("S1", 0.00, "rest"),
			("S2", 0.04, dict(arm=71, R=(0.42, 0.66), T=(0.24, 0.53), depth=3.0, bend=1, roll=0)),
			("S3", 0.10, dict(arm=108, R=(0.72, 0.62), T=(0.52, 0.45), depth=3.0, bend=1, roll=0)),
			("S4", 0.14, dict(arm=40, R=(1.08, 0.95), T=(0.95, 0.82), depth=2.0, bend=1, roll=0)),
			("S5", 0.54, dict(arm=40, R=(0.80, 0.98), T=(0.95, 0.93), depth=2.2, bend=1, roll=0)),
			("S6", 0.70, dict(arm=35, R=(0.55, 0.80), T=(0.84, 0.72), depth=2.4, bend=1, roll=0)),
		],
	},
	"Shoot2": {  # 334,23 → 335,00 (0,77 s) : bras tendu depuis la droite, balayage vers la gauche, sortie en bas à gauche
		"start": 334.23,
		"poses": [
			("T1", 0.00, "rest"),
			("T2", 0.04, dict(near=True, arm=15, R=(0.56, 0.62), T=(0.71, 0.47), depth=2.8, bend=-1, roll=0)),
			("T3", 0.10, dict(near=True, arm=13, R=(0.41, 0.63), T=(0.47, 0.45), depth=2.8, bend=-1, roll=0)),
			("T4", 0.14, dict(arm=40, R=(0.12, 1.05), T=(0.20, 0.90), depth=2.0, bend=-1, roll=0)),
			("T5", 0.60, dict(arm=40, R=(0.52, 0.94), T=(0.72, 0.90), depth=2.2, bend=1, roll=0)),
			("T6", 0.67, dict(arm=30, R=(0.52, 0.90), T=(0.78, 0.84), depth=2.4, bend=1, roll=0)),
		],
	},
	"Stab": {  # 335,60 → 336,57 (0,97 s) : crochet montant, le poing sort par le haut, redescend par le haut à droite
		"start": 335.60,
		"poses": [
			("K1", 0.00, "rest"),
			("K2", 0.03, dict(arm=60, R=(0.72, 0.78), T=(0.70, 0.62), depth=1.9, bend=-1, roll=0)),
			("K3", 0.07, dict(arm=55, R=(0.66, 0.04), T=(0.55, 0.26), depth=1.9, bend=1, roll=0)),
			("K4", 0.40, dict(arm=60, R=(0.76, 0.05), T=(0.66, 0.14), depth=1.9, bend=1, roll=0)),
			("K5", 0.57, dict(arm=73, R=(0.76, 0.50), T=(0.80, 0.20), depth=1.9, bend=-1, roll=0)),
			("K6", 0.70, dict(arm=55, R=(0.73, 0.72), T=(0.67, 0.60), depth=1.9, bend=-1, roll=0)),
		],
	},
	"Inspect": {  # 321,88 → 329,57 (7,69 s) : creux, tour autour de l'index, présentation tenue 5,8 s, second tour, repos
		"start": 321.88,
		"poses": [
			("I1", 0.00, "rest"),
			("I2", 0.12, dict(arm=20, R=(0.58, 0.86), T=(0.70, 0.95), depth=1.7, bend=1, roll=0)),
			("I3", 0.24, dict(near=True, arm=49, R=(0.68, 0.66), T=(0.58, 0.95), depth=1.8, bend=-1, roll=0)),
			("I4", 0.40, dict(arm=53, R=(0.74, 0.55), T=(0.97, 0.19), depth=1.8, bend=1, roll=0, hand="I3")),
			("I5", 0.50, dict(arm=53, R=(0.74, 0.52), T=(0.93, 0.38), depth=1.8, bend=-1, roll=0, hand="I3")),
			("I6", 1.02, dict(arm=55, R=(0.66, 0.42), T=(0.48, 0.92), depth=1.7, bend=-1, roll=0)),
			("I7", 6.97, dict(near=True, arm=59, R=(0.77, 0.52), T=(0.69, 0.95), depth=1.8, bend=-1, roll=0)),
			("I8", 7.25, dict(arm=66, R=(0.75, 0.48), T=(0.64, 0.12), depth=1.8, bend=-1, roll=0, hand="I7")),
			("I9", 7.35, dict(near=True, arm=66, R=(0.80, 0.48), T=(0.72, 0.90), depth=1.8, bend=-1, roll=0, hand="I7")),
		],
	},
}


def rest_pose(rig):
	"""Cette méthode permet de donner le repos corrigé : anneau et pointe sur la référence 5:33, roulis choisi pour que la
	lame ait la largeur apparente de la référence (plat plus visible qu'à l'étape 3), même profondeur d'anneau."""
	knife = rig.parts["Handle"].copy()
	depth = -point(knife, RING)[2]
	old_bend = None
	r2, t2, s2 = project(point(knife, RING)), project(point(knife, TIP)), project(point(knife, SPINE_MID))
	old_bend = np.sign((t2[0] - r2[0]) * (r2[1] - s2[1]) - (r2[1] - t2[1]) * (s2[0] - r2[0]))
	candidates = [knife_pose(REST_RING, REST_TIP, depth, old_bend, roll) for roll in range(-80, 81, 2)]
	new = min(candidates, key=lambda m: abs(blade_width_px(m) - REST_BLADE_WIDTH))
	return knife, new


def main():
	"""Cette méthode permet de calculer toutes les poses clés et d'écrire le JSON de rendu (et un rapport)."""
	rig = Rig(sys.argv[1])
	old_rest, rest = rest_pose(rig)
	hand_rest = rig.hand_of(rest)
	slope_before = rig.forearm_slope((rig.parts["RightHand"] @ rig.c1_wrist)[:3, 3], rig.elbow_rest)
	report = [
		f"repos : avant-bras à {slope_before:.0f}° avant correction ; largeur lame {blade_width_px(old_rest):.1f} px -> {blade_width_px(rest):.1f} px (640 px)",
		f"repos : anneau {np.round(project(point(rest, RING)) * [640, 360], 1)} pointe {np.round(project(point(rest, TIP)) * [640, 360], 1)} (px sur 640x360)",
	]
	frames = {}
	hands = {}
	for track, spec in TRACKS.items():
		for pid, t, p in spec["poses"]:
			if p == "rest":
				knife, hand, arm = rest, hand_rest, REST_FOREARM_SLOPE
			else:
				arm = p["arm"]
				knife = knife_pose(p["R"], p["T"], p["depth"], p["bend"], p["roll"], far=not p.get("near", False))
				hand = rig.hand_of(knife)
				if "hand" in p:  # tour autour de l'index : la main garde l'orientation de la pose citée, l'anneau reste au doigt
					ref = hands[p["hand"]]
					ring_in_hand = (np.linalg.inv(ref) @ np.append(point(knife_pose_ref[p["hand"]], RING), 1))[:3]
					hand = frame(ref[:3, :3], point(knife, RING) - ref[:3, :3] @ ring_in_hand)
			hands[pid] = hand
			knife_pose_ref[pid] = knife
			parts, got = rig.solve(hand, arm)
			parts["Handle"] = knife
			frames[f"{track}_{pid}"] = {k: cf_list(v) for k, v in parts.items()}
			r2, t2 = project(point(knife, RING)), project(point(knife, TIP))
			report.append(
				f"{track} {pid} t={t:.2f} anneau=({r2[0]:.2f};{r2[1]:.2f}) pointe=({t2[0]:.2f};{t2[1]:.2f}) avant-bras {got:.0f}° (réf. {arm:.0f}°)"
			)
	json.dump(frames, open(sys.argv[2], "w", encoding="utf-8"), indent=1)
	index = {track: [(pid, spec["start"] + t) for pid, t, _ in spec["poses"]] for track, spec in TRACKS.items()}
	json.dump(index, open(sys.argv[2].replace(".json", "_index.json"), "w", encoding="utf-8"), indent=1)
	print("\n".join(report))


knife_pose_ref = {}
main()
