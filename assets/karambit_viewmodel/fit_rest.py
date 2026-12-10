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
- Temps 2, le bras, couteau figé : section à plat, le manche (plaquettes comprises) entièrement dans le dernier tronçon
  de l'avant-bras, le bras au plus 0,15 stud au-dessus du dos du manche, le bout à ≤ 0,45 stud de l'axe du manche ; l'avant-bras part du poing de la réf. selon l'angle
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
ARM_ANGLE = float(os.environ.get("KARAMBIT_ARM_ANGLE", "45"))  # axe de la manche à l'écran (0 = droite, 90 = bas) : réf. 5:33
MAX_OVER_PX = float(os.environ.get("KARAMBIT_MAX_OVER_PX", "1e9"))  # dépassement du bras au-dessus du dos du manche, px sur 1920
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


def lower_frame(d, h, end, up=None):
	"""Cette méthode permet de construire le repère de la pièce d'avant-bras depuis son bout (Y du poing vers le coude) :
	section à plat, une face le long du manche et une face vers le haut (côté phalanges)."""
	y = bp.unit(d)
	hx = bp.unit(h - y * (h @ y))
	z_axis = np.cross(hx, y)
	if up is not None and z_axis @ up < 0:
		hx, z_axis = -hx, -z_axis
	return bp.frame(np.column_stack([hx, y, z_axis]), end + y * LOWER_PIECE / 2)


# Manche (plaquettes comprises, anneau exclu) : dos et ventre du profil (build_karambit.py), échantillonnés avec
# l'épaisseur des plaquettes. L'avant-bras doit tout couvrir ; seuls l'anneau à gauche et la lame à droite dépassent.
BACK_IN = [(-2.15, 1.17), (-1.85, 1.28), (-1.40, 1.40), (-1.00, 1.46), (-0.60, 1.49), (-0.32, 1.49), (-0.18, 1.39), (0.00, 1.32), (0.30, 1.28), (0.55, 1.29)]
BELLY_IN = [(0.41, 0.02), (0.37, 0.22), (0.29, 0.41), (0.15, 0.53), (-0.04, 0.61), (-0.26, 0.58), (-0.41, 0.49), (-0.50, 0.38), (-0.64, 0.46), (-0.87, 0.49), (-1.12, 0.42), (-1.34, 0.25), (-1.56, 0.31), (-1.74, 0.28), (-1.89, 0.18), (-1.99, 0.05), (-2.05, -0.10)]
SCALE_HALF = 0.24 * 0.3125 * SCALE  # demi-épaisseur du manche avec plaquettes (studs)


def grip_samples(n=16, rows=4):
	"""Cette méthode permet d'échantillonner le manche (du dos au ventre, des deux faces des plaquettes)."""
	b, v = resample(BACK_IN, n), resample(BELLY_IN[::-1], n)
	out = []
	for i in range(n):
		for r in range(rows):
			q = model_point(*(b[i] + (v[i] - b[i]) * r / (rows - 1)))
			out += [q + np.array([sx * SCALE_HALF, 0.0, 0.0]) for sx in (-1, 1)]
	return out


GRIP = grip_samples()
BACK_PTS = [model_point(*q) for q in resample(BACK_IN, 16)]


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


def protrusion(knife, lo):
	"""Cette méthode permet de mesurer de combien le bout de l'avant-bras monte au-dessus du dos du manche à l'écran
	(px sur une image de 1920 de large), au-dessus de la partie du manche qu'il recouvre."""
	back2d = np.array([bp.project(bp.point(knife, q)) * [1920, 1080] for q in BACK_PTS])
	half = np.array([bp.ARM_WIDTH / 2, LOWER_PIECE / 2, bp.ARM_WIDTH / 2])
	worst = 0.0
	for sx in (-1, 1):
		for sz in (-1, 1):
			for t in np.linspace(-1, -0.6, 5):
				p = bp.point(lo, np.array([sx, t, sz]) * half)
				if -p[2] < 0.1:
					continue
				q = bp.project(p) * [1920, 1080]
				if back2d[:, 0].min() <= q[0] <= back2d[:, 0].max():
					worst = max(worst, float(back2d[int(np.argmin(np.abs(back2d[:, 0] - q[0]))), 1] - q[1]))
	return worst


