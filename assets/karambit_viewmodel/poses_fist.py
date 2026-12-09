# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Poses clés du karambit sur la prise de repos R8 et le modèle CGTrader (#695, animations A1).

Usage : uv run assets/karambit_viewmodel/poses_fist.py <rig.json> <knife_points.json> <sortie_frames.json> [pose ...]
  rig.json : dump_rig.luau du viewmodel actuel (repos R8, couteau CGTrader) ;
  knife_points.json : measure_cgtrader_points.py (anneau, pointe, dos, tranchant ; repère de la Handle, échelle réelle).

Différence avec build_poses.py (étapes 4-5, ancienne prise) : le bout de l'avant-bras tient lieu de poing. Le couteau et
l'avant-bras forment donc un bloc rigide, celui du repos validé (R8), sauf pendant les tours autour de l'index où le
couteau tourne autour de l'axe de l'anneau (angle `spin`) devant un poing qui garde sa prise. Une pose = bloc rigide
(6 degrés de liberté) + spin, ajustés par moindres carrés sur : anneau et pointe relevés sur la vidéo, angle de la manche à
l'écran, profondeur de l'anneau (relevée à la largeur du gant), côté où bombe le dos de la lame. Le bras (coude, épaule)
est ensuite cherché hors de l'écran, comme fit_rest.py.
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("build_poses", os.path.join(HERE, "build_poses.py"))
bp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bp)

SCALE = 1.3  # couteau agrandi dans le viewmodel seulement (décision de l'étape 5)
LOWER_PIECE = bp.LOWER_LEN + bp.ARM_WIDTH / 2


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
		self.blade = [s + (e - s) * r / 4 for s, e in zip(self.spine, self.edge) for r in range(5)]
		self.axis = np.array([1.0, 0.0, 0.0])  # axe de l'anneau (épaisseur du couteau)


def spin_about_ring(knife_pts, ang):
	"""Cette méthode permet de donner la matrice (repère de la Handle) qui fait tourner le couteau de `ang` degrés autour de
	l'axe de l'anneau, l'anneau restant au doigt."""
	r = Rotation.from_rotvec(knife_pts.axis * math.radians(ang)).as_matrix()
	return bp.frame(r, knife_pts.ring - r @ knife_pts.ring)


