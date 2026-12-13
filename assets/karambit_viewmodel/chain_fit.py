# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Pistes du karambit par chaîne rigide et courbes continues (#695, S1) : avant-bras → poignet → poing → couteau.

  uv run assets/karambit_viewmodel/chain_fit.py fit <Piste> <rig.json> <knife_points.json> <sortie.json>
  uv run assets/karambit_viewmodel/chain_fit.py overlay <Piste> <sortie.json> <dossier_ref> <planche.jpg> [images...]
  uv run assets/karambit_viewmodel/chain_fit.py report <Piste> <sortie.json> <livrables>
  uv run assets/karambit_viewmodel/chain_fit.py compose <Piste> <sortie.json> <dossier_ref> <captures_redressées> <livrables>
  (overlay, report, compose : variables d'environnement RIG et KNIFE_POINTS)

Relevés : chain/<Piste>.json (images de la réf. à 30 i/s : anneau R, pointe T, pied de la lame B, angle de la manche ;
`off` = main hors champ ; `below`/`left`… = point hors champ de ce côté ; `notes` = face visible, sens du crochet, côté de
l'anneau, lus à l'œil sur les images agrandies ; `knots` = images qui portent une clé ; `free` = instants où la réf.
elle-même casse la vitesse, départ du coup).

Le couteau est fixe dans le poing (prise du repos du rig). Une pose = 8 scalaires : position du poignet (bout de
l'avant-bras), direction de l'avant-bras (2), pro/supination (roulis autour de l'avant-bras), flexion et déviation du
poignet. Chaque scalaire est une courbe cubique monotone du temps (PCHIP, vitesse nulle aux deux bouts, repos du rig à la première et à
la dernière image) ; les poses par image sont échantillonnées sur ces courbes. Toutes les clés d'une piste sont ajustées
ensemble : relevés de la réf., régularité (accélération linéaire et angulaire), limites du poignet, hors-champ.
"""

import importlib.util
import json
import math
import os
import subprocess
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("poses_fist", os.path.join(HERE, "poses_fist.py"))
pf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pf)
bp = pf.bp

W, H = 1280, 720
FPS = 30
FIST_SIZE = (0.9, 1.0, 1.0)  # poing provisoire (épaisseur, dos → ventre, long du manche), studs : le gant de la réf.
WIDTH_CAP = 0.15  # largeur apparente maximale de l'avant-bras (fraction de l'écran) : repos 0,138
FLEX_MAX, DEV_MAX = 70.0, 30.0  # limites du poignet (degrés)
ROLL_RANGE = (-5.0, 190.0)  # supination depuis le repos (paume vers le bas, 0) jusqu'à paume vers le haut (180) ; garde-fou
W_POINT = {"R": 4.0, "T": 4.0, "B": 2.0, "G": 4.0}  # poids des relevés (unité : 1/16 de la largeur d'écran, soit 80 px sur 1280)
W_ARM = 3.0  # angle de la manche (radians)
W_ACC_POS, W_ACC_DEPTH, W_ACC_ROT = 1.2, 4.0, 2.5  # régularité (par image²) : poignet, profondeur, rotation du couteau
W_ACC_PARAM = np.array([5.0, 5.0, 2.0, 2.0, 2.0])  # idem sur les courbes : bascule de l'avant-bras (rad), roulis, flexion, déviation (/60°)
W_OFF, W_LIMIT, W_NEUTRAL = 25.0, 0.2, 0.04
W_FACE = 3.0  # face visible de la lame (cosinus)
W_DEPTH = 0.6
BOUND = np.array([25.0, 25.0, 25.0, 2.6, 2.6, 4.5, 2.0, 1.0])  # bornes des clés : studs (l'arc hors champ du Shoot va à 10 studs sur le côté), radians, puis angles / 60°
W_RT, W_DEPTH_SET = 1.5, 2.0  # angle anneau → pointe en tolérance large (radians), profondeur imposée de l'anneau (studs)
W_BW = 6.0  # largeur apparente de la lame (rapport à sa largeur au repos)
W_VIS_LEN, W_VIS = 12.0, 10.0  # lame visible : longueur à l'écran (rapport à la réf.), longueur cachée par l'avant-bras (studs)
W_LINE = 8.0  # clé intermédiaire : écart de profondeur à la droite qui joint les deux images voisines (studs)
W_REST = 6.0  # rappel de toute la chaîne vers le repos, aux images où la réf. y est revenue
W_DZ = 3.0  # variation de profondeur du poing d'une image à la suivante (studs)  # rappel faible de la profondeur de l'anneau vers celle du repos (studs)
ELBOW_RISE, W_ELBOW = 0.15, 6.0  # composante verticale de la direction poignet → coude : au plus celle du repos + 0,15


def px(p):
	"""Cette méthode permet de projeter un point du repère caméra en pixels de l'image 1280×720 (FOV du jeu)."""
	return pf.safe_project(p) * [W, H]


def rot_axis(axis, deg):
	"""Cette méthode permet de donner la matrice de rotation de `deg` degrés autour d'un axe unitaire."""
	return Rotation.from_rotvec(np.asarray(axis) * math.radians(deg)).as_matrix()


class Chain:
	"""Cette classe permet de porter la chaîne rigide avant-bras → poignet → poing → couteau, calée sur le repos du rig."""

	def __init__(self, rig_path, kp_path):
		"""Cette méthode permet de lire le repos du rig et d'en tirer la prise fixe du couteau et les axes du poignet
		(flexion : parallèle au manche, perpendiculaire à l'avant-bras ; déviation : perpendiculaire aux deux)."""
		self.kp = pf.Knife(kp_path)
		self.fist = pf.Fist(rig_path, self.kp)
		self.rest_lower = self.fist.rest_lower
		self.rest_knife = self.fist.rest_knife
		self.rig = bp.Rig(rig_path)
		self.G = self.fist.G
		self.end_local = self.fist.end_local
		self.rest_end = pf.fist_end(self.rest_lower)
		self.rest_depth = float(-bp.point(self.rest_knife, self.kp.ring)[2])
		self.rest_elbow = self.rest_end + self.rest_lower[:3, 1] * bp.LOWER_LEN
		y = np.array([0.0, 1.0, 0.0])
		zk = self.G[:3, 2]
		self.flex_axis = bp.unit(zk - y * (zk @ y))
		self.dev_axis = np.cross(y, self.flex_axis)
		self.grip = self.kp.ring * 0.45 + self.kp.base * 0.55  # centre du manche, que le poing entoure
		self.rest = np.concatenate([self.rest_end, np.zeros(5)])
		# sens de la supination : à mi-course, le côté de l'index (l'anneau) est en haut (pouce vers le haut)
		self.roll_sign = 1.0
		half = self.pose(np.concatenate([self.rest_end, [0, 0, 90, 0, 0]]))[0]
		self.roll_sign = 1.0 if (bp.point(half, self.kp.ring) - bp.point(half, self.grip))[1] > 0 else -1.0

	def pose(self, p):
		"""Cette méthode permet de construire couteau et avant-bras (repère caméra) depuis les 8 scalaires d'une pose :
		poignet (3), bascule de l'avant-bras (2, radians), roulis, flexion, déviation (degrés)."""
		swing = Rotation.from_rotvec([p[3], 0.0, p[4]]).as_matrix()
		rot = self.rest_lower[:3, :3] @ swing @ rot_axis([0, 1, 0], p[5] * self.roll_sign)
		lower = bp.frame(rot, p[:3] + rot[:, 1] * pf.LOWER_PIECE / 2)
		rw = rot_axis(self.dev_axis, p[7]) @ rot_axis(self.flex_axis, p[6])
		wrist = bp.frame(rw, self.end_local - rw @ self.end_local)
		return lower @ wrist @ self.G, lower

	def fist_frame(self, knife):
		"""Cette méthode permet de donner le repère du poing provisoire, fixe par rapport au couteau."""
		return bp.frame(knife[:3, :3], bp.point(knife, self.grip))

	def off_groups(self, knife, lower):
		"""Cette méthode permet de donner les points à sortir du cadre quand la réf. est vide : le couteau (anneau, pointe,
		pied, dos), les coins du poing provisoire, et les arêtes de l'avant-bras jusqu'au coude."""
		kp = self.kp
		r = 0.136 * pf.SCALE * 1.45
		blade = [kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r]) for a in np.linspace(0, 2 * math.pi, 6, endpoint=False)]
		knife_pts = [bp.point(knife, q) for q in blade + [kp.tip, kp.base, kp.spine_mid]]
		fist = self.fist_frame(knife)
		fist_pts = [bp.point(fist, np.array([sx * FIST_SIZE[0], sy * FIST_SIZE[1], sz * FIST_SIZE[2]]) / 2) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
		end, d = pf.fist_end(lower), lower[:3, 1]
		hx, hz = lower[:3, 0] * bp.ARM_WIDTH / 2, lower[:3, 2] * bp.ARM_WIDTH / 2
		arm_pts = [end + d * t + hx * sx + hz * sz for t in (0.0, 0.7, 1.4, 2.2, 3.2, 4.2) for sx in (-1, 1) for sz in (-1, 1)]
		return knife_pts, fist_pts, arm_pts

	def key_parts(self, knife, lower):
		"""Cette méthode permet de donner les pièces d'une clé en matrices (repère caméra)."""
		return {k: bp.cf_matrix(v) for k, v in self.parts(knife, lower).items()}

	def roblox_between(self, a, b, u):
		"""Cette méthode permet d'interpoler deux clés comme Roblox joue une piste : le Transform de chaque Motor6D
		(épaule, coude, poignet, Handle) est interpolé (position linéaire, rotation par le plus court chemin), puis les
		pièces sont recomposées le long de la chaîne. Ce n'est pas l'interpolation de nos courbes."""
		cam = self.rig.parts["FakeCamera"]
		out = {}
		for joint, p0, p1 in (("RightShoulder", None, "RightUpperArm"), ("RightElbow", "RightUpperArm", "RightLowerArm"), ("RightWrist", "RightLowerArm", "RightHand"), ("Handle", "RightHand", "Handle")):
			_, _, c0, c1 = self.rig.motors[joint]
			ta = np.linalg.inv(c0) @ np.linalg.inv(a[p0] if p0 else cam) @ a[p1] @ c1
			tb = np.linalg.inv(c0) @ np.linalg.inv(b[p0] if p0 else cam) @ b[p1] @ c1
			ra, rb = Rotation.from_matrix(ta[:3, :3]), Rotation.from_matrix(tb[:3, :3])
			rot = Slerp([0.0, 1.0], Rotation.concatenate([ra, rb]))([u]).as_matrix()[0]
			t = bp.frame(rot, ta[:3, 3] * (1 - u) + tb[:3, 3] * u)
			out[p1] = (out[p0] if p0 else cam) @ c0 @ t @ np.linalg.inv(c1)
		return out

	def parts(self, knife, lower):
		"""Cette méthode permet de donner les pièces à rendre : couteau, avant-bras, bras dans l'axe de l'avant-bras (une
		seule manche droite, épaule hors champ), main invisible au bout de l'avant-bras."""
		end, d = pf.fist_end(lower), lower[:3, 1]
		arm = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)
		upper = arm["RightUpperArm"].copy()
		upper[:3, :3] = lower[:3, :3]
		hand = lower.copy()
		hand[:3, 3] = end + d * bp.HAND_SIZE / 2
		return {"Handle": bp.cf_list(knife), "RightLowerArm": bp.cf_list(lower), "RightUpperArm": bp.cf_list(upper), "RightHand": bp.cf_list(hand)}


def group_inside(pts, margin=0.0, behind_ok=False):
	"""Cette méthode permet de mesurer de combien un groupe de points (repère caméra) entre dans le cadre : plus grande
	pénétration parmi les points (0 si tout le groupe est hors champ). Les points derrière la caméra ne sont ignorés que
	pour le bras (`behind_ok` : son coude y passe) ; pour le couteau et le poing ils sont ramenés devant, sinon le solveur
	sort du cadre en reculant derrière la caméra et diverge."""
	worst = 0.0
	for q in pts:
		if -q[2] > 0.3:
			worst = max(worst, inside(bp.project(q), margin))
		elif not behind_ok:
			worst = max(worst, inside(pf.safe_project(q), margin) + (0.3 + q[2]))
	return worst


def blade_cover(knife, lower, pts):
	"""Cette méthode permet de mesurer ce que l'avant-bras cache de la lame (sans poing) : pour chaque point de la lame à
	l'écran, longueur (studs) du rayon caméra → point qui traverse la boîte de l'avant-bras avant d'atteindre le point.
	Renvoie (part des points non cachés, longueur moyenne cachée) ; (None, 0) si aucun point n'est à l'écran. La longueur
	moyenne est continue : c'est elle que l'ajustement réduit, la part visible ne variant que par sauts."""
	half = np.array([bp.ARM_WIDTH / 2, pf.LOWER_PIECE / 2, bp.ARM_WIDTH / 2])
	rot, c = lower[:3, :3], lower[:3, 3]
	o = rot.T @ (-c)
	seen, hidden, total = 0, 0, 0.0
	for b in pts:
		q = bp.point(knife, b)
		if not bp.visible(q):
			continue
		seen += 1
		dv = rot.T @ q
		t0, t1 = 0.0, 0.999
		for k in range(3):
			if abs(dv[k]) < 1e-9:
				if abs(o[k]) > half[k]:
					t0, t1 = 1.0, 0.0
				continue
			a, bb = (-half[k] - o[k]) / dv[k], (half[k] - o[k]) / dv[k]
			t0, t1 = max(t0, min(a, bb)), min(t1, max(a, bb))
		if t1 > t0:
			hidden += 1
			total += (t1 - t0) * float(np.linalg.norm(q))
	if not seen:
		return None, 0.0
	return 1.0 - hidden / seen, total / seen


def blade_width(knife, kp):
	"""Cette méthode permet de mesurer la largeur apparente de la lame (px sur 1280) : distance à l'écran entre le dos et
	le fil au milieu de la lame. Elle dit si la lame est vue de face (large) ou par la tranche (mince), ce que ni sa
	longueur ni son masquage par le bras ne disent. Elle se compare à sa valeur au repos (rapport), comme sur la réf."""
	m = len(kp.spine) // 2
	return float(np.linalg.norm(px(bp.point(knife, kp.spine[m])) - px(bp.point(knife, kp.edge[m]))))


def sleeve_angle(end, d):
	"""Cette méthode permet de lire l'angle à l'écran de la manche (0 = droite, 90 = bas) sur sa partie visible, du poignet
	jusqu'à 1,6 stud ou jusqu'au plan proche."""
	length = 1.6
	if d[2] > 1e-6:
		length = min(length, max(0.2, (-end[2] - 0.3) / d[2]))
	return pf.screen_angle(end, end + d * length)


def forearm_width(end, d):
	"""Cette méthode permet d'estimer la largeur apparente de l'avant-bras (fraction de la largeur d'écran) à 1 stud du
	poignet."""
	mid = end + d * 1.0
	return bp.ARM_WIDTH * 0.93 / (2 * bp.ASPECT * max(-mid[2], 0.05))


def face_of(knife, at):
	"""Cette méthode permet de mesurer quelle face de la lame regarde la caméra : cosinus entre l'axe X du couteau
	(épaisseur) et la direction du couteau vers la caméra (+1 = face +X de face, 0 = lame par la tranche)."""
	return float(knife[:3, 0] @ bp.unit(-at))


def load_track(name):
	"""Cette méthode permet de lire les relevés d'une piste (chain/<Piste>.json) avec des numéros d'image entiers."""
	data = json.load(open(os.path.join(HERE, "chain", f"{name}.json"), encoding="utf-8"))
	data["frames"] = {int(k): v for k, v in data["frames"].items()}
	return data


def sample(knots, values, ts):
	"""Cette méthode permet d'échantillonner les 8 courbes aux instants `ts` (en images) : interpolation cubique monotone
	(PCHIP), continue en vitesse et sans dépassement entre deux clés ; une spline cubique classique dépassait de plus d'un
	stud entre deux images autour du départ du coup. Le repos est répété avant et après la piste : vitesse nulle aux bouts."""
	k = np.concatenate([[knots[0] - 1.0], knots, [knots[-1] + 1.0]])
	v = np.vstack([values[:1], values, values[-1:]])
	return PchipInterpolator(k, v, axis=0)(ts)


def inside(q, margin):
	"""Cette méthode permet de mesurer de combien un point de l'écran (0..1) est à l'intérieur du cadre élargi d'une marge
	(0 s'il est dehors)."""
	return max(0.0, min(q[0] + margin, 1 + margin - q[0], q[1] + margin, 1 + margin - q[1]))


class Fit:
	"""Cette classe permet d'ajuster ensemble toutes les clés d'une piste contre les relevés de la réf."""

	def __init__(self, chain, track):
		"""Cette méthode permet de préparer les clés libres (toutes sauf la première et la dernière, au repos du rig)."""
		self.chain, self.track = chain, track
		self.n = track["count"]
		self.knots = np.array(track["knots"], dtype=float)
		self.frames = np.arange(self.n, dtype=float)
		self.free = set(track.get("free", []))
		self.free_pos = set(track.get("free_pos", []))
		self.scale = np.array([1, 1, 1, 1, 1, 60, 60, 60], dtype=float)  # degrés ramenés à l'ordre de grandeur du reste
		self.targets = self.calibrate()
		self.rest_bw = blade_width(chain.rest_knife, chain.kp)
		self.sub = {float(k): v for k, v in track.get("sub", {}).items()}
		# roulis permis sur la piste : celui lu à l'œil (`roll_range` : main qui reste paume vers le bas…), sinon le garde-fou
		self.roll_range = tuple(track.get("roll_range", ROLL_RANGE))

	def calibrate(self):
		"""Cette méthode permet de recaler les relevés sur le repos du rig (mesurer un écart au repos, pas une position) :
		l'anneau est décalé de l'écart entre notre repos et celui de la réf. (image 0), et les vecteurs anneau → pointe et
		anneau → pied sont mis à l'échelle de notre couteau au repos (angles et proportions de la réf. gardés)."""
		c = self.chain
		ref0 = self.track["frames"][0]
		ours = {k: pf.safe_project(bp.point(c.rest_knife, p)) for k, p in (("R", c.kp.ring), ("T", c.kp.tip), ("B", c.kp.base))}
		asp = np.array([16.0, 9.0])
		shift = ours["R"] - np.array(ref0["R"])
		ratio = np.linalg.norm((ours["T"] - ours["R"]) * asp) / np.linalg.norm((np.array(ref0["T"]) - np.array(ref0["R"])) * asp)
		self.shift, self.ratio = shift, ratio
		out = {}
		for i, rel in self.track["frames"].items():
			t = dict(rel)
			if "R" in rel:
				r = np.array(rel["R"])
				t["R"] = (r + shift).tolist()
				for key in ("T", "B"):
					if key in rel:
						t[key] = (r + shift + (np.array(rel[key]) - r) * ratio).tolist()
			elif "via" in rel:
				t["via"] = rel["via"]
			out[i] = t
		return out

	def values(self, x):
		"""Cette méthode permet de reconstruire les valeurs des clés depuis le vecteur optimisé."""
		inner = np.clip(np.nan_to_num(x.reshape(-1, 8)), -BOUND, BOUND) * self.scale  # bornes : un pas démesuré du solveur ne déborde pas
		return np.vstack([self.chain.rest, inner, self.chain.rest])

	def poses(self, x, ts=None):
		"""Cette méthode permet d'échantillonner les courbes et de construire couteau et avant-bras à chaque instant."""
		ps = sample(self.knots, self.values(x), self.frames if ts is None else ts)
		return ps, [self.chain.pose(p) for p in ps]

	def residuals(self, x):
		"""Cette méthode permet de calculer tous les écarts de la piste : relevés, hors-champ, limites du poignet, bras
		plausible, régularité (accélérations), avec les instants `free` exemptés de régularité (la réf. y casse la vitesse)."""
		c, kp = self.chain, self.chain.kp
		vals = self.values(x)
		ps = sample(self.knots, vals, self.frames)
		poses = [c.pose(q) for q in ps]
		out = []
		ends, rots = [], []
		for i, (p, (knife, lower)) in enumerate(zip(ps, poses)):
			rel = self.targets.get(i, {})
			end, d = pf.fist_end(lower), lower[:3, 1]
			ends.append(end)
			rots.append(knife[:3, :3])
			pts = {"R": bp.point(knife, kp.ring), "T": bp.point(knife, kp.tip), "B": bp.point(knife, kp.base), "G": bp.point(knife, c.grip)}
			scr = {k: pf.safe_project(v) for k, v in pts.items()}
			for key in ("R", "T", "B", "G"):  # G : centre du manche, là où la réf. montre le poing
				if key in rel:
					w = W_POINT[key] * rel.get("w", 1.0) * rel.get("w_" + key, 1.0)
					out += [(scr[key][0] - rel[key][0]) * 16 * w, (scr[key][1] - rel[key][1]) * 9 * w]
				else:
					out += [0.0, 0.0]
			if "arm" in rel:
				da = (sleeve_angle(end, d) - rel["arm"] + 180) % 360 - 180
				out.append(math.radians(da) * W_ARM * rel.get("w_arm", 1.0))
			else:
				out.append(0.0)
			if "rest" in rel:  # la réf. est revenue au repos : toute la chaîne y est ramenée (pas de flottement de fin)
				out += list((p - c.rest) / self.scale * W_REST * rel["rest"])
			else:
				out += [0.0] * 8
			if "face" in rel:  # face de la lame vue par la caméra, lue à l'œil : +1 = face +X de face, -1 = face -X, 0 = tranche
				out.append((face_of(knife, pts["G"]) - rel["face"]) * W_FACE)
			else:
				out.append(0.0)
			# lame cachée derrière la main ou la manche : la pointe est plus loin de la caméra que l'anneau
			out.append(max(0.0, rel["tip_far"] - (pts["R"][2] - pts["T"][2])) * 3.0 if "tip_far" in rel else 0.0)
			# l'inverse, lu à la taille de la lame : grosse à l'écran, donc la pointe vient vers la caméra, plus près que l'anneau
			out.append(max(0.0, rel["tip_near"] - (pts["T"][2] - pts["R"][2])) * 3.0 if "tip_near" in rel else 0.0)
			# là où on cale ce qui se lit plutôt que l'anneau et la pointe : angle à l'écran anneau → pointe (tolérance large),
			# face de la lame bornée (jamais par la tranche), profondeur de l'anneau (la lame ne grossit pas en se rapprochant)
			if "rt" in rel:
				a_rt = math.degrees(math.atan2((scr["T"][1] - scr["R"][1]) * 9, (scr["T"][0] - scr["R"][0]) * 16))
				out.append(math.radians((a_rt - rel["rt"] + 180) % 360 - 180) * W_RT)
			else:
				out.append(0.0)
			out.append(max(0.0, face_of(knife, pts["G"]) - rel["face_max"]) * W_FACE * 2 if "face_max" in rel else 0.0)
			out.append((-pts["R"][2] - rel["depth"]) * W_DEPTH_SET if "depth" in rel else 0.0)
			if rel.get("vis"):  # lame visible : longueur à l'écran ≥ 0,8 de la réf. recalée, lame non cachée par l'avant-bras
				ref_len = np.linalg.norm((np.array(rel["T"]) - np.array(rel["R"])) * [16, 9])
				out.append(max(0.0, 0.88 - np.linalg.norm((scr["T"] - scr["R"]) * [16, 9]) / ref_len) * W_VIS_LEN)
				out.append(blade_cover(knife, lower, kp.blade)[1] * W_VIS)
			else:
				out += [0.0, 0.0]
			# largeur apparente de la lame, en rapport à sa largeur au repos (`bw` : même rapport lu sur la réf.)
			out.append((blade_width(knife, kp) / self.rest_bw - rel["bw"]) * W_BW if "bw" in rel else 0.0)
			if "arm_in" in rel:  # manche visible seulement dans un coin : u ≤ arm_in[0], v ≥ arm_in[1]
				worst = 0.0
				e0, d0 = pf.fist_end(lower), lower[:3, 1]
				hx0, hz0 = lower[:3, 0] * bp.ARM_WIDTH / 2, lower[:3, 2] * bp.ARM_WIDTH / 2
				for q in [e0 + d0 * t + hx0 * sx + hz0 * sz for t in np.arange(0.0, 4.21, 0.15) for sx in (-1, 1) for sz in (-1, 1)]:
					if -q[2] > 0.3:
						u, v = bp.project(q)
						if 0 <= u <= 1 and 0 <= v <= 1:
							worst = max(worst, u - rel["arm_in"][0], rel["arm_in"][1] - v)
				out.append(max(0.0, worst) * W_OFF * 2)
			else:
				out.append(0.0)
			if "off" in rel:  # réf. vide : couteau, coins du poing et avant-bras hors du cadre (`arm_ok` : la manche reste visible)
				groups = c.off_groups(knife, lower)
				out += [group_inside(groups[0], 0.02) * W_OFF, group_inside(groups[1], 0.01) * W_OFF, 0.0 if rel.get("arm_ok") else group_inside(groups[2], 0.01, True) * W_OFF]
			else:
				out += [0.0, 0.0, 0.0]
			for key, side in rel.get("out", {}).items():  # point hors champ d'un côté donné (lame sous le bord…)
				q = scr[key]
				gap = {"bas": 1.0 - q[1], "haut": q[1], "gauche": q[0], "droite": 1.0 - q[0]}[side]
				out.append(max(0.0, gap + 0.01) * W_OFF)
			out.append((-pts["R"][2] - c.rest_depth) * W_DEPTH if "off" not in rel else 0.0)  # profondeur : celle du repos, faute de mieux
			out.append(max(0.0, 0.8 + pts["R"][2]) * 20)  # rien contre la caméra ni derrière
			out.append(max(0.0, 0.8 + end[2]) * 20)
			out.append(max(0.0, abs(p[6]) - rel.get("flex_max", FLEX_MAX)) * W_LIMIT * (5.0 if "flex_max" in rel else 1.0))
			out.append(max(0.0, abs(p[7]) - rel.get("dev_max", DEV_MAX)) * W_LIMIT * (5.0 if "dev_max" in rel else 1.0))
			out.append((max(0.0, p[5] - self.roll_range[1]) + max(0.0, self.roll_range[0] - p[5])) * W_LIMIT)
			free_wrist = 0.25 if rel.get("wrist_free") else 1.0  # poignet laissé plus libre là où la lame doit se dégager du bras
			out += [p[6] * W_NEUTRAL * free_wrist, p[7] * W_NEUTRAL * free_wrist]
			shoulder = end + d * (bp.LOWER_LEN + bp.UPPER_LEN)
			if -shoulder[2] > bp.NEAR:  # épaule hors champ
				out.append(inside(bp.project(shoulder), 0.1) * 8)
			else:
				out.append(0.0)
			out.append(max(0.0, 0.8 - bp.camera_distance(end, end + d * bp.LOWER_LEN)) * 8)
			# le coude ne monte pas plus qu'au repos par rapport au poignet (le bras vient du bas de l'écran) : sans cela, un
			# avant-bras qui part vers le haut donne le même angle de manche à l'écran. Seuil relatif au repos : l'avant-bras
			# du rig y est presque horizontal, un seuil absolu pénalisait le repos lui-même et faisait flotter la fin de piste
			out.append(max(0.0, d[1] - c.rest_lower[1, 1] - ELBOW_RISE) * W_ELBOW)
			out.append(max(0.0, forearm_width(end, d) - WIDTH_CAP) * 60 if "off" not in rel else 0.0)
		for t, rel in self.sub.items():  # clés intermédiaires (entre deux images) : hors champ et près de la droite 0 → 1
			knife, lower = c.pose(sample(self.knots, vals, [t])[0])
			if rel.get("off"):
				groups = c.off_groups(knife, lower)
				out += [group_inside(groups[0], 0.02) * W_OFF, group_inside(groups[1], 0.01) * W_OFF]
			if "line" in rel:
				a = int(math.floor(t))
				u = t - a
				for q in (kp.tip, kp.ring, c.grip):
					za, zb = bp.point(poses[a][0], q)[2], bp.point(poses[a + 1][0], q)[2]
					out.append(max(0.0, abs(bp.point(knife, q)[2] - (za * (1 - u) + zb * u)) - rel["line"] * 0.7) * W_LINE)
		ends = np.array(ends)
		omega = [Rotation.from_matrix(rots[i].T @ rots[i + 1]).as_rotvec() for i in range(self.n - 1)]
		out += list((ends[1:, 2] - ends[:-1, 2]) * W_DZ)
		for i in range(1, self.n - 1):
			k = 0.0 if i in self.free else 1.0
			kp_ = 0.0 if i in self.free_pos else k  # `free_pos` : la réf. casse la vitesse de déplacement, pas l'orientation
			acc = ends[i + 1] - 2 * ends[i] + ends[i - 1]
			out += [acc[0] * W_ACC_POS * kp_, acc[1] * W_ACC_POS * kp_, acc[2] * W_ACC_DEPTH * kp_]
			out += list((omega[i] - omega[i - 1]) * W_ACC_ROT * k)
			out += list((ps[i + 1, 3:] - 2 * ps[i, 3:] + ps[i - 1, 3:]) / self.scale[3:] * W_ACC_PARAM * k)
		out.append(float(np.clip(np.abs(np.nan_to_num(x.reshape(-1, 8))) - BOUND * 0.8, 0.0, None).sum()) * 10)  # rappel avant les bornes
		return np.nan_to_num(np.array(out), nan=1e3, posinf=1e3, neginf=-1e3)

	def start(self):
		"""Cette méthode permet de proposer des clés de départ : repos déplacé pour que l'anneau tombe sur le relevé, roulis
		donné par les notes (`roll`), trajet hors champ donné par des points d'écran de passage (`via`)."""
		c = self.chain
		depth = -c.rest_end[2]
		rest_ring = pf.safe_project(bp.point(c.rest_knife, c.kp.ring))
		vals = []
		for k in self.knots[1:-1]:
			rel = self.targets.get(int(k), {}) if float(k).is_integer() else {}
			p = c.rest.copy()
			target = rel.get("R", rel.get("via"))
			if target is None:
				vals.append(None)
				continue
			p[5] = rel.get("roll", 0.0)
			p[6], p[7] = rel.get("flex", 0.0), rel.get("dev", 0.0)  # départ du poignet, si la lecture à l'œil en donne un
			if "dir" in rel:  # direction de l'avant-bras (poignet → coude, repère caméra) lue à l'œil : bascule de départ
				v = c.rest_lower[:3, :3].T @ bp.unit(np.array(rel["dir"], dtype=float))
				axis = np.cross([0.0, 1.0, 0.0], v)
				if np.linalg.norm(axis) > 1e-9:
					rv = bp.unit(axis) * math.atan2(np.linalg.norm(axis), v[1])
					p[3], p[4] = rv[0], rv[2]
			knife = c.pose(p)[0]
			ring = pf.safe_project(bp.point(knife, c.kp.ring))
			p[0] += (target[0] - ring[0]) * 2 * bp.ASPECT * depth
			p[1] -= (target[1] - ring[1]) * 2 * depth
			vals.append(p)
		known = [i for i, v in enumerate(vals) if v is not None]
		for i, v in enumerate(vals):  # clés sans repère : interpolées entre les clés voisines
			if v is None:
				a = max((j for j in known if j < i), default=None)
				b = min((j for j in known if j > i), default=None)
				pa = vals[a] if a is not None else c.rest
				pb = vals[b] if b is not None else c.rest
				ka = self.knots[1 + a] if a is not None else self.knots[0]
				kb = self.knots[1 + b] if b is not None else self.knots[-1]
				u = (self.knots[1 + i] - ka) / (kb - ka)
				vals[i] = pa + (pb - pa) * u
		return (np.array(vals) / self.scale).ravel()

	def solve(self):
		"""Cette méthode permet d'ajuster les clés par étapes : d'abord celles des tronçons rapides ( des relevés :
		listes d'images), les autres restant fixes, puis toutes ensemble. Renvoie le vecteur optimisé et son coût."""
		x = self.start()
		warm = os.environ.get("WARM")
		if warm and os.path.exists(warm):  # reprise d'un ajustement précédent
			old = json.load(open(warm, encoding="utf-8"))
			vals = np.vstack([self.chain.rest, np.array(old["x"]).reshape(-1, 8) * self.scale, self.chain.rest])
			x = (sample(np.array(old["knots"]), vals, self.knots[1:-1]) / self.scale).ravel()  # clés déplacées : relues sur les courbes
		inner = [float(k) for k in self.knots[1:-1]]
		for j, k in enumerate(inner):  # `init` : pose de départ trouvée à part (les 8 scalaires), qui prime sur la reprise
			rel = self.track["frames"].get(int(k), {}) if float(k).is_integer() else {}
			if "init" in rel:
				x[j * 8 : j * 8 + 8] = np.array(rel["init"]) / self.scale
		budget = int(os.environ.get("MAX_NFEV", "60"))
		cost = None
		for stage in self.track.get("stages", []) + [inner]:
			idx = np.array([j * 8 + c for j, k in enumerate(inner) if k in stage for c in range(8)])

			def partial(xa, idx=idx, base=x.copy()):
				"""Cette méthode permet de calculer les écarts quand seules les clés de l'étape varient."""
				full = base.copy()
				full[idx] = xa
				return self.residuals(full)

			nfev = budget if len(stage) == len(inner) else budget * 3
			# Levenberg-Marquardt (MINPACK) : la région de confiance par défaut s'arrêtait en quelques évaluations sur ce
			# problème (écarts à charnières, directions presque redondantes) sans avoir convergé
			# (SOLVER=trf, ou "solver": "trf" dans les relevés : région de confiance, itérations bornées ; LM a bouclé sans fin sur Shoot2, évaluation à 10 ms)
			if os.environ.get("SOLVER", self.track.get("solver")) == "trf":
				sol = least_squares(partial, x[idx], max_nfev=nfev, diff_step=1e-6)
			else:
				sol = least_squares(partial, x[idx], method="lm", max_nfev=nfev * (len(idx) + 1), diff_step=1e-6)
			x[idx] = sol.x
			cost = sol.cost
			print(f"étape {stage[0]}-{stage[-1]} ({len(stage)} clés) : coût {cost:.3f}, {sol.nfev} évaluations, arrêt {sol.status}", flush=True)
		return x, cost


def metrics(chain, track, ps, poses, targets=None):
	"""Cette méthode permet de mesurer une piste image par image : rotation 3D du couteau depuis l'image précédente, sa
	variation, inversion de sens, profondeur de l'anneau et son saut, déplacement du poing, angle à l'écran anneau → pointe
	(réf. et nous), écart de l'anneau, angle de la manche (réf. et nous), angles du poignet."""
	kp = chain.kp
	rows = []
	prev_w, prev = None, None
	for i, (p, (knife, lower)) in enumerate(zip(ps, poses)):
		rel = track["frames"].get(i, {})
		end, d = pf.fist_end(lower), lower[:3, 1]
		ring, tip = bp.point(knife, kp.ring), bp.point(knife, kp.tip)
		r2, t2 = px(ring), px(tip)
		row = {"i": i, "off": "off" in rel, "depth": float(-ring[2]), "roll": float(p[5]), "flex": float(p[6]), "dev": float(p[7])}
		row["face"] = face_of(knife, bp.point(knife, chain.grip))
		if "face" in rel:
			row["face_ref"] = rel["face"]
		row["blade_w"] = blade_width(knife, kp) / blade_width(chain.rest_knife, kp)
		if "bw" in rel or "bw_note" in rel:  # `bw_note` : largeur lue sur la réf., affichée sans être une cible
			row["bw_ref"] = rel.get("bw", rel.get("bw_note"))
		row["rt"] = math.degrees(math.atan2(t2[1] - r2[1], t2[0] - r2[0]))
		row["arm"] = sleeve_angle(end, d)
		row["width"] = forearm_width(end, d)
		row["ring_px"], row["tip_px"] = r2.tolist(), t2.tolist()
		row["ring3"], row["tip3"], row["fist3"] = ring.tolist(), tip.tolist(), bp.point(knife, chain.grip).tolist()
		if "R" in rel and "T" in rel:
			a, b = np.array(rel["R"]) * [W, H], np.array(rel["T"]) * [W, H]
			row["rt_ref"] = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
		elif "rt" in rel:
			row["rt_ref"] = rel["rt"]
		if "G" in rel:
			row["err_G"] = float(np.linalg.norm(px(bp.point(knife, chain.grip)) - np.array(rel["G"]) * [W, H]))
		if "bw" in rel or "bw_note" in rel:
			vis0 = blade_cover(knife, lower, kp.blade)[0]
			if vis0 is not None:
				row["blade_vis"] = float(vis0)
		for key, q in (("R", r2), ("T", t2)):
			if key in rel:
				row["err_" + key] = float(np.linalg.norm(q - np.array(rel[key]) * [W, H]))
		for key, q in (("R", r2), ("T", t2)):
			if targets is not None and key in targets.get(i, {}):
				row["cal_" + key] = float(np.linalg.norm(q - np.array(targets[i][key]) * [W, H]))
		if "arm" in rel:
			row["arm_ref"] = rel["arm"]
		tg = targets.get(i, {}) if targets is not None else {}
		if "R" in tg and "T" in tg and "w_T" not in rel and rel.get("w", 1.0) >= 1.0:  # la réf. montre la lame (pointe relevée, pas estimée)
			ref_len = np.linalg.norm((np.array(tg["T"]) - np.array(tg["R"])) * [W, H])
			row["len_ratio"] = float(np.linalg.norm(t2 - r2) / ref_len)
			vis = blade_cover(knife, lower, kp.blade)[0]
			if vis is not None:
				row["blade_vis"] = float(vis)
		if prev is not None:
			w = Rotation.from_matrix(prev[0][:3, :3].T @ knife[:3, :3]).as_rotvec()
			row["rot"] = math.degrees(np.linalg.norm(w))
			row["ddepth"] = row["depth"] - prev[1]
			row["dpos"] = float(np.linalg.norm(np.array(row["fist3"]) - prev[2]))
			if prev_w is not None:
				row["drot"] = row["rot"] - math.degrees(np.linalg.norm(prev_w))
				row["jerk"] = math.degrees(np.linalg.norm(w - prev_w))  # variation vectorielle de la vitesse angulaire
				both = np.linalg.norm(w) > math.radians(3) and np.linalg.norm(prev_w) > math.radians(3)
				row["reverse"] = bool(both and (w @ prev_w) < 0)
			prev_w = w
		prev = (knife, row["depth"], np.array(row["fist3"]))
		rows.append(row)
	return rows


def fit(name, rig_path, kp_path, out):
	"""Cette méthode permet d'ajuster une piste, d'écrire les poses, les pièces à rendre (avec et sans poing) et le
	tableau des mesures."""
	chain = Chain(rig_path, kp_path)
	track = load_track(name)
	f = Fit(chain, track)
	poses_path = out.replace(".json", "_poses.json")
	if os.environ.get("REUSE") == "1" and os.path.exists(poses_path):  # mesures seules : courbes déjà ajustées, relues telles quelles
		old = json.load(open(poses_path, encoding="utf-8"))
		assert old["knots"] == f.knots.tolist(), "clés différentes : réajuster"
		x, cost = np.array(old["x"]), old["cost"]
	else:
		x, cost = f.solve()
	ps, poses = f.poses(x)
	rows = metrics(chain, track, ps, poses, f.targets)
	parts = {}
	for i, (knife, lower) in enumerate(poses):
		entry = chain.parts(knife, lower)
		parts[f"{name}_{i:04d}"] = dict(entry, Poing=bp.cf_list(chain.fist_frame(knife)))
		parts[f"{name}_NP_{i:04d}"] = entry
	json.dump(parts, open(out, "w", encoding="utf-8"))
	# clés de la piste exportée : une par image, plus les clés intermédiaires (`keys_extra`) ; entre deux clés, le jeu
	# interpole les joints (roblox_between) : c'est cela qu'on contrôle 4 fois par image, pas nos courbes
	key_t = sorted(set(range(f.n)) | {float(k) for k in track.get("keys_extra", [])})
	key_ps, key_poses = f.poses(x, np.array(key_t))
	keys = [chain.key_parts(k, lo) for k, lo in key_poses]
	sub_t = np.linspace(0, f.n - 1, (f.n - 1) * 4 + 1)
	sub_parts = []
	for t in sub_t:
		j = max(0, min(len(key_t) - 2, int(np.searchsorted(key_t, t, side="right")) - 1))
		u = (t - key_t[j]) / (key_t[j + 1] - key_t[j])
		sub_parts.append(chain.roblox_between(keys[j], keys[j + 1], float(min(max(u, 0.0), 1.0))))
	sub_knives = [q["Handle"] for q in sub_parts]
	pts = {"ring": chain.kp.ring, "tip": chain.kp.tip, "fist": chain.grip}
	for i in range(1, f.n):  # entre deux images : plus grand écart de profondeur à la droite qui les joint
		worst = 0.0
		for q in range(1, 4):
			for key in pts:
				za, zb = bp.point(sub_knives[(i - 1) * 4], pts[key])[2], bp.point(sub_knives[i * 4], pts[key])[2]
				z = bp.point(sub_knives[(i - 1) * 4 + q], pts[key])[2]
				worst = max(worst, abs(z - (za * (1 - q / 4) + zb * q / 4)))
		rows[i]["between"] = worst
	if "sub_render" in track:
		a0, b0 = track["sub_render"]
		for q in range(a0 * 4, b0 * 4 + 1):
			entry = {k: bp.cf_list(v) for k, v in sub_parts[q].items()}
			parts[f"{name}_SUB_{q:04d}"] = dict(entry, Poing=bp.cf_list(chain.fist_frame(sub_parts[q]["Handle"])))
		json.dump(parts, open(out, "w", encoding="utf-8"))
	data = {
		"name": name,
		"start": track["start"],
		"count": f.n,
		"cost": cost,
		"x": x.tolist(),
		"knots": f.knots.tolist(),
		"params": ps.tolist(),
		"knives": {str(i): bp.cf_list(k) for i, (k, _) in enumerate(poses)},
		"lowers": {str(i): bp.cf_list(lo) for i, (_, lo) in enumerate(poses)},
		"rows": rows,
		"keys": key_t,
		"sub": {"t": sub_t.tolist(), "ring": [bp.point(k, chain.kp.ring).tolist() for k in sub_knives], "tip": [bp.point(k, chain.kp.tip).tolist() for k in sub_knives], "fist": [bp.point(k, chain.grip).tolist() for k in sub_knives]},
	}
	json.dump(data, open(out.replace(".json", "_poses.json"), "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	print(f"coût {cost:.3f}")
	print(table(name, track, rows))


def table(name, track, rows):
	"""Cette méthode permet d'écrire le tableau image par image d'une piste (Markdown)."""
	free = set(track.get("free", []))
	g = lambda r, k, f="{:.0f}": f.format(r[k]) if k in r else "—"  # noqa: E731
	lines = [
		f"### {name} ({len(rows)} images, {track['start']:.2f} s)",
		"",
		"| image | rotation 3D (°/image) | variation (°) | inversion | profondeur anneau (studs) | saut de profondeur | déplacement du poing (studs) | entre les images : écart de profondeur à la droite (studs) | poing : écart au relevé (px sur 1280) | anneau → pointe réf. / nous (°) | écart anneau / pointe, brut (px sur 1280) | idem, relevés recalés sur notre repos | lame : longueur à l'écran / réf. recalée (≥ 0,8) | lame non cachée par l'avant-bras, sans poing (≥ 0,7) | largeur apparente de la lame, rapport au repos, réf. / nous | face visible réf. / nous | manche réf. / nous (°) | roulis / flexion / déviation (°) | note |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
	]
	for r in rows:
		note = "hors champ" if r["off"] else ""
		if r["i"] in free:
			note = (note + " ; " if note else "") + "instant désigné"
		rt = f"{g(r, 'rt_ref')} / {r['rt']:.0f}" if not r["off"] else "—"
		arm = f"{g(r, 'arm_ref')} / {r['arm']:.0f}" if not r["off"] else "—"
		lines.append(
			f"| {r['i']} | {g(r, 'rot', '{:.1f}')} | {g(r, 'jerk', '{:.1f}')} | {'OUI' if r.get('reverse') else ''} | {r['depth']:.2f} | {g(r, 'ddepth', '{:+.2f}')} | {g(r, 'dpos', '{:.2f}')} | {g(r, 'between', '{:.2f}')} | {g(r, 'err_G')} | {rt} | {g(r, 'err_R')} / {g(r, 'err_T')} | {g(r, 'cal_R')} / {g(r, 'cal_T')} | {g(r, 'len_ratio', '{:.2f}')} | {g(r, 'blade_vis', '{:.2f}')} | {g(r, 'bw_ref', '{:.2f}')} / {r['blade_w']:.2f} | {g(r, 'face_ref', '{:+.1f}')} / {r['face']:+.2f} | {arm} | {r['roll']:.0f} / {r['flex']:.0f} / {r['dev']:.0f} | {note} |"
		)
	return "\n".join(lines)


def project_edges(m, half):
	"""Cette méthode permet de donner les arêtes d'une boîte (repère, demi-tailles) en pixels, coupées au plan proche."""
	corners = [bp.point(m, np.array([sx * half[0], sy * half[1], sz * half[2]])) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
	out = []
	for i in range(8):
		for j in range(i + 1, 8):
			if bin(i ^ j).count("1") == 1:
				a, b = corners[i], corners[j]
				if a[2] > -0.3 and b[2] > -0.3:
					continue
				if a[2] > -0.3:
					a = b + (a - b) * ((-0.3 - b[2]) / (a[2] - b[2]))
				if b[2] > -0.3:
					b = a + (b - a) * ((-0.3 - a[2]) / (b[2] - a[2]))
				out.append((tuple(px(a)), tuple(px(b))))
	return out


def draw_chain(img, chain, knife, lower, fist=True):
	"""Cette méthode permet de dessiner sur une image 1280×720 notre chaîne projetée : contour de la lame et de l'anneau
	(vert), poing provisoire (orange), avant-bras (bleu clair)."""
	from PIL import ImageDraw

	kp = chain.kp
	d = ImageDraw.Draw(img)
	for a, b in project_edges(lower, (bp.ARM_WIDTH / 2, pf.LOWER_PIECE / 2, bp.ARM_WIDTH / 2)):
		d.line([a, b], fill=(120, 220, 255), width=2)
	if fist:
		for a, b in project_edges(chain.fist_frame(knife), tuple(s / 2 for s in FIST_SIZE)):
			d.line([a, b], fill=(255, 150, 40), width=2)
	blade = list(kp.spine) + list(reversed(kp.edge))
	pts = [tuple(px(bp.point(knife, p))) for p in blade]
	d.line(pts + [pts[0]], fill=(0, 255, 120), width=3)
	r = 0.136 * pf.SCALE * 1.45
	ring = [tuple(px(bp.point(knife, kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r])))) for a in np.linspace(0, 2 * math.pi, 25)]
	d.line(ring, fill=(0, 255, 120), width=3)
	return img


def overlay(name, out_json, ref_dir, board_path, picks):
	"""Cette méthode permet de dessiner notre chaîne sur les images de la réf. (contrôle avant tout rendu Studio) avec les
	relevés (croix rouges) et d'en faire une planche."""
	from PIL import Image, ImageDraw, ImageFont

	chain = Chain(os.environ["RIG"], os.environ["KNIFE_POINTS"])
	track = load_track(name)
	data = json.load(open(out_json.replace(".json", "_poses.json"), encoding="utf-8"))
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 30)
	frames = [int(v) for v in picks] or list(range(data["count"]))
	tiles = []
	for i in frames:
		img = Image.open(os.path.join(ref_dir, f"ref_{i:04d}.png")).convert("RGB")
		draw_chain(img, chain, bp.cf_matrix(data["knives"][str(i)]), bp.cf_matrix(data["lowers"][str(i)]))
		d = ImageDraw.Draw(img)
		for key in ("R", "T", "B"):
			q = track["frames"].get(i, {}).get(key)
			if q:
				x, y = q[0] * W, q[1] * H
				d.line([(x - 9, y), (x + 9, y)], fill=(255, 0, 0), width=3)
				d.line([(x, y - 9), (x, y + 9)], fill=(255, 0, 0), width=3)
		d.text((1200, 670), str(i), fill=(255, 60, 60), font=font)
		tiles.append(img.resize((640, 360)))
	cols = 3
	from PIL import Image as Im

	b = Im.new("RGB", (640 * cols, 360 * ((len(tiles) + cols - 1) // cols)))
	for j, t in enumerate(tiles):
		b.paste(t, ((j % cols) * 640, (j // cols) * 360))
	b.save(board_path, quality=85)
	print(board_path)


def report(name, out_json, deliv):
	"""Cette méthode permet d'écrire le rapport image par image, le graphe des vitesses (angle à l'écran anneau → pointe
	réf. et nous, vitesse angulaire 3D) et les vues de dessus et de côté de la trajectoire 3D du poing et de la pointe."""
	import matplotlib

	matplotlib.use("Agg")
	import matplotlib.pyplot as plt

	track = load_track(name)
	data = json.load(open(out_json.replace(".json", "_poses.json"), encoding="utf-8"))
	rows = data["rows"]
	os.makedirs(deliv, exist_ok=True)
	open(os.path.join(deliv, f"{name}_rapport.md"), "w", encoding="utf-8").write(table(name, track, rows) + "\n")
	n = len(rows)

	def screen_speed(key):
		"""Cette méthode permet de calculer la vitesse de l'angle anneau → pointe à l'écran entre deux images qui l'ont."""
		xs, ys = [], []
		for i in range(1, n):
			if key in rows[i] and key in rows[i - 1] and not rows[i]["off"] and not rows[i - 1]["off"]:
				xs.append(i)
				ys.append(abs((rows[i][key] - rows[i - 1][key] + 180) % 360 - 180))
			else:
				xs.append(i)
				ys.append(float("nan"))
		return xs, ys

	fig, ax = plt.subplots(2, 1, figsize=(12, 7), sharex=True)
	xs, ys = screen_speed("rt_ref")
	ax[0].plot(xs, ys, "o-", color="#d62728", lw=2.5, label="réf. : angle à l'écran anneau → pointe")
	xs, ys = screen_speed("rt")
	ax[0].plot(xs, ys, "s--", color="#1f77b4", lw=1.5, label="nous : même angle")
	ax[0].set_ylabel("°/image (écran)")
	ax[0].legend()
	ax[0].grid(alpha=0.3)
	ax[1].plot([r["i"] for r in rows[1:]], [r["rot"] for r in rows[1:]], "s-", color="#1f77b4", label="nous : vitesse angulaire 3D du couteau")
	ax[1].plot([r["i"] for r in rows[2:]], [r["jerk"] for r in rows[2:]], "x:", color="#7f7f7f", label="variation d'une image à la suivante")
	ax[1].axhline(25, color="#d62728", lw=0.8, ls="--")
	for r in rows:
		if r["off"]:
			for a in ax:
				a.axvspan(r["i"] - 0.5, r["i"] + 0.5, color="#000000", alpha=0.06)
	for i in track.get("free", []):
		ax[1].axvline(i, color="#ff7f0e", lw=1, ls=":")
	ax[1].set_ylabel("°/image (3D)")
	ax[1].set_xlabel("image (30 i/s) ; gris = hors champ sur la réf. ; pointillé orange = instant désigné ; tirets rouges = seuil 25°")
	ax[1].legend()
	ax[1].grid(alpha=0.3)
	fig.suptitle(f"{name} : vitesses angulaires, réf. et nous")
	fig.tight_layout()
	fig.savefig(os.path.join(deliv, f"{name}_vitesses.png"), dpi=110)

	sub = data["sub"]
	fig, ax = plt.subplots(1, 2, figsize=(14, 7))
	for a, (ix, iy, title, xl, yl) in zip(ax, ((0, 2, "vue de dessus", "X (droite), studs", "profondeur devant la caméra, studs"), (2, 1, "vue de côté (depuis la droite)", "profondeur devant la caméra, studs", "Y (haut), studs"))):
		for key, col, lab in (("fist", "#ff7f0e", "poing"), ("tip", "#d62728", "pointe")):
			pts = np.array(sub[key])
			conv = lambda v, k: -v[:, k] if k == 2 else v[:, k]  # noqa: E731
			a.plot(conv(pts, ix), conv(pts, iy), "-", color=col, lw=1.2, label=lab)
			fr = np.array([rows[i][f"{key}3"] for i in range(n)])
			a.scatter(conv(fr, ix), conv(fr, iy), c=["#999999" if rows[i]["off"] else col for i in range(n)], s=22, zorder=3)
			for i in range(n):
				a.annotate(str(i), (conv(fr[i : i + 1], ix)[0], conv(fr[i : i + 1], iy)[0]), fontsize=7, xytext=(3, 3), textcoords="offset points")
		a.scatter([0], [0], marker="^", color="k", s=80)
		a.annotate("caméra", (0, 0), xytext=(6, -12), textcoords="offset points")
		if ix == 0:  # bords du champ horizontal du 16:9 (FOV vertical 90°)
			for s in (-1, 1):
				a.plot([0, s * bp.ASPECT * 6], [0, 6], color="k", lw=0.6, ls="--")
		else:
			for s in (-1, 1):
				a.plot([0, 6], [0, s * 6], color="k", lw=0.6, ls="--")
		a.set_title(title + " ; points gris = hors champ, tirets = bords du champ")
		a.set_xlabel(xl)
		a.set_ylabel(yl)
		a.set_aspect("equal")
		a.grid(alpha=0.3)
		a.legend()
	fig.suptitle(f"{name} : trajectoire 3D du poing et de la pointe (4 points par image, joints interpolés entre les clés comme en jeu)")
	fig.tight_layout()
	fig.savefig(os.path.join(deliv, f"{name}_trajectoire_3d.png"), dpi=110)
	print("ok", deliv)


def render_frame(path):
	"""Cette méthode permet de lire une capture redressée (viewport) et de la recadrer au centre en 16:9, 1280×720."""
	from PIL import Image

	im = Image.open(path).convert("RGB")
	w = round(im.height * 16 / 9)
	cx = im.width // 2
	return im.crop((cx - w // 2, 0, cx - w // 2 + w, im.height)).resize((W, H))


def compose(name, out_json, ref_dir, cap_dir, deliv):
	"""Cette méthode permet de produire les deux vidéos côte à côte (avec et sans poing : vitesse réelle ×3 puis chaque
	image tenue 0,5 s) et la planche de toutes les images, réf. / nous."""
	import imageio_ffmpeg
	from PIL import Image, ImageDraw, ImageFont

	data = json.load(open(out_json.replace(".json", "_poses.json"), encoding="utf-8"))
	track = load_track(name)
	n, start = data["count"], data["start"]
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
	os.makedirs(deliv, exist_ok=True)
	ff = imageio_ffmpeg.get_ffmpeg_exe()
	for prefix, suffix, label in (("", "poing", "poing provisoire"), ("NP_", "sans_poing", "sans poing (ce que montre le jeu)")):
		pairs = []
		for i in range(n):
			ref = Image.open(os.path.join(ref_dir, f"ref_{i:04d}.png")).convert("RGB").resize((640, 360))
			ren = render_frame(os.path.join(cap_dir, f"{name}_{prefix}{i:04d}.png")).resize((640, 360))
			board = Image.new("RGB", (1280, 400), (20, 20, 22))
			board.paste(ref, (0, 40))
			board.paste(ren, (640, 40))
			d = ImageDraw.Draw(board)
			off = " (hors champ)" if "off" in track["frames"].get(i, {}) else ""
			d.text((10, 8), f"{name} réf. image {i} ({start + i / FPS:.3f} s){off}", fill=(255, 220, 60), font=font)
			d.text((650, 8), f"rendu sans skin, {label}, image {i}", fill=(120, 220, 255), font=font)
			pairs.append(board)
		video = os.path.join(deliv, f"{name}_cote_a_cote_{suffix}.mp4")
		proc = subprocess.Popen([ff, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1280x400", "-r", "30", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", video], stdin=subprocess.PIPE)
		seq = [(i, "vitesse réelle") for _ in range(3) for i in list(range(n)) + [n - 1] * 10] + [(i, "image par image") for i in range(n) for _ in range(15)]
		for i, lab in seq:
			frame = pairs[i].copy()
			ImageDraw.Draw(frame).text((560, 372), lab, fill=(255, 255, 255), font=font)
			proc.stdin.write(frame.tobytes())
		proc.stdin.close()
		proc.wait()
		if prefix == "" and "sub_render" in track:
			a0, b0 = track["sub_render"]
			tiles = []
			for q in range(a0 * 4, b0 * 4 + 1):
				path = os.path.join(cap_dir, f"{name}_SUB_{q:04d}.png")
				if not os.path.exists(path):
					continue
				t = render_frame(path).resize((640, 360))
				ImageDraw.Draw(t).text((8, 6), f"image {q // 4}" + (f" + {q % 4}/4" if q % 4 else " (clé)"), fill=(20, 20, 20), font=font)
				tiles.append(t)
			if tiles:
				cols = 4
				sb = Image.new("RGB", (640 * cols, 360 * ((len(tiles) + cols - 1) // cols)), (20, 20, 22))
				for j, t in enumerate(tiles):
					sb.paste(t, ((j % cols) * 640, (j // cols) * 360))
				sb.save(os.path.join(deliv, f"{name}_sous_images.jpg"), quality=85)
		if prefix == "":
			cols = 3
			b = Image.new("RGB", (1280 * cols, 400 * ((n + cols - 1) // cols)), (20, 20, 22))
			for j, t in enumerate(pairs):
				b.paste(t, ((j % cols) * 1280, (j // cols) * 400))
			b.save(os.path.join(deliv, f"{name}_planche.jpg"), quality=82)
		print("ok", video)


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "fit":
		fit(*sys.argv[2:6])
	elif cmd == "overlay":
		overlay(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6:])
	elif cmd == "report":
		report(*sys.argv[2:5])
	else:
		compose(*sys.argv[2:7])
