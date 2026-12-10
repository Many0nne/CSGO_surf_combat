# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Poses clés du karambit (#695, étape 4) : pose du couteau depuis des points mesurés à l'écran, main par la prise du
viewmodel, bras droit par IK à deux os. Sans Blender : tout est calculé dans le repère caméra du jeu (= HumanoidRootPart
du viewmodel ; X droite, Y haut, -Z avant ; studs), au FOV du jeu (90° vertical, 16:9).

Usage : uv run assets/karambit_viewmodel/build_poses.py <rig.json> <frames.json> KaBar=<rig_KaBar.json> [M9Bayonet=<rig.json>]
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
# Karambit agrandi dans le viewmodel seulement (décision #695, étape 5) : la 3e personne garde la taille réelle.
KNIFE_SCALE = 1.3
RING = np.array([0.0, -0.2112, 0.5203]) * KNIFE_SCALE
TIP = np.array([0.0, -0.7253, -1.3875]) * KNIFE_SCALE
SPINE_MID = np.array([0.0, -0.0971, -1.1094]) * KNIFE_SCALE  # dos au milieu de la lame : sens de la courbe à l'écran
EDGE_MID = np.array([0.0, -0.3313, -0.9469]) * KNIFE_SCALE  # tranchant au même endroit : largeur apparente de la lame
SPINE_TANGENT = np.array([0.0, -0.57, -0.63])  # direction du dos au milieu de la lame (repère de la Handle)
# Repos (réf. 5:33, image agrandie) : anneau, pointe, largeur de la lame au milieu de la courbe (18 px sur 640).
REST_RING, REST_TIP, REST_BLADE_WIDTH = (0.556, 0.751), (542 / 640, 251 / 360), 18.0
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


# --- Bras fins (tools/anim/ThinArms.luau, docs/animations.md « Bras fins ») -----------------------------------------
ARM_WIDTH, ARM_ROUND = 0.85, 0.08
UPPER_LEN, HAND_SIZE = 1.5, 0.2
# Avant-bras allongé pour le karambit (ThinArms : 2,9) : poing reculé dans la profondeur (largeur ≤ Ka-Bar) et avant-bras
# qui atteint quand même le bord de l'écran ; section inchangée (même style), seule la longueur de la pièce change.
LOWER_LEN = 4.2
MAX_REACH, MIN_REACH, NEAR = 0.9, 0.35, 0.1
ELBOW_BENDS = (60, 40, 80, 100)  # plis du coude essayés (degrés) : à 60°, allonge ≈ 0,88 ; ThinArms.check borne l'allonge
GRIP_POINT = np.array([0.0, -0.15, 0.0]) * KNIFE_SCALE  # contact de la main sous la poignée (côté ventre), repère de la Handle
WIDTH_TOLERANCE = 1.10  # largeur apparente de l'avant-bras ≤ celle du Ka-Bar au repos × 1,10
MIN_RUN = 1.5  # partie visible de l'avant-bras ≥ 1,5 fois sa largeur, du bord de l'écran au poing
MIN_EXIT_DEPTH = 1.0  # l'avant-bras quitte l'écran par un bord, pas contre la caméra


def visible(p):
	"""Cette méthode permet de dire si un point du repère caméra est devant la caméra et dans l'image 16:9."""
	if -p[2] < NEAR:
		return False
	u, v = project(p)
	return 0 <= u <= 1 and 0 <= v <= 1


def frame_of(center, toward_body, bend_axis):
	"""Cette méthode permet de construire le repère d'un segment de bras (Y vers le corps, X = axe du pli), comme ThinArms."""
	y = unit(toward_body)
	x = unit(bend_axis - y * (bend_axis @ y))
	return frame(np.column_stack([x, y, np.cross(x, y)]), center)