class Fist:
	"""Cette classe permet de résoudre une pose (poing rigide + spin) et de reconstruire couteau et bras."""

	def __init__(self, rig_path, kp):
		"""Cette méthode permet de lire le repos du rig : couteau, avant-bras et prise (avant-bras dans le repère du couteau)."""
		rig = json.load(open(rig_path, encoding="utf-8"))
		self.parts = {k: bp.cf_matrix(v["cf"]) for k, v in rig["parts"].items()}
		self.kp = kp
		self.rest_knife = self.parts["Handle"]
		self.rest_lower = self.parts["RightLowerArm"]
		self.rest_upper = self.parts["RightUpperArm"]
		# le bloc rigide : poing = repère de l'avant-bras ; couteau = poing · G
		self.G = np.linalg.inv(self.rest_lower) @ self.rest_knife
		self.Gi = np.linalg.inv(self.G)
		end = self.rest_lower[:3, 3] - self.rest_lower[:3, 1] * LOWER_PIECE / 2
		self.rest_width = bp.ARM_WIDTH * 1.2 / (2 * bp.ASPECT * -end[2])

	def pieces(self, fist, spin):
		"""Cette méthode permet de donner (couteau, avant-bras) depuis le repère du poing et l'angle de spin."""
		return fist @ self.G @ spin_about_ring(self.kp, spin), fist

	def screen(self, knife, p):
		"""Cette méthode permet de projeter un point du couteau à l'écran (fraction 0..1)."""
		return bp.project(bp.point(knife, p))

	def arm_angle(self, lower):
		"""Cette méthode permet de lire l'angle à l'écran de l'avant-bras, du poing vers le coude (0 = droite, 90 = bas)."""
		end = lower[:3, 3] - lower[:3, 1] * LOWER_PIECE / 2
		a, b = end, end + lower[:3, 1] * 0.6
		if -b[2] < 0.05:
			b = end + lower[:3, 1] * max(0.05, (-end[2] - 0.1))
		qa, qb = bp.project(a) * [16, 9], bp.project(b) * [16, 9]
		return math.degrees(math.atan2(qb[1] - qa[1], qb[0] - qa[0]))

	def arm_penalties(self, lower):
		"""Cette méthode permet de pénaliser un avant-bras qui ne sort pas de l'écran (coude visible), qui passe contre la
		caméra, ou dont le bout (le poing) paraît plus large que celui du repos validé : trois écarts (0 si respecté)."""
		d = lower[:3, 1]
		end = lower[:3, 3] - d * LOWER_PIECE / 2
		elbow = end + d * bp.LOWER_LEN
		pen_elbow = 0.0
		if -elbow[2] > bp.NEAR:
			u, v = bp.project(elbow)
			inside = min(u, 1 - u, v, 1 - v) + 0.12  # coude (et sa demi-section) au moins 0,12 hors du cadre
			pen_elbow = max(0.0, inside) * 10
		clear = bp.camera_distance(end, elbow)
		pen_clear = max(0.0, 0.8 - clear) * 10
		width = bp.ARM_WIDTH * 1.2 / (2 * bp.ASPECT * max(-end[2], 0.05))
		pen_width = max(0.0, width - self.rest_width * 1.1) * 30
		return [pen_elbow, pen_clear, pen_width]

	def bend(self, knife):
		"""Cette méthode permet de dire de quel côté de l'axe anneau → pointe bombe le dos de la lame à l'écran (+1 gauche)."""
		r2, t2, s2 = (self.screen(knife, p) for p in (self.kp.ring, self.kp.tip, self.kp.spine_mid))
		return float(np.sign((t2[0] - r2[0]) * (r2[1] - s2[1]) - (r2[1] - t2[1]) * (s2[0] - r2[0])))

	def solve(self, p, start_fist, spin0=0.0, ref_fist=None):
		"""Cette méthode permet d'ajuster le poing (6 degrés de liberté) et le spin sur les relevés d'une pose ; plusieurs
		départs, garde le meilleur qui respecte le côté du dos. Renvoie (couteau, avant-bras, poing, spin, coût)."""
		free_spin = p.get("spin", False)
		w_arm = p.get("w_arm", 1.0)
		w_tip = p.get("w_tip", 1.0)  # pointe cachée sur la réf. (derrière le poing) : relevé estimé, poids faible
		best = None
		rots =[Rotation.from_matrix(start_fist[:3, :3])]
		rots += list(Rotation.from_matrix(start_fist[:3, :3]) * Rotation.create_group("O"))
		rots += list(Rotation.random(40, random_state=7))
		spins = [spin0] if not free_spin else [spin0 + s for s in (0, 90, 180, 270)]
		ringG = bp.point(self.G, self.kp.ring)
		for r0 in rots:
			for s0 in spins:
				rm = r0.as_matrix()
				fist0 = bp.frame(rm, bp.ray(p["R"]) * p["depth"] - rm @ ringG)

				def unpack(x):
					f = bp.frame(Rotation.from_rotvec(x[:3]).as_matrix(), x[3:6])
					return f, (x[6] if free_spin else spin0)

				def res(x):
					f, s = unpack(x)
					knife, lower = self.pieces(f, s)
					ring3 = bp.point(knife, self.kp.ring)
					tip3 = bp.point(knife, self.kp.tip)
					rq, tq = safe_project(ring3), safe_project(tip3)
					behind = max(0.0, 0.3 + ring3[2]) * 20 + max(0.0, 0.3 + tip3[2]) * 20
					out = [(rq[0] - p["R"][0]) * 16 * 2, (rq[1] - p["R"][1]) * 9 * 2]
					out += [(tq[0] - p["T"][0]) * 16 * 1.5 * w_tip, (tq[1] - p["T"][1]) * 9 * 1.5 * w_tip]
					if "M" in p:  # milieu du dos (bombé de la lame) : fixe le roulis, lame de face ou par la tranche
						mq = safe_project(bp.point(knife, self.kp.spine_mid))
						out += [(mq[0] - p["M"][0]) * 16 * 1.5, (mq[1] - p["M"][1]) * 9 * 1.5]
					else:
						out += [0.0, 0.0]
					da = (self.arm_angle(lower) - p["arm"] + 180) % 360 - 180
					out.append(math.radians(da) * 2 * w_arm)
					out.append((-ring3[2] - p["depth"]) * 0.3)
					out.append(behind)
					out += self.arm_penalties(lower)
					if ref_fist is not None:  # pendant un tour : le poing garde à peu près l'orientation de la pose de départ
						rv = Rotation.from_matrix(ref_fist[:3, :3].T @ f[:3, :3]).as_rotvec()
						out += list(rv * 0.6)
					return out

				x0 = np.concatenate([r0.as_rotvec(), fist0[:3, 3], [s0] if free_spin else []])
				try:
					sol = least_squares(res, x0, max_nfev=400)
				except ValueError:
					continue
				f, s = unpack(sol.x)
				knife, lower = self.pieces(f, s)
				ok = p.get("bend") is None or self.bend(knife) == p["bend"]
				score = sol.cost + self.visual_penalty(knife, lower) + (0 if ok else 0.3)
				if best is None or score < best[0]:
					best = (score, knife, lower, f, s, sol.cost, ok)
		return best[1], best[2], best[3], best[4], best[5], best[6]

	def visual_penalty(self, knife, lower):
		"""Cette méthode permet de départager les ajustements par ce qui se voit : lame cachée par l'avant-bras (sur la réf.
		elle passe toujours devant la manche), avant-bras plus large à l'écran que celui du repos validé, coude ou bras visible."""
		hidden = hidden_blade(knife, lower, self.kp.blade) / len(self.kp.blade)
		wrist = lower[:3, 3] - lower[:3, 1] * LOWER_PIECE / 2
		m = bp.forearm_metrics({"wrist": wrist, "elbow": wrist + lower[:3, 1] * bp.LOWER_LEN, "RightLowerArm": lower})
		width = m["width"] if m else 0.0
		_, defects = place_upper(lower)
		return 4.0 * hidden + 40.0 * max(0.0, width - 0.16) + 1.0 * len(defects)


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


