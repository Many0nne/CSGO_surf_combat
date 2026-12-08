# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Pose de repos du karambit (#695, étape R4) calée sur la référence (CS:GO, 5:33) : le couteau seul, puis le bras.

Usage :
  uv run assets/karambit_viewmodel/fit_rest.py <rig.json> <sortie.json> [echelle=1.3]
  uv run assets/karambit_viewmodel/fit_rest.py --mesure <pose.json> [echelle=1.3]   (mesures d'une pose existante)

- Temps 1, couteau seul : position et orientation (6 degrés de liberté) ajustées par moindres carrés sur tout ce qui se
  voit du couteau sur la réf. : centre de l'anneau, ergot arrière de l'anneau, aspect de l'anneau (vu presque par la
  tranche), tranchant et dos au pied et au milieu de la lame, pointe. Poids fort sur l'anneau et sur la lame à la fois :
  l'anneau fixe l'axe du manche, la lame son orientation. Aucun terme ne vient du bras.
- Temps 2, le bras, couteau figé : le manche traverse le dernier tronçon de l'avant-bras, côté haut de la section
  (phalanges), le bout du bras à ≤ 0,45 stud de l'axe du manche ; l'avant-bras part du poing de la réf. selon l'angle
  de la manche (≈ 45°, vers le bas à droite) ; coude et épaule hors de l'écran (ThinArms.check). La lame cachée ne
  vient qu'après.
- Perspective : la référence est rendue au FOV du viewmodel de CS:GO (≈ 46,8° en vertical), le jeu à 90° ; on cale la
  silhouette à l'écran au FOV du jeu. Agrandir tout le viewmodel autour de la caméra ne change pas l'image (cf. R2).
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
spec = importlib.util.spec_from_file_location("build_poses", os.path.join(HERE, "build_poses.py"))
bp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bp)

MEASURE_ONLY = len(sys.argv) > 1 and sys.argv[1] == "--mesure"
SCALE = float(sys.argv[3]) if len(sys.argv) > 3 else 1.3
CENTER_IN = (-0.96, 0.8208)  # centre des plaquettes (pouces, profil du modèle) = origine de la Handle


def model_point(y, z):
	"""Cette méthode permet de convertir un point du profil du modèle (pouces, y vers la pointe, z vers le dos) en point du
	repère de la Handle (studs, -Z vers la lame, +Y vers le dos), à l'échelle du viewmodel."""
	return np.array([0.0, (z - CENTER_IN[1]) * 0.3125, -(y - CENTER_IN[0]) * 0.3125]) * SCALE


# Profil de la lame (build_karambit.py, pouces) : dos et tranchant, du pied de la lame à la pointe.
TIP_IN = (3.48, -1.50)
SPINE_IN = [(1.09, 1.26), (1.35, 1.20), (1.77, 1.05), (2.21, 0.81), (2.59, 0.51), (2.84, 0.24), (3.13, -0.18), (3.31, -0.57), (3.44, -1.06), TIP_IN]
EDGE_IN = [(0.68, 0.11), (0.89, 0.13), (1.23, 0.13), (1.50, 0.10), (2.00, -0.04), (2.49, -0.28), (2.81, -0.53), (3.12, -0.85), (3.38, -1.26), TIP_IN]
RING_IN = (-2.625, 0.145)
SPUR_IN = (-3.46, 0.12)  # ergot en lobe à l'arrière de l'anneau
GUARD_IN = (0.40, 0.60)  # bout du manche côté lame (garde)
RING_RADIUS_IN = 0.62  # rayon moyen de l'anneau (pouces)

# Relevés sur la référence au repos (5:33, cadre 16:9, grilles agrandies ref_grid*.png), poids de chaque point. Sur cette
# vue, le tranchant (filet brillant) est en haut, le dos en bas ; l'anneau est vu presque par la tranche, son ergot
# pointe en haut à gauche.
POINTS = {
	"anneau": (model_point(*RING_IN), (0.537, 0.765), 2.0),
	"ergot": (model_point(*SPUR_IN), (0.5195, 0.750), 2.0),
	"tranchant_pied": (model_point(0.68, 0.11), (0.7383, 0.7778), 1.5),
	"dos_pied": (model_point(1.09, 1.26), (0.7708, 0.8540), 1.5),
	"tranchant_milieu": (model_point(2.49, -0.28), (0.8029, 0.7588), 1.5),
	"dos_milieu": (model_point(2.59, 0.51), (0.8229, 0.8125), 1.5),
	"pointe": (model_point(*TIP_IN), (0.8458, 0.6954), 1.5),
}
RING_ASPECT = 0.6  # petit axe / grand axe de l'anneau à l'écran sur la réf.
FIST_TARGET = (0.629, 0.759)  # centre du poing (gant) sur la réf., fraction de l'écran
ARM_ANGLE = 45.0  # axe de la manche à l'écran, du poing vers le coude (0 = droite, 90 = bas) : réf. 5:33
GRIP_UP = 0.28  # décalage du manche au-dessus de l'axe du bras (studs ; demi-section 0,425 moins l'épaisseur du manche)
GRIP_FROM_END = 0.30  # distance du bout du bras à l'endroit où le manche le traverse, le long de l'axe (studs)
ROUND = 0.08
LOWER_PIECE = bp.LOWER_LEN + bp.ARM_WIDTH / 2  # longueur de la pièce RightLowerArm (déborde d'une demi-section au coude)


