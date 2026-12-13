# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Poses clés du karambit sur la prise de repos R8 et le modèle CGTrader (#695, animations A1b).

Usage :
  uv run assets/karambit_viewmodel/poses_fist.py <rig.json> <knife_points.json> <sortie_frames.json> [pose ...]
  uv run assets/karambit_viewmodel/poses_fist.py <rig.json> <knife_points.json> <sortie_frames.json> --draft Shoot Inspect
    (--draft : en plus des poses, pistes brouillon interpolées à 30 i/s, ids <Piste>_0000, pour side_by_side.py ;
   --reuse : reprend les poses résolues du dernier calcul, <sortie>_solved.pkl, et ne refait que l'interpolation)
  rig.json : dump_rig.luau du viewmodel actuel (repos R8, couteau CGTrader) ;
  knife_points.json : measure_cgtrader_points.py (anneau, pointe, dos ; repère de la Handle, échelle réelle) ;
  relevés de la référence : relev_ref.json (à côté de ce script).

Le bout de l'avant-bras tient lieu de poing (prise R8). Une pose = repère de l'avant-bras (6 degrés de liberté), un jeu
de poignet (rotation du couteau autour du bout de l'avant-bras, pénalisée) et, pendant les tours autour de l'index, la
rotation du couteau autour de l'axe de l'anneau (`spin`). Cibles, par ordre de priorité (relevées image par image sur la
vidéo, cf. relev_ref.json) : angle de la manche à l'écran et position du poing, puis anneau, pointe, milieu du dos et
pied de la lame (ces deux derniers fixent le roulis : lame de face, de trois quarts ou par la tranche). Le choix final
écarte une lame cachée par l'avant-bras et un coude dans l'image.
"""

import importlib.util
import json
import math
import os
import pickle
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("build_poses", os.path.join(HERE, "build_poses.py"))
bp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bp)

SCALE = 1.3  # couteau agrandi dans le viewmodel seulement (décision de l'étape 5)
LOWER_PIECE = bp.LOWER_LEN + bp.ARM_WIDTH / 2
FPS = 30
WIDTH_MAX = 0.20  # largeur apparente de l'avant-bras tolérée (fraction de la largeur d'écran ; repos 0,138)
W_ARM, W_FIST, W_RING, W_TIP, W_MID, W_BASE, W_WRIST, W_AREA = 3.0, 2.5, 1.5, 1.5, 1.2, 0.8, 0.8, 1.0


class Knife:
	"""Cette classe permet de porter les repères du karambit CGTrader dans le repère de la Handle (viewmodel, ×1,3)."""

	def __init__(self, path):
		"""Cette méthode permet de lire les points mesurés dans Blender et de les mettre à l'échelle du viewmodel."""
		d = json.load(open(path, encoding="utf-8"))
		self.ring = np.array(d["ring"]) * SCALE
		self.tip = np.array(d["tip"]) * SCALE
		self.spine = [np.array(p) * SCALE for p in d["spine"]]
		self.edge = [np.array(p) * SCALE for p in d["edge"]]
		self.spine_mid = self.spine[len(self.spine) // 2]
		self.base = self.spine[0]  # pied de la lame, côté dos (où elle sort du poing)
		self.blade = [s + (e - s) * r / 4 for s, e in zip(self.spine, self.edge) for r in range(5)]
		self.axis = np.array([1.0, 0.0, 0.0])  # axe de l'anneau (épaisseur du couteau)


def spin_about_ring(kp, ang):
	"""Cette méthode permet de donner la matrice (repère de la Handle) qui fait tourner le couteau de `ang` degrés autour de
	l'axe de l'anneau, l'anneau restant au doigt."""
	r = Rotation.from_rotvec(kp.axis * math.radians(ang)).as_matrix()
	return bp.frame(r, kp.ring - r @ kp.ring)


def fist_end(lower):
	"""Cette méthode permet de donner le bout de l'avant-bras (le poing) dans le repère caméra."""
	return lower[:3, 3] - lower[:3, 1] * LOWER_PIECE / 2


def safe_project(p):
	"""Cette méthode permet de projeter un point à l'écran sans diverger quand il passe derrière la caméra (profondeur
	bornée à 0,3 ; l'écart est pénalisé à part)."""
	q = p.copy()
	q[2] = min(q[2], -0.3)
	return bp.project(q)


def screen_angle(a, b):
	"""Cette méthode permet de lire l'angle à l'écran (degrés, 0 = droite, 90 = bas) du segment a → b (cadre 16:9)."""
	qa, qb = safe_project(a) * [16, 9], safe_project(b) * [16, 9]
	return math.degrees(math.atan2(qb[1] - qa[1], qb[0] - qa[0]))


def blade_area(knife, kp, w=1280, h=720):
	"""Cette méthode permet de mesurer la surface apparente de la lame (px², image 1280×720) par le triangle pied de lame,
	milieu du dos, pointe : même mesure que sur la référence ; ≈ 0 quand la lame est vue par la tranche."""
	pts = [safe_project(bp.point(knife, p)) * [w, h] for p in (kp.base, kp.spine_mid, kp.tip)]
	return tri_area(*pts)


def tri_area(a, b, c):
	"""Cette méthode permet de calculer l'aire d'un triangle 2D."""
	return abs((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])) / 2


def hidden_blade(knife, lower, pts):
	"""Cette méthode permet de compter les points de la lame cachés par l'avant-bras ou hors de l'image : rayon caméra →
	point coupé par la boîte de l'avant-bras avant d'atteindre le point (méthode des dalles)."""
	half = np.array([bp.ARM_WIDTH / 2, LOWER_PIECE / 2, bp.ARM_WIDTH / 2])
	rot, c = lower[:3, :3], lower[:3, 3]
	o = rot.T @ (-c)
	n = 0
	for b in pts:
		p = bp.point(knife, b)
		if not bp.visible(p):
			n += 1
			continue
		dv = rot.T @ p
		t0, t1 = 0.0, 1.0
		for k in range(3):
			if abs(dv[k]) < 1e-9:
				if abs(o[k]) > half[k]:
					t0, t1 = 1.0, 0.0
				continue
			a, bb = (-half[k] - o[k]) / dv[k], (half[k] - o[k]) / dv[k]
			t0, t1 = max(t0, min(a, bb)), min(t1, max(a, bb))
		if t0 < t1 and t0 < 0.999:
			n += 1
	return n


def place_upper(lower):
	"""Cette méthode permet de chercher le bras (épaule) pour un avant-bras donné : coude au bout de l'avant-bras, épaule
	hors de l'écran, aucun défaut de ThinArms.check. Renvoie (bras, défauts)."""
	d = lower[:3, 1]
	end = fist_end(lower)
	elbow = end + d * bp.LOWER_LEN
	best = None
	for bend in (60, 40, 80, 100, 30, 20, 10, 0):  # 0 : bras dans l'axe de l'avant-bras, une seule manche
		for turn in range(0, 360, 15):
			ref = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
			ref2 = np.cross(d, ref)
			side = ref * math.cos(math.radians(turn)) + ref2 * math.sin(math.radians(turn))
			w = bp.unit(d * math.cos(math.radians(bend)) + side * math.sin(math.radians(bend)))
			cand = bp.arm_from_joints(elbow + w * bp.UPPER_LEN, elbow, end)
			# bras dans l'axe : coude et bras à l'écran ne forment qu'une manche droite, sans pli visible
			defects = [x for x in bp.arm_defects(cand) if bend > 10 or x not in ("coude visible", "bras visible")]
			if not defects:
				return cand, []
			if best is None or len(defects) < len(best[1]):
				best = (cand, defects)
	return best


class Fist:
	"""Cette classe permet de résoudre une pose (avant-bras, poignet, spin) et de reconstruire couteau et bras."""

	def __init__(self, rig_path, kp):
		"""Cette méthode permet de lire le repos du rig : couteau, avant-bras et prise (couteau dans le repère de l'avant-bras)."""
		rig = json.load(open(rig_path, encoding="utf-8"))
		self.parts = {k: bp.cf_matrix(v["cf"]) for k, v in rig["parts"].items()}
		self.kp = kp
		self.rest_knife = self.parts["Handle"]
		self.rest_lower = self.parts["RightLowerArm"]
		self.rest_upper = self.parts["RightUpperArm"]
		self.G = np.linalg.inv(self.rest_lower) @ self.rest_knife  # prise du repos : couteau = avant-bras · G
		self.end_local = np.array([0.0, -LOWER_PIECE / 2, 0.0])  # bout de l'avant-bras, repère de l'avant-bras

	def pieces(self, lower, wrist, spin):
		"""Cette méthode permet de donner le couteau depuis l'avant-bras, le jeu de poignet (rotation autour du bout de
		l'avant-bras, repère de l'avant-bras) et le spin autour de l'anneau."""
		r = Rotation.from_rotvec(wrist).as_matrix()
		w = bp.frame(r, self.end_local - r @ self.end_local)
		return lower @ w @ self.G @ spin_about_ring(self.kp, spin)

	def measures(self, knife, lower):
		"""Cette méthode permet de mesurer une pose à l'écran : poing, anneau, pointe, milieu du dos, pied de lame, angle de
		la manche (du poing vers le coude), surface de la lame."""
		end = fist_end(lower)
		return {
			"F": safe_project(end),
			"R": safe_project(bp.point(knife, self.kp.ring)),
			"T": safe_project(bp.point(knife, self.kp.tip)),
			"M": safe_project(bp.point(knife, self.kp.spine_mid)),
			"B": safe_project(bp.point(knife, self.kp.base)),
			"arm": screen_angle(end, end + lower[:3, 1] * 0.8),
			"area": blade_area(knife, self.kp),
		}

	def penalties(self, lower):
		"""Cette méthode permet de pénaliser un coude dans l'image, un avant-bras contre la caméra ou trop large : écarts
		(0 si respecté)."""
		d = lower[:3, 1]
		end = fist_end(lower)
		elbow = end + d * bp.LOWER_LEN
		# bras tendu dans l'axe (une seule manche, comme la réf. quand le bras traverse l'écran) : seule l'épaule doit être
		# hors champ ; elle est au bout de l'avant-bras et du bras alignés
		shoulder = end + d * (bp.LOWER_LEN + bp.UPPER_LEN)
		pen_elbow = 0.0
		if -shoulder[2] > bp.NEAR:
			u, v = bp.project(shoulder)
			pen_elbow = max(0.0, min(u, 1 - u, v, 1 - v) + 0.12) * 10
		pen_clear = max(0.0, 0.8 - bp.camera_distance(end, elbow)) * 10
		mid = end + d * 1.0
		width = bp.ARM_WIDTH * 1.2 / (2 * bp.ASPECT * max(-mid[2], 0.05))
		pen_width = max(0.0, width - WIDTH_MAX) * 20
		behind = max(0.0, 0.3 + end[2]) * 20
		return [pen_elbow, pen_clear, pen_width, behind]

	def residuals(self, x, p, free_spin, spin0, ref_lower):
		"""Cette méthode permet de calculer les écarts pondérés d'une pose aux relevés (cadre 16:9 : largeur 16, hauteur 9)."""
		lower = bp.frame(Rotation.from_rotvec(x[:3]).as_matrix(), x[3:6])
		wrist = x[6:9]
		spin = x[9] if free_spin else spin0
		knife = self.pieces(lower, wrist, spin)
		m = self.measures(knife, lower)
		out = []
		for key, w in (("F", W_FIST), ("R", W_RING), ("T", W_TIP), ("M", W_MID), ("B", W_BASE)):
			if key in p:
				w2 = w * p.get("w_" + key, 1.0)
				out += [(m[key][0] - p[key][0]) * 16 * w2, (m[key][1] - p[key][1]) * 9 * w2]
			else:
				out += [0.0, 0.0]
		if all(k in p for k in ("B", "M", "T")):  # surface apparente de la lame : de face, de trois quarts ou par la tranche
			ref_area = tri_area(*[np.array(p[k]) * [1280, 720] for k in ("B", "M", "T")])
			out.append((math.sqrt(m["area"]) - math.sqrt(ref_area)) / 10 * W_AREA)
		else:
			out.append(0.0)
		da = (m["arm"] - p["arm"] + 180) % 360 - 180
		out.append(math.radians(da) * W_ARM)
		ring3 = bp.point(knife, self.kp.ring)
		out.append((-ring3[2] - p.get("depth", 2.6)) * 0.3)
		out += list(np.asarray(wrist) * W_WRIST)
		out += self.penalties(lower)
		if ref_lower is not None:  # pendant un tour autour de l'index, le poing tourne peu
			out += list(Rotation.from_matrix(ref_lower[:3, :3].T @ lower[:3, :3]).as_rotvec() * 0.3)
		else:
			out += [0.0, 0.0, 0.0]
		return out

	def visual_penalty(self, knife, lower):
		"""Cette méthode permet de départager les ajustements par ce qui se voit : lame cachée par l'avant-bras et coude ou
		bras dans l'image, avant-bras plus large que WIDTH_MAX là où il est visible."""
		hidden = hidden_blade(knife, lower, self.kp.blade) / len(self.kp.blade)
		_, defects = place_upper(lower)
		end = fist_end(lower)
		m = bp.forearm_metrics({"wrist": end, "elbow": end + lower[:3, 1] * bp.LOWER_LEN, "RightLowerArm": lower})
		width = m["width"] if m else 0.0
		return 3.0 * hidden + 0.5 * len(defects) + 10.0 * max(0.0, width - WIDTH_MAX)

	def solve(self, p, start_lower, spin0=0.0, ref_lower=None):
		"""Cette méthode permet d'ajuster une pose depuis plusieurs départs et de garder la meilleure (écarts + ce qui se voit).
		Renvoie (couteau, avant-bras, poignet, spin, coût)."""
		free_spin = p.get("spin", False)
		rots = [Rotation.from_matrix(start_lower[:3, :3])]
		rots += list(Rotation.from_matrix(start_lower[:3, :3]) * Rotation.create_group("O"))
		rots += list(Rotation.random(24, random_state=11))
		spins = [spin0] if not free_spin else [spin0 + s for s in (0, 90, 180, 270)]
		target = np.array(p["F"])
		best = None
		for r0 in rots:
			for s0 in spins:
				rm = r0.as_matrix()
				pos = bp.ray(np.clip(target, -0.2, 1.2)) * p.get("depth", 2.6) - rm @ self.end_local
				x0 = np.concatenate([r0.as_rotvec(), pos, np.zeros(3), [s0] if free_spin else []])
				try:
					sol = least_squares(self.residuals, x0, args=(p, free_spin, spin0, ref_lower), max_nfev=300)
				except ValueError:
					continue
				lower = bp.frame(Rotation.from_rotvec(sol.x[:3]).as_matrix(), sol.x[3:6])
				wrist = sol.x[6:9]
				spin = sol.x[9] if free_spin else spin0
				knife = self.pieces(lower, wrist, spin)
				if best is not None and sol.cost > best[0]:
					continue  # le contrôle visuel ne sert qu'à départager les bons ajustements
				score = sol.cost + self.visual_penalty(knife, lower)
				if best is None or score < best[0]:
					best = (score, knife, lower, wrist, spin, sol.cost)
		return best[1], best[2], best[3], best[4], best[5]


# Pistes : poses dans l'ordre, instant depuis le début du geste, options (spin = tour autour de l'index, hand = pose dont
# le poing sert de référence pendant le tour, depth = profondeur de l'anneau estimée à la taille du gant). Les relevés
# (poing, anneau, pointe, dos, pied, angle de la manche) sont dans relev_ref.json. « rest » = pose de repos du rig.
TRACKS = {
	"Equip": (331.85, 0.70, [("E1", 0.00, {}), ("E2", 0.17, dict(spin=True, hand="E1")), ("E3", 0.23, dict(spin=True, hand="E1")), ("E4", 0.27, dict(spin=True, hand="E1")), ("E5", 0.45, {})]),
	"Shoot": (333.03, 0.87, [("S2", 0.04, dict(depth=3.4)), ("S3", 0.10, dict(depth=3.4)), ("S3b", 0.13, dict(depth=3.4)), ("S5", 0.60, {}), ("S6", 0.70, {})]),
	"Shoot2": (334.23, 0.77, [("T2", 0.04, dict(depth=3.2)), ("T3", 0.10, dict(depth=3.2)), ("T6", 0.67, {})]),
	"Stab": (335.50, 1.07, [("K1b", 0.03, {}), ("K2", 0.13, {}), ("K3", 0.17, dict(depth=3.0)), ("K4", 0.35, dict(depth=3.0)), ("K5", 0.67, {}), ("K6", 0.80, {})]),
	"Inspect": (321.88, 7.69, [("I2", 0.12, {}), ("I3", 0.24, {}), ("I4", 0.40, dict(spin=True, hand="I3")), ("I5", 0.50, dict(spin=True, hand="I3")), ("I6", 1.02, {}), ("I7", 6.97, {}), ("I8", 7.25, dict(spin=True, hand="I7")), ("I9", 7.35, dict(spin=True, hand="I7"))]),
}
# Sorties de cadre des tailles (réf. : rien à l'écran entre la sortie et le retour) : pose de sortie poussée hors champ
# (studs, repère caméra), tenue jusqu'au retour.
OFFSCREEN = {"Shoot": ("S3b", 0.17, 0.55, (3.5, -2.5, 1.0)), "Shoot2": ("T3", 0.14, 0.58, (-3.5, -2.5, 1.0))}


def solve_track(args):
	"""Cette méthode permet de résoudre les poses d'une piste (dans l'ordre : un tour autour de l'index part de la pose
	de référence de la même piste) ; renvoie {id: (couteau, avant-bras, poignet, spin)}."""
	rig_path, kp_path, track, only = args
	kp = Knife(kp_path)
	fist = Fist(rig_path, kp)
	rel = json.load(open(os.path.join(HERE, "relev_ref.json"), encoding="utf-8"))
	out = {}
	for pid, _, opts in TRACKS[track][2]:
		if only and pid not in only:
			continue
		p = dict(rel[pid], **opts)
		ref = out.get(opts.get("hand"))
		start = ref[1] if ref is not None else fist.rest_lower
		out[pid] = fist.solve(p, start, ref[3] if ref is not None else 0.0, ref[1] if ref is not None else None)[:4]
	return track, out


def frame_parts(fist, knife, lower):
	"""Cette méthode permet de construire les pièces d'une pose pour le rendu (repère caméra) et ses défauts de bras."""
	arm, defects = place_upper(lower)
	hand = lower.copy()
	hand[:3, 3] = lower[:3, 3] - lower[:3, 1] * (LOWER_PIECE / 2 - bp.HAND_SIZE / 2)
	return {"Handle": bp.cf_list(knife), "RightLowerArm": bp.cf_list(lower), "RightUpperArm": bp.cf_list(arm["RightUpperArm"]), "RightHand": bp.cf_list(hand)}, defects


def draft_track(fist, track, solved):
	"""Cette méthode permet d'interpoler une piste brouillon à 30 i/s entre ses poses clés (avant-bras : position du poing
	en Catmull-Rom et rotation en slerp ; poignet et spin linéaires), du repos au repos, avec les sorties de cadre tenues."""
	start, dur, poses = TRACKS[track]
	keys = [(0.0, fist.rest_lower, np.zeros(3), 0.0)]
	for pid, t, _ in poses:
		knife, lower, wrist, spin = solved[pid]
		keys.append((t, lower, np.asarray(wrist), spin))
	if track in OFFSCREEN:
		pid, t0, t1, off = OFFSCREEN[track]
		src = next(k for k, (p_id, _, _) in zip(keys[1:], poses) if p_id == pid)
		for t in (t0, t1):
			low = src[1].copy()
			low[:3, 3] += np.array(off)
			keys.append((t, low, src[2], src[3]))
	keys.append((dur, fist.rest_lower, np.zeros(3), 0.0))
	keys.sort(key=lambda k: k[0])
	times = np.array([k[0] for k in keys])
	ends = np.array([fist_end(k[1]) for k in keys])
	slerp = Slerp(times, Rotation.from_matrix([k[1][:3, :3] for k in keys]))
	spins = np.unwrap(np.radians([k[3] for k in keys]))
	frames = {}
	n = int(round(dur * FPS))
	for f in range(n + 1):
		t = min(f / FPS, dur)
		i = max(0, min(len(times) - 2, int(np.searchsorted(times, t, side="right")) - 1))
		h = times[i + 1] - times[i]
		u = (t - times[i]) / h if h > 0 else 0.0

		def tangent(j):
			a, b = max(j - 1, 0), min(j + 1, len(times) - 1)
			return (ends[b] - ends[a]) / max(times[b] - times[a], 1e-6)

		end = (2 * u**3 - 3 * u**2 + 1) * ends[i] + (u**3 - 2 * u**2 + u) * tangent(i) * h + (-2 * u**3 + 3 * u**2) * ends[i + 1] + (u**3 - u**2) * tangent(i + 1) * h
		rot = slerp([t]).as_matrix()[0]
		lower = bp.frame(rot, end + rot[:, 1] * LOWER_PIECE / 2)
		wrist = keys[i][2] * (1 - u) + keys[i + 1][2] * u
		spin = math.degrees(spins[i] * (1 - u) + spins[i + 1] * u)
		knife = fist.pieces(lower, wrist, spin)
		frames[f"{track}_{f:04d}"], _ = frame_parts(fist, knife, lower)
	return frames


def main():
	"""Cette méthode permet de résoudre toutes les poses (une piste par processus), d'écrire le JSON de rendu, l'index des
	instants et le tableau des mesures (référence et nous), et en option les pistes brouillon."""
	sys.stdout.reconfigure(encoding="utf-8")
	rig_path, kp_path, out = sys.argv[1:4]
	rest_args = [a for a in sys.argv[4:] if a != "--reuse"]
	draft = []
	if "--draft" in rest_args:
		draft = rest_args[rest_args.index("--draft") + 1 :]
		rest_args = rest_args[: rest_args.index("--draft")]
	only = set(rest_args)
	kp = Knife(kp_path)
	fist = Fist(rig_path, kp)
	rel = json.load(open(os.path.join(HERE, "relev_ref.json"), encoding="utf-8"))
	cache = out.replace(".json", "_solved.pkl")
	if "--reuse" in sys.argv and os.path.exists(cache):  # poses déjà résolues : seule l'interpolation est refaite
		solved = pickle.load(open(cache, "rb"))
	else:
		with ProcessPoolExecutor() as ex:
			results = dict(ex.map(solve_track, [(rig_path, kp_path, tr, only) for tr in TRACKS]))
		solved = {pid: v for tr in results.values() for pid, v in tr.items()}
		pickle.dump(solved, open(cache, "wb"))
	frames, index = {}, {}
	report = [
		"| pose | angle manche réf. / nous | poing réf. / nous | écart poing | anneau | pointe | surface lame réf. / nous (px²) | poignet | lame cachée | bras |",
		"|---|---|---|---|---|---|---|---|---|---|",
	]
	m0 = fist.measures(fist.rest_knife, fist.rest_lower)
	report.append(f"| repos | — / {m0['arm']:.0f}° | — / ({m0['F'][0]:.2f} ; {m0['F'][1]:.2f}) | | | | — / {m0['area']:.0f} | 0° | | ok |")
	for track, (start, _, poses) in TRACKS.items():
		index[track] = [("rest", start)] + [(pid, start + t) for pid, t, _ in poses]
		frames[f"{track}_rest"], _ = frame_parts(fist, fist.rest_knife, fist.rest_lower)
		for pid, _, _ in poses:
			if pid not in solved:
				continue
			knife, lower, wrist, spin = solved[pid]
			p = rel[pid]
			m = fist.measures(knife, lower)
			frames[f"{track}_{pid}"], defects = frame_parts(fist, knife, lower)
			err = lambda k: f"{np.linalg.norm((m[k] - np.array(p[k])) * [800, 450]):.0f}" if k in p else "—"  # noqa: E731
			ref_area = tri_area(*[np.array(p[k]) * [1280, 720] for k in ("B", "M", "T")]) if all(k in p for k in ("B", "M", "T")) else None
			hid = hidden_blade(knife, lower, kp.blade) / len(kp.blade)
			report.append(
				f"| {pid} | {p['arm']:.0f}° / {m['arm']:.0f}° | ({p['F'][0]:.2f} ; {p['F'][1]:.2f}) / ({m['F'][0]:.2f} ; {m['F'][1]:.2f}) | {err('F')} px | {err('R')} px | {err('T')} px | "
				f"{'—' if ref_area is None else f'{ref_area:.0f}'} / {m['area']:.0f} | {math.degrees(np.linalg.norm(wrist)):.0f}° | {hid:.0%} | {', '.join(defects) or 'ok'} |"
			)
	for track in draft:
		frames.update(draft_track(fist, track, solved))
	json.dump(frames, open(out, "w", encoding="utf-8"))
	json.dump(index, open(out.replace(".json", "_index.json"), "w", encoding="utf-8"), indent=1)
	print("écarts en px sur 800 ; surface : triangle pied de lame / milieu du dos / pointe, image 1280×720")
	print("\n".join(report))


if __name__ == "__main__":
	main()