def safe_project(p):
	"""Cette méthode permet de projeter un point à l'écran sans diverger quand il passe derrière la caméra (profondeur
	bornée à 0,3 ; l'écart est pénalisé à part)."""
	q = p.copy()
	q[2] = min(q[2], -0.3)
	return bp.project(q)


def place_upper(lower):
	"""Cette méthode permet de chercher le bras (épaule) pour un avant-bras donné : coude au bout de l'avant-bras, épaule
	hors de l'écran, aucun défaut de ThinArms.check. Renvoie (bras, défauts)."""
	d = lower[:3, 1]
	end = lower[:3, 3] - d * LOWER_PIECE / 2
	elbow = end + d * bp.LOWER_LEN
	why = []
	best = None
	for bend in (60, 40, 80, 100, 30, 20):
		for turn in range(0, 360, 15):
			ref = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
			ref2 = np.cross(d, ref)
			side = ref * math.cos(math.radians(turn)) + ref2 * math.sin(math.radians(turn))
			w = bp.unit(d * math.cos(math.radians(bend)) + side * math.sin(math.radians(bend)))
			cand = bp.arm_from_joints(elbow + w * bp.UPPER_LEN, elbow, end)
			defects = bp.arm_defects(cand)
			if not defects:
				return cand, []
			if best is None or len(defects) < len(best[1]):
				best = (cand, defects)
	return best