def resample(poly, n):
	"""Cette méthode permet de rééchantillonner une polyligne 2D en n points également espacés en longueur."""
	p = np.array(poly, dtype=float)
	seg = np.linalg.norm(np.diff(p, axis=0), axis=1)
	s = np.concatenate([[0], np.cumsum(seg)])
	t = np.linspace(0, s[-1], n)
	return np.column_stack([np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1])])


def blade_samples(n=24, rows=6):
	"""Cette méthode permet d'échantillonner toute la surface de la lame (du pied à la pointe, du tranchant au dos)."""
	e, s = resample(EDGE_IN, n), resample(SPINE_IN, n)
	return [model_point(*(e[i] + (s[i] - e[i]) * r / (rows - 1))) for i in range(n) for r in range(rows)]


BLADE = blade_samples()


def ring_aspect(rot, pos):
	"""Cette méthode permet de mesurer l'aspect de l'anneau à l'écran (petit axe / grand axe de son ellipse projetée)."""
	pts = []
	for k in range(16):
		a = 2 * math.pi * k / 16
		local = model_point(RING_IN[0] + RING_RADIUS_IN * math.cos(a), RING_IN[1] + RING_RADIUS_IN * math.sin(a))
		pts.append(bp.project(rot @ local + pos) * [16, 9])
	pts = np.array(pts) - np.mean(pts, axis=0)
	sv = np.linalg.svd(pts, compute_uv=False)
	return float(sv[1] / max(sv[0], 1e-9))


def residuals(x):
	"""Cette méthode permet de calculer les écarts à l'écran (unités du cadre 16:9 : largeur 16, hauteur 9), pondérés, de
	l'anneau, de son ergot et des points de la lame, plus l'écart d'aspect de l'anneau."""
	rot = Rotation.from_rotvec(x[:3]).as_matrix()
	out = [(ring_aspect(rot, x[3:]) - RING_ASPECT) * 3.0]
	for p, target, w in POINTS.values():
		q3 = rot @ p + x[3:]
		if -q3[2] < 0.05:
			out += [10.0, 10.0]
			continue
		q = bp.project(q3)
		out += [(q[0] - target[0]) * 16 * w, (q[1] - target[1]) * 9 * w]
	return out


def fit_knife(init):
	"""Cette méthode permet d'ajuster la pose du couteau seul (plusieurs départs, garde la meilleure)."""
	best = None
	for flip in (0, 1):
		for roll in (0, 90, 180, 270):
			for depth in (2.0, 3.0, 4.0):
				r0 = Rotation.from_matrix(init[:3, :3]) * Rotation.from_euler("z", roll, degrees=True) * Rotation.from_euler("y", 180 * flip, degrees=True)
				p0 = init[:3, 3] / max(-init[2, 3], 0.1) * depth
				res = least_squares(residuals, np.concatenate([r0.as_rotvec(), p0]))
				if best is None or res.cost < best.cost:
					best = res
	rot = Rotation.from_rotvec(best.x[:3]).as_matrix()
	return bp.frame(rot, best.x[3:]), best


def screen_angle(a, b):
	"""Cette méthode permet de lire l'angle à l'écran (degrés, 0 = droite, 90 = bas) du segment a → b (cadre 16:9)."""
	qa, qb = bp.project(a) * [16, 9], bp.project(b) * [16, 9]
	return math.degrees(math.atan2(qb[1] - qa[1], qb[0] - qa[0]))


def lower_frame(d, h, end):
	"""Cette méthode permet de construire le repère de la pièce d'avant-bras depuis son bout (Y du poing vers le coude, une
	diagonale de la section le long du manche) : la pièce part du bout et file vers le coude."""
	y = bp.unit(d)
	hx = bp.unit(h - y * (h @ y))
	x_axis = bp.unit(Rotation.from_rotvec(y * math.radians(45)).as_matrix() @ hx)
	z_axis = np.cross(x_axis, y)
	return bp.frame(np.column_stack([x_axis, y, z_axis]), end + y * LOWER_PIECE / 2)


