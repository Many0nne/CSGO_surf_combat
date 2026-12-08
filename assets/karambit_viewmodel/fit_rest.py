# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Pose de repos du karambit (#695, étape R3) calée sur la référence (CS:GO, 5:33) : la lame, puis le poing.

Usage : uv run assets/karambit_viewmodel/fit_rest.py <rig.json> <sortie.json> [echelle=1.3] [ecart_degres=35]

- Couteau : position et orientation (6 degrés de liberté) ajustées par moindres carrés sur 5 points de la lame relevés à
  l'écran (tranchant et dos au pied de la lame, tranchant et dos au milieu, pointe) : orientation de la lame et plat
  visible fixés par la lame seule. L'anneau n'est plus un critère (le poing peut le cacher).
- Avant-bras : son bout (le « poing ») serre le manche ; on choisit où le long du manche (de l'anneau vers la garde) et
  l'axe du bras (écart permis à la perpendiculaire du manche), par ordre de priorité : aucune partie de la lame cachée
  (lancer de rayons exact contre la boîte de l'avant-bras), coude et épaule hors de l'écran (ThinArms.check), angle de
  la manche à l'écran ≈ 45°, centre du poing sur celui de la réf.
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

SCALE = float(sys.argv[3]) if len(sys.argv) > 3 else 1.3
DEVIATION = float(sys.argv[4]) if len(sys.argv) > 4 else 35.0  # écart permis à la perpendiculaire du manche (degrés)
CENTER_IN = (-0.96, 0.8208)  # centre des plaquettes (pouces, profil du modèle) = origine de la Handle


def model_point(y, z):
	"""Cette méthode permet de convertir un point du profil du modèle (pouces, y vers la pointe, z vers le dos) en point du
	repère de la Handle (studs, -Z vers la lame, +Y vers le dos), à l'échelle du viewmodel."""
	return np.array([0.0, (z - CENTER_IN[1]) * 0.3125, -(y - CENTER_IN[0]) * 0.3125]) * SCALE


# Profil de la lame (build_karambit.py, pouces) : dos et tranchant, du pied de la lame à la pointe.
TIP_IN = (3.48, -1.50)
SPINE_IN = [(1.09, 1.26), (1.35, 1.20), (1.77, 1.05), (2.21, 0.81), (2.59, 0.51), (2.84, 0.24), (3.13, -0.18), (3.31, -0.57), (3.44, -1.06), TIP_IN]
EDGE_IN = [(0.68, 0.11), (0.89, 0.13), (1.23, 0.13), (1.50, 0.10), (2.00, -0.04), (2.49, -0.28), (2.81, -0.53), (3.12, -0.85), (3.38, -1.26), TIP_IN]

# Points de la lame relevés sur la référence au repos (5:33, cadre 16:9, grille agrandie ×2 : ref_grid.png). Sur cette
# vue, le tranchant (filet brillant) est en haut, le dos en bas ; milieux pris à la même fraction de longueur que sur
# le modèle (54 % du tranchant, 43 % du dos).
POINTS = {
	"tranchant_pied": (model_point(0.68, 0.11), (0.7383, 0.7778)),
	"dos_pied": (model_point(1.09, 1.26), (0.7708, 0.8540)),
	"tranchant_milieu": (model_point(2.49, -0.28), (0.8029, 0.7588)),
	"dos_milieu": (model_point(2.59, 0.51), (0.8229, 0.8125)),
	"pointe": (model_point(*TIP_IN), (0.8458, 0.6954)),
}
FIST_TARGET = (0.629, 0.759)  # centre du poing (gant) sur la réf., fraction de l'écran
ARM_ANGLE = 45.0  # axe de la manche à l'écran, du poing vers le coude (0 = droite, 90 = bas) : réf. 5:33
RING_IN = (-2.625, 0.145)
GUARD_IN = (0.40, 0.60)  # bout du manche côté lame (garde)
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


FIST_DEPTH = 2.8  # profondeur du poing (studs) : avant-bras de la largeur du Ka-Bar (+10 %) à l'écran, comme la manche


def handle_terms(rot, pos):
	"""Cette méthode permet de mesurer, pour le manche, son passage par le poing de la réf. (point du manche le plus proche
	à l'écran) et la profondeur de ce point : sans eux, la lame seule laisse le manche filer dans la profondeur."""
	best = None
	for s in np.linspace(0.0, 0.85, 18):
		w = rot @ (model_point(*RING_IN) + (model_point(*GUARD_IN) - model_point(*RING_IN)) * s) + pos
		if -w[2] < 0.05:
			continue
		q = bp.project(w)
		dist = math.hypot((q[0] - FIST_TARGET[0]) * 16, (q[1] - FIST_TARGET[1]) * 9)
		if best is None or dist < best[0]:
			best = (dist, -w[2])
	return best or (10.0, 0.0)


def residuals(x):
	"""Cette méthode permet de calculer les écarts à l'écran (unités du cadre 16:9 : largeur 16, hauteur 9) des 5 points
	de la lame, plus le passage du manche par le poing de la réf. et la profondeur du poing."""
	rot = Rotation.from_rotvec(x[:3]).as_matrix()
	dist, depth = handle_terms(rot, x[3:])
	out = [dist * 0.5, (depth - FIST_DEPTH) * 0.5]
	for p, target in POINTS.values():
		w = rot @ p + x[3:]
		if -w[2] < 0.05:
			out += [10.0, 10.0]
			continue
		q = bp.project(w)
		out += [(q[0] - target[0]) * 16, (q[1] - target[1]) * 9]
	return out


def fit_knife(init):
	"""Cette méthode permet d'ajuster la pose du couteau sur les 5 points (plusieurs départs, garde la meilleure)."""
	best = None
	for flip in (0, 1):
		for roll in (0, 90, 180, 270):
			r0 = Rotation.from_matrix(init[:3, :3]) * Rotation.from_euler("z", roll, degrees=True) * Rotation.from_euler("y", 180 * flip, degrees=True)
			x0 = np.concatenate([r0.as_rotvec(), init[:3, 3]])
			res = least_squares(residuals, x0)
			if best is None or res.cost < best.cost:
				best = res
	rot = Rotation.from_rotvec(best.x[:3]).as_matrix()
	return bp.frame(rot, best.x[3:]), best


def screen_angle(a, b):
	"""Cette méthode permet de lire l'angle à l'écran (degrés, 0 = droite, 90 = bas) du segment a → b (cadre 16:9)."""
	qa, qb = bp.project(a) * [16, 9], bp.project(b) * [16, 9]
	return math.degrees(math.atan2(qb[1] - qa[1], qb[0] - qa[0]))


def lower_frame(d, h, wrist):
	"""Cette méthode permet de construire le repère de la pièce d'avant-bras (Y du poing vers le coude, une diagonale de
	la section le long du manche) et son centre, comme arm_from_joints puis le roulis de place_arm."""
	y = bp.unit(d)
	hx = bp.unit(h - y * (h @ y))
	x_axis = bp.unit(Rotation.from_rotvec(y * math.radians(45)).as_matrix() @ hx)
	z_axis = np.cross(x_axis, y)
	center = wrist + y * LOWER_PIECE / 2
	return bp.frame(np.column_stack([x_axis, y, z_axis]), center)


GRIP = [model_point(y, z0 + (z1 - z0) * (y + 2.1) / 2.7 + dz) for y in np.linspace(-2.1, 0.6, 12) for dz in (-0.3, 0.0, 0.3) for z0, z1 in ((0.30, 0.60),)]
RING = [model_point(RING_IN[0] + 0.62 * math.cos(a), RING_IN[1] + 0.62 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 12, endpoint=False)]


def hidden_blade(knife, lo, pts=None, offscreen=True):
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


def place_arm(knife):
	"""Cette méthode permet de placer l'avant-bras par priorités : lame entièrement visible, coude et épaule hors de
	l'écran, angle de manche ≈ 45°, poing au centre du poing de la réf. Renvoie (bras, mesures)."""
	ring, guard = bp.point(knife, model_point(*RING_IN)), bp.point(knife, model_point(*GUARD_IN))
	h = bp.unit(guard - ring)
	u = bp.unit(np.cross(h, [0.0, 0.0, 1.0]))
	v = np.cross(h, u)
	half_end = bp.ARM_WIDTH / 2
	cands = []
	for s in np.linspace(0.0, 0.85, 18):  # 0 = centre de l'anneau, 1 = garde
		c = ring + (guard - ring) * s
		fist = bp.project(c)
		ferr = math.hypot((fist[0] - FIST_TARGET[0]) * 16 / 9, fist[1] - FIST_TARGET[1])
		for k in range(0, 360, 4):
			t = math.radians(k)
			d0 = u * math.cos(t) + v * math.sin(t)
			for dev in np.arange(-DEVIATION, DEVIATION + 0.01, 5.0):
				d = bp.unit(d0 * math.cos(math.radians(dev)) + h * math.sin(math.radians(dev)))
				if d[2] < 0.05:  # le coude doit venir vers la caméra
					continue
				aerr = abs((screen_angle(c, c + d * 0.3) - ARM_ANGLE + 180) % 360 - 180)
				if aerr > 20:
					continue
				cands.append((aerr / 5 + ferr / 0.02, s, d, c, aerr, ferr))
	# manche visible entre le poing et la lame (la réf. le cache entièrement sous le gant) : pénalité ajoutée au coût
	scored = []
	for cost, s, d, c, aerr, ferr in cands:
		lo = lower_frame(d, h, c - d * half_end)
		if hidden_blade(knife, lo):
			continue
		grip_vis = 1 - hidden_blade(knife, lo, GRIP, offscreen=False) / len(GRIP)
		scored.append((cost + grip_vis * 20, s, d, c, aerr, ferr, grip_vis))
	scored.sort(key=lambda q: q[0])
	tried = 0
	for cost, s, d, c, aerr, ferr, grip_vis in scored:
		wrist = c - d * half_end
		lo = lower_frame(d, h, wrist)
		tried += 1
		if tried > 400:
			break
		elbow = wrist + d * bp.LOWER_LEN
		arm = None
		for bend in (60, 40, 80, 100, 30):
			for turn in range(0, 360, 15):
				ref = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
				ref2 = np.cross(d, ref)
				side = ref * math.cos(math.radians(turn)) + ref2 * math.sin(math.radians(turn))
				w = bp.unit(d * math.cos(math.radians(bend)) + side * math.sin(math.radians(bend)))
				cand = bp.arm_from_joints(elbow + w * bp.UPPER_LEN, elbow, wrist)
				if not bp.arm_defects(cand):
					arm = cand
					break
			if arm:
				break
		if arm is None:
			continue
		m = bp.forearm_metrics(arm)
		if m and m["width"] > 0.137 * 1.05:
			continue
		arm["RightLowerArm"] = lo
		arm["RightHand"] = bp.frame(lo[:3, :3], wrist + d * bp.HAND_SIZE / 2)
		info = {"s": s, "fist": bp.project(c), "aerr": aerr, "manche_visible": grip_vis, "anneau_cache": hidden_blade(knife, lo, RING, offscreen=False) / len(RING), "angle_ecran": screen_angle(c, c + d * 0.3), "dz": float(d[2]), "mesures": m, "cout": cost}
		bords = []
		for sx in (-1, 1):
			for sz in (-1, 1):
				off = lo[:3, 0] * sx * half_end + lo[:3, 2] * sz * half_end
				a0 = wrist + off
				a1 = a0 + d * 0.6
				if -a1[2] > 0.15:
					bords.append(round(screen_angle(a0, a1)))
		info["bords"] = sorted(bords)
		tip = bp.point(knife, POINTS["pointe"][0])
		info["prof_max"] = float(max(-tip[2], -ring[2], -wrist[2]))
		return arm, info
	raise SystemExit("aucune pose de bras ne laisse la lame entièrement visible")


def blade_angles(knife):
	"""Cette méthode permet de mesurer à l'écran l'angle de la corde pied → pointe de la lame et celui de la tangente au
	pied (milieu entre tranchant et dos), par rapport à l'horizontale (positif = vers le haut)."""
	e, s = resample(EDGE_IN, 24), resample(SPINE_IN, 24)
	mid = [bp.project(bp.point(knife, model_point(*((e[i] + s[i]) / 2)))) * [1920, 1080] for i in range(24)]
	tip = bp.project(bp.point(knife, model_point(*TIP_IN))) * [1920, 1080]
	chord = math.degrees(math.atan2(-(tip[1] - mid[0][1]), tip[0] - mid[0][0]))
	tan = math.degrees(math.atan2(-(mid[3][1] - mid[0][1]), mid[3][0] - mid[0][0]))
	return chord, tan


def main():
	"""Cette méthode permet de caler la pose de repos et d'écrire les CFrames (repère caméra) et un rapport."""
	rig = bp.Rig(sys.argv[1])
	knife, res = fit_knife(rig.parts["Handle"])
	arm, info = place_arm(knife)
	errs = {}
	for name, (p, target) in POINTS.items():
		q = bp.project(bp.point(knife, p))
		errs[name] = round(float(np.linalg.norm((q - np.array(target)) * [960, 540])), 1)
	parts = {k: bp.cf_list(arm[k]) for k in ("RightUpperArm", "RightLowerArm", "RightHand")}
	parts["Handle"] = bp.cf_list(knife)
	json.dump({"parts": parts, "scale": SCALE}, open(sys.argv[2], "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	chord, tan = blade_angles(knife)
	print(f"échelle couteau {SCALE} ; écarts des points de la lame (px sur 960) : {errs}")
	print(f"lame : corde pied → pointe {chord:.0f}° ; tangente au pied {tan:.0f}° (au-dessus de l'horizontale)")
	print(f"lame cachée par l'avant-bras : {hidden_blade(knife, arm['RightLowerArm'])} points sur {len(BLADE)}")
	f = info["fist"]
	print(f"poing (bout de l'avant-bras) : x {f[0]:.3f} / y {f[1]:.3f} (réf. {FIST_TARGET[0]} / {FIST_TARGET[1]}), à {info['s']:.2f} de l'anneau vers la garde")
	print(f"manche visible hors du poing : {info['manche_visible']:.0%} ; anneau caché : {info['anneau_cache']:.0%}")
	print(f"avant-bras : axe {info['angle_ecran']:.0f}° (réf. {ARM_ANGLE:.0f}°), bords {info['bords']}, composante en profondeur {info['dz']:.2f}")
	m = info["mesures"]
	if m:
		print(f"avant-bras : largeur {m['width']:.3f} de l'écran, poignet à {m['wrist_dist']:.2f} studs, défauts {bp.arm_defects(arm)}")
	print(f"profondeur max du viewmodel devant la caméra {info['prof_max']:.2f} studs")


if __name__ == "__main__":
	main()