# Relevés (vidéo de référence, karambit 5:21-5:38, planches grid.py image par image) : anneau R, pointe T (fraction du
# cadre 16:9), angle de la manche à l'écran (du poing vers le coude), profondeur de l'anneau (studs, d'après la taille du
# gant ; 2,4 au repos), côté du dos (bend), spin libre pendant les tours autour de l'index (`spin`), pose du poing de
# référence pour un tour (`hand`).
REST = {"R": (0.537, 0.765), "T": (0.8458, 0.6954), "arm": 60.0}
TRACKS = {
	"Equip": {  # 331,85 → 332,55 (0,70 s)
		"start": 331.85,
		"poses": [
			("E1", 0.00, dict(arm=68, R=(0.86, 0.52), T=(0.80, 0.98), depth=2.4, bend=-1)),
			("E2", 0.17, dict(arm=57, R=(0.77, 0.52), T=(0.59, 0.11), depth=2.4, bend=-1, spin=True, hand="E1")),
			("E3", 0.23, dict(arm=60, R=(0.83, 0.55), T=(0.68, 0.76), depth=2.4, bend=1, spin=True, hand="E1")),
			("E4", 0.27, dict(arm=60, R=(0.80, 0.58), T=(0.76, 0.97), depth=2.4, bend=-1, spin=True, hand="E1")),
			("E5", 0.45, dict(arm=49, R=(0.70, 0.62), T=(0.88, 0.62), depth=2.4, bend=None, w_tip=0.3)),
			("E6", 0.70, "rest"),
		],
	},
	"Shoot": {  # 333,03 → 333,90 (0,87 s)
		"start": 333.03,
		"poses": [
			("S1", 0.00, "rest"),
			("S2", 0.04, dict(arm=115, R=(0.42, 0.66), T=(0.24, 0.53), depth=3.6, bend=1)),
			("S3", 0.10, dict(arm=108, R=(0.72, 0.62), T=(0.52, 0.45), depth=3.6, bend=1, w_arm=0.5)),
			("S3b", 0.13, dict(arm=100, R=(0.90, 0.62), T=(0.74, 0.44), depth=3.6, bend=1, w_arm=0.5)),
			("S5", 0.60, dict(arm=40, R=(0.80, 0.98), T=(0.95, 0.93), depth=2.6, bend=-1, w_tip=0.3)),
			("S6", 0.70, dict(arm=45, R=(0.62, 0.82), T=(0.90, 0.74), depth=2.5, bend=-1)),
		],
	},
	"Shoot2": {  # 334,23 → 335,00 (0,77 s)
		"start": 334.23,
		"poses": [
			("T1", 0.00, "rest"),
			("T2", 0.04, dict(arm=20, R=(0.58, 0.62), T=(0.665, 0.39), M=(0.725, 0.47), depth=3.4, bend=None, w_arm=0.5)),
			("T3", 0.10, dict(arm=15, R=(0.37, 0.64), T=(0.42, 0.40), M=(0.47, 0.47), depth=3.4, bend=None, w_arm=0.5)),
			("T5", 0.60, dict(arm=40, R=(0.52, 0.94), T=(0.72, 0.90), depth=2.6, bend=-1, w_tip=0.3)),
			("T6", 0.67, dict(arm=45, R=(0.54, 0.86), T=(0.80, 0.80), depth=2.5, bend=-1, w_tip=0.3)),
		],
	},
	"Stab": {  # 335,50 → 336,57 (1,07 s) : creux vers le bas, crochet montant qui sort par le haut, redescente
		"start": 335.50,
		"poses": [
			("K1", 0.00, "rest"),
			("K1b", 0.03, dict(arm=60, R=(0.62, 0.86), T=(0.86, 0.85), depth=2.8, bend=-1)),
			("K2", 0.13, dict(arm=60, R=(0.72, 0.78), T=(0.70, 0.62), depth=2.6, bend=-1)),
			("K3", 0.17, dict(arm=55, R=(0.66, 0.04), T=(0.55, 0.26), depth=3.0, bend=1)),
			("K4", 0.35, dict(arm=70, R=(0.82, -0.06), T=(0.72, 0.06), depth=3.0, bend=1, w_tip=0.5)),
			("K5", 0.67, dict(arm=73, R=(0.76, 0.50), T=(0.80, 0.20), depth=2.6, bend=-1)),
			("K6", 0.80, dict(arm=60, R=(0.73, 0.72), T=(0.67, 0.60), depth=2.5, bend=None)),
		],
	},
	"Inspect": {  # 321,88 → 329,57 (7,69 s)
		"start": 321.88,
		"poses": [
			("I1", 0.00, "rest"),
			("I2", 0.12, dict(arm=20, R=(0.58, 0.86), T=(0.70, 0.95), depth=2.4, bend=1)),
			("I3", 0.24, dict(arm=49, R=(0.68, 0.66), T=(0.58, 0.95), depth=2.4, bend=1)),
			("I4", 0.40, dict(arm=53, R=(0.74, 0.55), T=(0.97, 0.19), M=(0.89, 0.28), depth=2.4, bend=None, spin=True, hand="I3")),
			("I5", 0.50, dict(arm=53, R=(0.74, 0.52), T=(0.935, 0.42), M=(0.87, 0.375), depth=2.4, bend=None, spin=True, hand="I3")),
			("I6", 1.02, dict(arm=55, R=(0.66, 0.42), T=(0.48, 0.92), depth=2.3, bend=1)),
			("I7", 6.97, dict(arm=59, R=(0.77, 0.52), T=(0.69, 0.95), depth=2.4, bend=-1)),
			("I8", 7.25, dict(arm=66, R=(0.75, 0.48), T=(0.64, 0.12), depth=2.4, bend=-1, spin=True, hand="I7")),
			("I9", 7.35, dict(arm=66, R=(0.80, 0.48), T=(0.72, 0.90), depth=2.4, bend=-1, spin=True, hand="I7")),
		],
	},
}