def hidden_points(knife, lo, pts=None, offscreen=True):
	"""Cette méthode permet de compter les points (par défaut ceux de la lame) cachés par l'avant-bras : rayon caméra →
	point, coupé par la boîte de l'avant-bras avant d'atteindre le point (méthode des dalles), ou point hors de l'image."""
	half = np.array([bp.ARM_WIDTH / 2, LOWER_PIECE / 2, bp.ARM_WIDTH / 2])
	rot, c = lo[:3, :3], lo[:3, 3]
	n = 0
	for b in BLADE if pts is None else pts:
		p = bp.point(knife, b)
		if not bp.visible(p):
			n += 1 if offscreen else 0
			continue
		o = rot.T @ (-c)  # caméra dans le repère de la boîte
		dv = rot.T @ p  # direction (le point est atteint à t = 1)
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


def handle_axis(knife):
	"""Cette méthode permet de donner l'axe du manche (centre de l'anneau, direction vers la garde) dans le repère caméra."""
	ring, guard = bp.point(knife, model_point(*RING_IN)), bp.point(knife, model_point(*GUARD_IN))
	return ring, guard, bp.unit(guard - ring)


def end_to_handle(knife, lo):
	"""Cette méthode permet de mesurer la distance du centre du bout de l'avant-bras à l'axe du manche (studs)."""
	ring, _, h = handle_axis(knife)
	end = lo[:3, 3] - lo[:3, 1] * LOWER_PIECE / 2
	v = end - ring
	return float(np.linalg.norm(v - h * (v @ h)))


def place_arm(knife):
	"""Cette méthode permet de poser l'avant-bras, couteau figé : manche à travers le bout du bras, côté phalanges ; bras à
	l'angle de la manche depuis le poing de la réf. ; coude et épaule hors de l'écran ; puis le moins de lame cachée.
	Renvoie (bras, mesures) ou (None, raison)."""
	ring, guard, h = handle_axis(knife)
	cands = []
	for s in np.linspace(0.0, 1.0, 21):  # point du manche serré : 0 = centre de l'anneau, 1 = garde
		c = ring + (guard - ring) * s
		for az in range(0, 360, 3):
			for el in range(3, 88, 3):  # el : inclinaison vers la caméra (le coude vient vers la caméra)
				d = np.array([math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el))])
				if abs(d @ h) > 0.7:  # le poing serre le manche en travers, pas dans son axe
					continue
				up = np.array([0.0, 1.0, 0.0]) - d * d[1]
				if np.linalg.norm(up) < 0.2:
					continue
				up = bp.unit(up - h * (up @ h))  # côté phalanges : vers le haut de l'écran, perpendiculaire au manche
				axis_pt = c - up * GRIP_UP
				end = axis_pt - d * GRIP_FROM_END
				aerr = abs((screen_angle(end, end + d * 0.3) - ARM_ANGLE + 180) % 360 - 180)
				if aerr > 4:
					continue
				f = bp.project(end + d * GRIP_FROM_END)
				ferr = math.hypot((f[0] - FIST_TARGET[0]) * 16 / 9, f[1] - FIST_TARGET[1])
				cands.append((aerr / 2 + ferr / 0.015, s, d, end, aerr, ferr))
	cands.sort(key=lambda q: q[0])
	why = "aucun candidat"
	for cost, s, d, end, aerr, ferr in cands[:1500]:
		lo = lower_frame(d, h, end)
		hid = hidden_points(knife, lo)
		elbow = end + d * bp.LOWER_LEN
		arm = None
		for bend in (60, 40, 80, 100, 30):
			for turn in range(0, 360, 15):
				ref = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
				ref2 = np.cross(d, ref)
				side = ref * math.cos(math.radians(turn)) + ref2 * math.sin(math.radians(turn))
				w = bp.unit(d * math.cos(math.radians(bend)) + side * math.sin(math.radians(bend)))
				cand = bp.arm_from_joints(elbow + w * bp.UPPER_LEN, elbow, end)
				defects = bp.arm_defects(cand)
				if not defects:
					arm = cand
					break
				why = ", ".join(defects)
			if arm:
				break
		if arm is None:
			continue
		m = bp.forearm_metrics(arm)
		if m and m["width"] > 0.137 * 1.05:
			why = f"avant-bras trop large ({m['width']:.3f})"
			continue
		cost2 = cost + hid / len(BLADE) * 10  # lame cachée : dernière priorité
		cands_ok = (cost2, s, d, end, aerr, ferr, hid, arm, lo, m)
		return finish_arm(knife, cands_ok)
	return None, why