def place_arm(knife):
	"""Cette méthode permet de poser l'avant-bras, couteau figé : manche entièrement dans le bout du bras (section à plat),
	bout du bras au plus 0,15 stud au-dessus du dos du manche ; bras à l'angle de la manche depuis le poing de la réf. ;
	coude et épaule hors de l'écran ; puis le moins de lame cachée. Renvoie (bras, mesures) ou (None, raison)."""
	ring, guard, h = handle_axis(knife)
	cands = []
	for s_ in np.linspace(0.2, 0.8, 13):  # point du manche serré : 0 = centre de l'anneau, 1 = garde
		c = ring + (guard - ring) * s_
		for az in range(0, 360, 3):
			for el in range(3, 88, 3):  # el : inclinaison vers la caméra (le coude vient vers la caméra)
				d = np.array([math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el))])
				if abs(d @ h) > 0.7:  # le poing serre le manche en travers, pas dans son axe
					continue
				aerr = abs((screen_angle(c, c + d * 0.3) - ARM_ANGLE + 180) % 360 - 180)
				if aerr > 15:  # filtre large : l'angle final se mesure sur l'avant-bras visible
					continue
				f = bp.project(c)
				ferr = math.hypot((f[0] - FIST_TARGET[0]) * 16 / 9, f[1] - FIST_TARGET[1])
				cands.append((aerr / 2 + ferr / 0.015, s_, d, c, aerr, ferr))
	cands.sort(key=lambda q: q[0])
	why = "aucun candidat"
	# couverture du manche d'abord (le plus haut possible), puis le coût (angle, poing) : on garde le meilleur parmi les
	# premiers candidats qui passent le solveur des bras fins
	scored = []
	for cost, s_, d, c, aerr, ferr in cands[:1500]:
		hx = bp.unit(h - d * (h @ d))
		up = np.cross(hx, d)
		if up[1] < 0:
			up = -up
		spine = max(bp.point(knife, q) @ up for q in BACK_PTS)
		for over in (0.05, 0.10, 0.15):  # bout du bras au-dessus du dos du manche (≤ 0,15)
			axis_pt = c + up * (spine + over - bp.ARM_WIDTH / 2 - c @ up)
			for back in (0.1, 0.2, 0.3, 0.4, 0.5):  # recul du manche dans le bras, depuis le bout
				end = axis_pt - d * back
				lo = lower_frame(d, h, end, up)
				if protrusion(knife, lo) > MAX_OVER_PX:
					continue
				cov = hidden_points(knife, lo, GRIP, offscreen=False) / len(GRIP)
				scored.append((-round(cov, 2), cost + over, s_, d, c, aerr, ferr, over, back, end, lo, cov))
	scored.sort(key=lambda q: (q[0], q[1]))
	for _, cost, s_, d, c, aerr, ferr, over, back, end, lo, cov in scored[:2500]:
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
		if not m or abs((m["angle"] - ARM_ANGLE + 180) % 360 - 180) > 3:
			why = "axe de l'avant-bras visible hors de l'angle visé"
			continue
		if arm["elbow"][2] < -bp.NEAR and bp.project(arm["elbow"])[0] < 1.0:
			why = "coude pas hors écran à droite"
			continue
		if m and m["width"] > 0.137 * 1.05:
			why = f"avant-bras trop large ({m['width']:.3f})"
			continue
		arm, info = finish_arm(knife, (cost, s_, d, end, aerr, ferr, hid, arm, lo, m))
		info["fist"] = bp.project(c)
		info["depasse"] = over
		info["recul"] = back
		info["couvert"] = cov
		info["depasse_px"] = protrusion(knife, lo)
		return arm, info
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
		print(f"bout du bras → axe du manche : {info['bout_manche']:.2f} stud (≤ 0,45) ; bras {info['depasse']:.2f} au-dessus du dos du manche, manche traversé à {info['recul']:.2f} du bout")
		print(f"manche couvert : {info['couvert']:.0%} ; bout du bras au-dessus du dos du manche à l'écran : {info['depasse_px']:.0f} px sur 1920")
		print(f"axe de l'avant-bras {info['angle_bras']:.0f}° (réf. {ARM_ANGLE:.0f}°) ; lame cachée {info['lame_cachee']:.0%}")
		if m:
			print(f"avant-bras : largeur {m['width']:.3f} de l'écran, poignet à {m['wrist_dist']:.2f} studs, défauts {bp.arm_defects(arm)}")
		print(f"profondeur max du viewmodel devant la caméra {info['prof_max']:.2f} studs")
	json.dump({"parts": parts, "scale": SCALE}, open(sys.argv[2], "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
	main()