def main():
	"""Cette méthode permet de résoudre toutes les poses, d'écrire le JSON de rendu (repère caméra) et le rapport."""
	sys.stdout.reconfigure(encoding="utf-8")
	rig_path, kp_path, out = sys.argv[1:4]
	only = set(sys.argv[4:])
	kp = Knife(kp_path)
	fist = Fist(rig_path, kp)
	rk = fist.rest_knife
	rest_depth = -bp.point(rk, kp.ring)[2]
	print(f"repos : anneau {np.round(fist.screen(rk, kp.ring), 3)} pointe {np.round(fist.screen(rk, kp.tip), 3)} "
		f"profondeur anneau {rest_depth:.2f} ; manche {fist.arm_angle(fist.rest_lower):.0f}° ; dos {fist.bend(rk):+.0f}")
	frames, index, solved = {}, {}, {}
	report = ["| pose | anneau (px/800) | pointe (px/800) | manche (relevé) | profondeur (relevé) | spin | dos | bras | largeur avant-bras | lame cachée |", "|---|---|---|---|---|---|---|---|---|---|"]
	for track, spec in TRACKS.items():
		index[track] = []
		for pid, t, p in spec["poses"]:
			index[track].append((pid, spec["start"] + t))
			if only and pid not in only:
				continue
			if p == "rest":
				knife, lower, f, s = rk, fist.rest_lower, fist.rest_lower, 0.0
				arm = {"RightUpperArm": fist.rest_upper, "RightLowerArm": lower}
				defects, ok = [], True
				p = dict(REST, depth=rest_depth)
			else:
				ref = solved.get(p.get("hand"))
				start = ref[2] if ref is not None else fist.rest_lower
				knife, lower, f, s, cost, ok = fist.solve(p, start, ref[3] if ref is not None else 0.0, ref[2] if ref is not None else None)
				arm, defects = place_upper(lower)
			solved[pid] = (knife, lower, f, s)
			rq, tq = fist.screen(knife, kp.ring), fist.screen(knife, kp.tip)
			er = np.linalg.norm((rq - np.array(p["R"])) * [800, 450])
			et = np.linalg.norm((tq - np.array(p["T"])) * [800, 450])
			m = bp.forearm_metrics({"wrist": lower[:3, 3] - lower[:3, 1] * LOWER_PIECE / 2, "elbow": lower[:3, 3] + lower[:3, 1] * (LOWER_PIECE / 2 - bp.ARM_WIDTH / 2), "RightLowerArm": lower})
			width = f"{m['width']:.3f}" if m else "poing hors cadre"
			report.append(f"| {track} {pid} | {er:.0f} | {et:.0f} | {fist.arm_angle(lower):.0f}° ({p['arm']:.0f}°) | {-bp.point(knife, kp.ring)[2]:.2f} ({p['depth']:.1f}) | {s:.0f}° | {fist.bend(knife):+.0f} ({p.get('bend')}) {'' if ok else '**côté du dos faux**'} | {', '.join(defects) or 'ok'} | {width} | {hidden_blade(knife, lower, kp.blade) / len(kp.blade):.0%} |")
			hand = lower.copy()
			hand[:3, 3] = lower[:3, 3] - lower[:3, 1] * (LOWER_PIECE / 2 - bp.HAND_SIZE / 2)
			frames[f"{track}_{pid}"] = {"Handle": bp.cf_list(knife), "RightLowerArm": bp.cf_list(lower), "RightUpperArm": bp.cf_list(arm["RightUpperArm"]), "RightHand": bp.cf_list(hand)}
	json.dump(frames, open(out, "w", encoding="utf-8"), indent=1)
	json.dump(index, open(out.replace(".json", "_index.json"), "w", encoding="utf-8"), indent=1)
	print("\n".join(report))


if __name__ == "__main__":
	main()