def arm_from_joints(shoulder, elbow, wrist):
	"""Cette méthode permet de construire les pièces du bras droit (bras, avant-bras, main) depuis ses articulations,
	comme ThinArms.fromJoints : chaque segment déborde d'une demi-section au-delà du coude."""
	bend = np.cross(elbow - shoulder, wrist - elbow)
	if np.linalg.norm(bend) < 1e-6:
		bend = np.cross(np.array([0.7, -1, 0.3]), wrist - shoulder)
	up_dir, low_dir = unit(shoulder - elbow), unit(elbow - wrist)
	upper_bottom = elbow - up_dir * ARM_WIDTH / 2
	lower_top = elbow + low_dir * ARM_WIDTH / 2
	return {
		"shoulder": shoulder,
		"elbow": elbow,
		"wrist": wrist,
		"reach": np.linalg.norm(wrist - shoulder) / (UPPER_LEN + LOWER_LEN),
		"RightUpperArm": frame_of((shoulder + upper_bottom) / 2, up_dir, bend),
		"RightLowerArm": frame_of((wrist + lower_top) / 2, low_dir, bend),
		"RightHand": frame_of(wrist - low_dir * HAND_SIZE / 2, low_dir, bend),
	}


def box_on_screen(m, hx, hy, hz):
	"""Cette méthode permet de dire si une boîte (repère, demi-tailles) a un point à l'écran (arêtes échantillonnées)."""
	corners = [point(m, np.array([sx * hx, sy * hy, sz * hz])) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
	for i in range(8):
		for j in range(i + 1, 8):
			if bin(i ^ j).count("1") == 1:
				for k in range(13):
					if visible(corners[i] + (corners[j] - corners[i]) * k / 12):
						return True
	return False


def camera_distance(a, b):
	"""Cette méthode permet de mesurer la plus petite distance entre la caméra et un segment."""
	ab = b - a
	t = min(1.0, max(0.0, -(a @ ab) / max(ab @ ab, 1e-9)))
	return float(np.linalg.norm(a + ab * t))


def arm_defects(arm):
	"""Cette méthode permet de vérifier une pose de bras comme ThinArms.check (allonge, coude et bras hors de l'écran,
	bras loin de la caméra) ; renvoie la liste des défauts."""
	out = []
	if arm["reach"] > MAX_REACH:
		out.append(f"bras tendu ({arm['reach']:.2f})")
	if arm["reach"] < MIN_REACH:
		out.append(f"bras replié ({arm['reach']:.2f})")
	half = ARM_WIDTH / 2
	up_len = np.linalg.norm(arm["shoulder"] - (arm["elbow"] - unit(arm["shoulder"] - arm["elbow"]) * half))
	if box_on_screen(arm["RightUpperArm"], half, up_len / 2, half):
		out.append("bras visible")
	cap = arm["RightLowerArm"].copy()
	cap[:3, 3] = arm["elbow"]
	if box_on_screen(cap, half, half, half):
		out.append("coude visible")
	clearance = min(camera_distance(arm["wrist"], arm["elbow"]), camera_distance(arm["elbow"], arm["shoulder"]))
	if clearance < half * math.sqrt(2) + NEAR:
		out.append(f"bras contre la caméra ({clearance:.2f})")
	return out


def forearm_metrics(arm):
	"""Cette méthode permet de mesurer l'avant-bras comme ThinArms.apparentWidth : largeur apparente (fraction de la largeur
	d'écran) au milieu de sa partie visible, longueur visible (même unité), profondeur où il quitte l'écran, angle à l'écran
	(degrés, 0 = droite, 90 = bas, du poing vers le coude) ; None si le poignet n'est pas à l'écran."""
	w, e = arm["wrist"], arm["elbow"]
	if not visible(w):
		return None
	last = 0.0
	for i in range(201):
		if not visible(w + (e - w) * i / 200):
			break
		last = i / 200
	mid = w + (e - w) * last / 2
	exit_p = w + (e - w) * last
	lo_frame = arm["RightLowerArm"][:3, :3]
	px = lambda p: project(p) * np.array([1280, 720])  # noqa: E731
	axis = unit(px(mid + lo_frame[:, 1] * 0.01) - px(mid))
	normal = np.array([-axis[1], axis[0]])
	inner = ARM_WIDTH / 2 - ARM_ROUND
	vals = []
	for sx in (-1, 1):
		for sz in (-1, 1):
			for k in range(9):
				a = k / 8 * math.pi / 2
				off = lo_frame[:, 0] * sx * (inner + ARM_ROUND * math.cos(a)) + lo_frame[:, 2] * sz * (inner + ARM_ROUND * math.sin(a))
				vals.append(px(mid + off) @ normal)
	width = (max(vals) - min(vals)) / 1280
	run = np.linalg.norm(px(exit_p) - px(w)) / 1280
	d = px(exit_p) - px(w)
	angle = math.degrees(math.atan2(d[1], d[0]))
	return {"width": width, "run": run, "exit_depth": -exit_p[2], "angle": angle, "wrist_dist": float(np.linalg.norm(w)), "last": last}


def thin_arm_for(hand_point, arm_angle, width_max):
	"""Cette méthode permet de poser le bras fin pour une main donnée : l'avant-bras part à l'écran selon arm_angle, sort par
	un bord, assez long et pas plus large que width_max ; l'épaule suit, hors de l'écran (plis du coude ELBOW_BENDS).
	Renvoie (bras, mesures) du meilleur candidat valide, ou (None, raison)."""
	u0, v0 = project(hand_point)
	th = math.radians(arm_angle)
	sdir = np.array([math.cos(th) / ASPECT, math.sin(th)])  # direction écran (fractions u, v), aspect pris en compte
	best, why, fallback = None, "aucun coude à l'écran hors cadre", None
	wrist = None
	for ls in np.arange(0.15, 2.5, 0.05):
		pe = np.array([u0, v0]) + unit(sdir) * ls
		r = ray(pe)
		for sign in (-1, 1):
			# point du rayon r à distance LOWER_LEN du poignet (poignet ≈ main décalée d'une demi-main)
			w = hand_point
			a, b, c = r @ r, -2 * r @ w, w @ w - LOWER_LEN**2
			disc = b * b - 4 * a * c
			if disc <= 0:
				continue
			s = (-b + sign * math.sqrt(disc)) / (2 * a)
			if s <= NEAR:
				continue
			elbow = r * s
			low_dir = unit(elbow - w)
			wrist = hand_point + low_dir * HAND_SIZE / 2
			arm = arm_from_joints(elbow + unit(low_dir + np.array([0.0, -0.5, 0.0])) * UPPER_LEN, elbow, wrist)
			m = forearm_metrics(arm)
			if m is None:  # poing hors de l'écran (sortie de cadre) : seul compte un bras qui ne traverse pas l'image
				pen = len(arm_defects(arm))
				if fallback is None or pen < fallback[0]:
					fallback = (pen, arm, {"width": 0.0, "run": 0.0, "exit_depth": 0.0, "angle": arm_angle, "wrist_dist": float(np.linalg.norm(wrist)), "last": 0.0, "hors_cadre": True})
				continue
			near_edge = project(hand_point)[1] > 0.9  # poing au ras du bord bas : la longueur visible ne peut pas compter
			run_ok = near_edge or m["run"] >= MIN_RUN * m["width"]
			if not (m["width"] <= width_max and run_ok and m["last"] < 1 and m["exit_depth"] >= MIN_EXIT_DEPTH):
				why = f"largeur {m['width']:.3f} / longueur {m['run']:.3f} / sortie à {m['exit_depth']:.2f}"
				pen = max(0.0, m["width"] - width_max) * 20 + (0 if run_ok else max(0.0, MIN_RUN * m["width"] - m["run"]) * 10)
				pen += (1 if m["last"] >= 1 else 0) + (1 if m["exit_depth"] < MIN_EXIT_DEPTH else 0) + len(arm_defects(arm))
				if fallback is None or pen < fallback[0]:
					fallback = (pen, arm, m)
				continue
			if best is not None and -m["width"] <= best[0]:
				continue
			for bend_deg, pole_turn in ((b, t) for b in ELBOW_BENDS for t in range(0, 360, 30)):
				# épaule : on continue au-delà du coude, plié de bend_deg vers un côté tourné autour de l'avant-bras
				ref = unit(np.cross(low_dir, np.array([0.0, 0.0, 1.0])))
				ref2 = np.cross(low_dir, ref)
				t, bend = math.radians(pole_turn), math.radians(bend_deg)
				side = ref * math.cos(t) + ref2 * math.sin(t)
				v = unit(low_dir * math.cos(bend) + side * math.sin(bend))
				arm = arm_from_joints(elbow + v * UPPER_LEN, elbow, wrist)
				defects = arm_defects(arm)
				if defects:
					why = ", ".join(defects)
					continue
				m = forearm_metrics(arm)
				if m["width"] <= width_max:
					best = (-m["width"], arm, m)  # le plus fin : avant-bras qui « file » dans la profondeur
					break
	if best:
		return best[1], best[2], True
	return (fallback[1], fallback[2], False) if fallback else (None, why, False)


BLADE_SAMPLES = [np.array(v) * KNIFE_SCALE for v in ((0.0, -0.15, -0.55), (0.0, -0.0971, -1.1094), (0.0, -0.3313, -0.9469), (0.0, -0.45, -1.25), (0.0, -0.7253, -1.3875))]


def hull(pts):
	"""Cette méthode permet de calculer l'enveloppe convexe (sens trigonométrique) d'un nuage de points 2D."""
	pts = sorted(map(tuple, pts))
	if len(pts) < 3:
		return pts

	def cross(o, a, b):
		return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

	lower, upper = [], []
	for q in pts:
		while len(lower) >= 2 and cross(lower[-2], lower[-1], q) <= 0:
			lower.pop()
		lower.append(q)
	for q in reversed(pts):
		while len(upper) >= 2 and cross(upper[-2], upper[-1], q) <= 0:
			upper.pop()
		upper.append(q)
	return lower[:-1] + upper[:-1]


def occlusion(knife, lower_arm, lower_len):
	"""Cette méthode permet d'estimer la part de la lame cachée par l'avant-bras (points de la lame dont la projection tombe
	dans la silhouette de l'avant-bras et qui sont plus loin que lui) lorsqu'on contrôle une pose ou une image."""
	half = ARM_WIDTH / 2
	corners = []
	for sx in (-1, 1):
		for sy in (-1, 1):
			for sz in (-1, 1):
				c = point(lower_arm, np.array([sx * half, sy * lower_len / 2, sz * half]))
				if -c[2] > NEAR:
					corners.append(c)
	if len(corners) < 3:
		return 0.0
	poly = hull([project(c) * [16, 9] for c in corners])
	depth = float(np.mean([-c[2] for c in corners]))
	near_depth = min(-c[2] for c in corners)
	hidden = 0
	for b in BLADE_SAMPLES:
		w = point(knife, b)
		q = project(w) * [16, 9]
		inside = all((poly[(i + 1) % len(poly)][0] - poly[i][0]) * (q[1] - poly[i][1]) - (poly[(i + 1) % len(poly)][1] - poly[i][1]) * (q[0] - poly[i][0]) >= 0 for i in range(len(poly)))
		if inside and -w[2] > min(depth, near_depth + 0.3):
			hidden += 1
	return hidden / len(BLADE_SAMPLES)


def rig_arm_metrics(rig_path):
	"""Cette méthode permet de mesurer l'avant-bras droit d'un viewmodel au repos (rig.json de dump_rig.luau)."""
	data = json.load(open(rig_path, encoding="utf-8"))
	parts = {k: cf_matrix(v["cf"]) for k, v in data["parts"].items()}
	motors = {m["name"]: m for m in data["motors"]}
	sh = (parts["FakeCamera"] @ cf_matrix(motors["RightShoulder"]["c0"]))[:3, 3]
	el = (parts["RightUpperArm"] @ cf_matrix(motors["RightElbow"]["c0"]))[:3, 3]
	wr = (parts["RightLowerArm"] @ cf_matrix(motors["RightWrist"]["c0"]))[:3, 3]
	arm = {"shoulder": sh, "elbow": el, "wrist": wr, "RightLowerArm": parts["RightLowerArm"]}
	return forearm_metrics(arm)


# Poses relevées sur references/anim/csgo-couteaux-toutes-animations.mp4 (karambit, 5:21-5:38), à l'œil sur des
# planches tools/anim/grid.py image par image (1/30 s). t = temps depuis le début du geste (s). « rest » = pose de repos.
TRACKS = {
	"Equip": {  # 331,85 → 332,55 (0,70 s) : main haute, couteau pendant, un tour autour de l'index, retour au repos
		"start": 331.85,
		"poses": [
			("E1", 0.00, dict(near=True, arm=68, R=(0.86, 0.52), T=(0.80, 0.98), depth=1.8, bend=-1, roll=0)),
			("E2", 0.17, dict(arm=57, R=(0.77, 0.52), T=(0.59, 0.11), depth=1.8, bend=-1, roll=0, hand="E1")),
			("E3", 0.23, dict(clear=True, near=True, arm=60, R=(0.83, 0.55), T=(0.68, 0.76), depth=1.8, bend=1, roll=0, hand="E1")),
			("E4", 0.27, dict(clear=True, near=True, arm=60, R=(0.80, 0.58), T=(0.76, 0.97), depth=1.8, bend=-1, roll=0, hand="E1")),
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
			# 333,16 : encore dans le cadre, au bord droit (relevé image par image, la sortie est à 333,17-333,20)
			("S3b", 0.13, dict(arm=100, R=(0.90, 0.62), T=(0.74, 0.44), depth=3.0, bend=1, roll=0)),
			("S4", 0.16, dict(arm=40, R=(1.08, 0.95), T=(0.95, 0.82), depth=2.0, bend=1, roll=0)),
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


def solve_all(rig, refs):
	"""Cette méthode permet de résoudre toutes les poses clés (couteau, bras fin contraint) ; renvoie les poses
	{id: (couteau, bras, mesures)}, le JSON de rendu, le repos et le tableau des mesures."""
	width_max = refs["KaBar"]["width"] * WIDTH_TOLERANCE
	report = ["| pose | couteau anneau→pointe (larg. écran) | largeur avant-bras (larg. écran / haut. écran) | longueur visible / largeur | angle (réf.) | poignet → caméra | profondeur anneau | écart pointe |", "|---|---|---|---|---|---|---|---|"]
	for name, m in refs.items():
		report.append(f"| {name} repos | | {m['width']:.3f} / {m['width'] * 16 / 9:.3f} | {m['run'] / m['width']:.1f} | {m['angle']:.0f}° | {m['wrist_dist']:.2f} | | |")
	old_rest, rest = rest_pose(rig)
	m3 = forearm_metrics({"shoulder": rig.shoulder, "elbow": rig.elbow_rest, "wrist": rig.wrist_rest, "RightLowerArm": rig.parts["RightLowerArm"]})
	report.append(f"| Karambit repos étape 3 | | {m3['width']:.3f} / {m3['width'] * 16 / 9:.3f} | {m3['run'] / m3['width']:.1f} | {m3['angle']:.0f}° | {m3['wrist_dist']:.2f} | | |")
	frames, chosen, solved = {}, {}, {}
	for track, spec in TRACKS.items():
		for pid, t, p in spec["poses"]:
			if p == "rest":
				p = dict(R=REST_RING, T=REST_TIP, depth=-point(rest, RING)[2], bend=None, roll=None, arm=REST_FOREARM_SLOPE)
			depth0 = chosen[p["hand"]][1] if "hand" in p else p["depth"]
			result, fallback = None, None
			for k in range(0, 60):
				depth = depth0 + 0.1 * k
				if p["bend"] is None:
					knife = rest.copy()
					knife[:3, 3] = ray(REST_RING) * depth - knife[:3, :3] @ RING if k else rest[:3, 3]
				else:
					knife = knife_pose(p["R"], p["T"], depth, p["bend"], p["roll"], far=not p.get("near", False))
				if "hand" in p:  # tour autour de l'index : l'anneau reste au doigt, la main accompagne à moitié la rotation
					ref_knife = chosen[p["hand"]][0]
					off_ref = point(ref_knife, GRIP_POINT) - point(ref_knife, RING)
					off_new = point(knife, GRIP_POINT) - point(knife, RING)
					half = off_ref + off_new
					off = unit(half) * np.linalg.norm(off_ref) if np.linalg.norm(half) > 1e-6 else off_ref
					hand_point = point(knife, RING) + off
				else:
					hand_point = point(knife, GRIP_POINT)
				if p.get("clear"):  # lame qui doit rester visible : angle de manche choisi à ±25° du relevé, avant-bras qui la cache le moins
					best_c = None
					for da in (0, -5, 5, -10, 10, -15, 15, -20, 20, -25, 25):
						a2, m2, v2 = thin_arm_for(hand_point, p["arm"] + da, width_max)
						if v2:
							occ = occlusion(knife, a2["RightLowerArm"], LOWER_LEN + ARM_WIDTH / 2)
							if best_c is None or occ < best_c[0] - 1e-6:
								best_c = (occ, a2, m2)
							if occ == 0:
								break
					arm, m, valid = (best_c[1], best_c[2], True) if best_c else (None, "aucun bras", False)
				else:
					arm, m, valid = thin_arm_for(hand_point, p["arm"], width_max)
				if valid:
					result = (knife, depth, arm, m)
					break
				if arm is not None and (fallback is None or m.get("width", 0) < fallback[3].get("width", 9)):
					fallback = (knife, depth, arm, m)
			note = ""
			if result is None:
				if fallback is None:
					report.append(f"| {track} {pid} | — | — | — | — | — | — | aucune pose de bras ({m}) |")
					continue
				result = fallback
				note = " · hors cadre" if fallback[3].get("hors_cadre") else " · **contraintes non tenues**"
				if not fallback[3].get("hors_cadre"):
					# bras qui traverse l'écran sur la référence (poing tout en haut, bras horizontal) : on garde la profondeur
					# relevée et seule la largeur dépasse ; la pose est signalée
					knife = knife_pose(p["R"], p["T"], depth0, p["bend"], p["roll"], far=not p.get("near", False))
					arm, m, valid = thin_arm_for(point(knife, GRIP_POINT), p["arm"], 1.0)
					if arm is not None:
						result = (knife, depth0, arm, m)
						note = f" · **largeur au-delà du Ka-Bar ({m['width'] / width_max * WIDTH_TOLERANCE:.2f}×)**" if valid else note
			knife, depth, arm, m = result
			chosen[pid] = (knife, depth)
			solved[f"{track}_{pid}"] = (knife, arm, m)
			parts = {k: arm[k] for k in ("RightUpperArm", "RightLowerArm", "RightHand")}
			parts["Handle"] = knife
			frames[f"{track}_{pid}"] = {k: cf_list(v) for k, v in parts.items()}
			tip_err = np.linalg.norm((project(point(knife, TIP)) - np.array(p["T"])) * [800, 450])
			knife_len = np.linalg.norm((project(point(knife, TIP)) - project(point(knife, RING))) * [1, 9 / 16])
			occ = occlusion(knife, arm["RightLowerArm"], LOWER_LEN + ARM_WIDTH / 2)
			report.append(
				f"| {track} {pid} | {knife_len:.3f} (lame cachée {occ:.0%}) | {m['width']:.3f} / {m['width'] * 16 / 9:.3f} | {m['run'] / max(m['width'], 1e-6):.1f} | {m['angle']:.0f}° ({p['arm']:.0f}°) | {m['wrist_dist']:.2f} | {depth:.1f} | {tip_err:.0f} px / 800{note} |"
			)
	report.insert(0, f"largeur max autorisée : {width_max:.3f} (Ka-Bar au repos × {WIDTH_TOLERANCE})")
	return solved, frames, rest, report


def main():
	"""Cette méthode permet de calculer toutes les poses clés avec des bras fins conformes au Ka-Bar, d'écrire le JSON de
	rendu et d'afficher le tableau des mesures (avant-bras, poignet, écart de la pointe, longueur du couteau à l'écran)."""
	rig = Rig(sys.argv[1])
	refs = {name: rig_arm_metrics(path) for name, path in (a.split("=", 1) for a in sys.argv[3:])}
	_, frames, _, report = solve_all(rig, refs)
	json.dump(frames, open(sys.argv[2], "w", encoding="utf-8"), indent=1)
	index = {track: [(pid, spec["start"] + t) for pid, t, _ in spec["poses"]] for track, spec in TRACKS.items()}
	json.dump(index, open(sys.argv[2].replace(".json", "_index.json"), "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	print("\n".join(report))


if __name__ == "__main__":
	main()