def finish_arm(knife, c):
	"""Cette méthode permet de compléter le bras retenu (pièces finales) et ses mesures."""
	cost, s, d, end, aerr, ferr, hid, arm, lo, m = c
	arm["RightLowerArm"] = lo
	arm["RightHand"] = bp.frame(lo[:3, :3], end + d * bp.HAND_SIZE / 2)
	ring, _, _ = handle_axis(knife)
	tip = bp.point(knife, model_point(*TIP_IN))
	info = {
		"s": s,
		"fist": bp.project(end + d * GRIP_FROM_END),
		"angle_bras": screen_angle(end, end + d * 0.3),
		"lame_cachee": hid / len(BLADE),
		"bout_manche": end_to_handle(knife, lo),
		"mesures": m,
		"prof_max": float(max(-tip[2], -ring[2], -end[2])),
	}
	return arm, info


def knife_report(knife):
	"""Cette méthode permet de mesurer le couteau à l'écran : écarts aux relevés, anneau (centre, aspect), axe du manche,
	corde de la lame."""
	errs = {}
	for name, (p, target, _) in POINTS.items():
		q = bp.project(bp.point(knife, p))
		errs[name] = round(float(np.linalg.norm((q - np.array(target)) * [960, 540])), 1)
	ring, _, _ = handle_axis(knife)
	e, s = resample(EDGE_IN, 24), resample(SPINE_IN, 24)
	foot = bp.point(knife, model_point(*((e[0] + s[0]) / 2)))
	tip = bp.point(knife, model_point(*TIP_IN))
	pf, pt = bp.project(foot) * [1920, 1080], bp.project(tip) * [1920, 1080]
	chord = math.degrees(math.atan2(-(pt[1] - pf[1]), pt[0] - pf[0]))
	pr = bp.project(ring) * [1920, 1080]
	handle = math.degrees(math.atan2(-(pf[1] - pr[1]), pf[0] - pr[0]))
	return errs, bp.project(ring), ring_aspect(knife[:3, :3], knife[:3, 3]), handle, chord, float(-ring[2])


def print_knife(knife):
	"""Cette méthode permet d'afficher le rapport du couteau, avec les valeurs de la réf."""
	errs, rc, asp, handle, chord, depth = knife_report(knife)
	print(f"écarts aux relevés (px sur 960) : {errs}")
	print(f"anneau : centre x {rc[0]:.3f} / y {rc[1]:.3f} (réf. 0.537 / 0.765), aspect {asp:.2f} (réf. {RING_ASPECT}), à {depth:.2f} studs")
	print(f"axe du manche anneau → pied de lame : {handle:.0f}° (réf. -7°) ; corde de la lame : {chord:.0f}° (réf. 37°)")


def main():
	"""Cette méthode permet de caler le couteau seul puis le bras, et d'écrire les CFrames (repère caméra) et un rapport."""
	sys.stdout.reconfigure(encoding="utf-8")
	if MEASURE_ONLY:
		P = {k: bp.cf_matrix(v) for k, v in json.load(open(sys.argv[2], encoding="utf-8"))["parts"].items()}
		print_knife(P["Handle"])
		print(f"bout du bras → axe du manche : {end_to_handle(P['Handle'], P['RightLowerArm']):.2f} stud")
		return
	rig = bp.Rig(sys.argv[1])
	knife, _ = fit_knife(rig.parts["Handle"])
	print("— temps 1 : couteau seul")
	print_knife(knife)
	arm, info = place_arm(knife)
	parts = {"Handle": bp.cf_list(knife)}
	if arm is None:
		print(f"— temps 2 : aucun bras valide ({info})")
	else:
		parts.update({k: bp.cf_list(arm[k]) for k in ("RightUpperArm", "RightLowerArm", "RightHand")})
		f, m = info["fist"], info["mesures"]
		print("— temps 2 : bras, couteau figé")
		print(f"poing (où le manche traverse le bras) : x {f[0]:.3f} / y {f[1]:.3f} (réf. {FIST_TARGET[0]} / {FIST_TARGET[1]}), à {info['s']:.2f} de l'anneau vers la garde")
		print(f"bout du bras → axe du manche : {info['bout_manche']:.2f} stud (≤ 0,45) ; manche à {GRIP_UP} au-dessus de l'axe du bras")
		print(f"axe de l'avant-bras {info['angle_bras']:.0f}° (réf. {ARM_ANGLE:.0f}°) ; lame cachée {info['lame_cachee']:.0%}")
		if m:
			print(f"avant-bras : largeur {m['width']:.3f} de l'écran, poignet à {m['wrist_dist']:.2f} studs, défauts {bp.arm_defects(arm)}")
		print(f"profondeur max du viewmodel devant la caméra {info['prof_max']:.2f} studs")
	json.dump({"parts": parts, "scale": SCALE}, open(sys.argv[2], "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
	main()
