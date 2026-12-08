# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Pose de repos du karambit (#695, étape R1) calée sur la référence (CS:GO, 5:33) par 5 points de la silhouette.

Usage : uv run assets/karambit_viewmodel/fit_rest.py <rig.json> <sortie.json> [echelle=1.3] [ecart_degres=0]

- Couteau : position et orientation (6 degrés de liberté) ajustées par moindres carrés sur 5 points relevés à l'écran
  (anneau, base de la lame, tranchant et dos au milieu de la lame, pointe) : le roulis et le plat visible sont fixés
  par le couple tranchant/dos, pas seulement par anneau + pointe.
- Avant-bras : son bout « avale » le manche. Axe perpendiculaire au manche (le poing serre le manche en travers),
  dirigé à l'écran selon l'angle de la manche relevé, manche aligné sur la diagonale de la section carrée (la plus
  large : 0,85 × √2 moins l'arrondi). Coude et épaule hors de l'écran (ThinArms.check).
- Perspective : la référence est rendue avec le FOV du viewmodel de CS:GO (viewmodel_fov 60 en horizontal 4:3, soit
  ≈ 46,8° en vertical), le jeu à 90° vertical. Roblox n'a qu'une caméra : on cale la silhouette à l'écran au FOV du jeu
  (les objets sont plus proches de la caméra, d'un facteur ≈ tan(23,4°)/tan(45°) = 0,43 sur la profondeur pour la même
  taille à l'écran) ; ce qui reste différent est la force de la perspective sur ce qui s'étend en profondeur (avant-bras).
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
CENTER_IN = (-0.96, 0.8208)  # centre des plaquettes (pouces, profil du modèle) = origine de la Handle


def model_point(y, z):
	"""Cette méthode permet de convertir un point du profil du modèle (pouces, y vers la pointe, z vers le dos) en point du
	repère de la Handle (studs, -Z vers la lame, +Y vers le dos), à l'échelle du viewmodel."""
	return np.array([0.0, (z - CENTER_IN[1]) * 0.3125, -(y - CENTER_IN[0]) * 0.3125]) * SCALE


# Points du modèle (profil de build_karambit.py) et leur position relevée sur la référence au repos (5:33, cadre 16:9,
# image agrandie ×5 : ref_rest_zoom.png). Sur cette vue, le tranchant (filet brillant) est en haut, le dos en bas.
POINTS = {
	"anneau": (model_point(-2.625, 0.145), (0.534, 0.767)),
	"base_lame": (model_point(0.885, 0.685), (0.719, 0.806)),
	"tranchant_milieu": (model_point(2.49, -0.28), (0.781, 0.753)),
	"dos_milieu": (model_point(2.59, 0.51), (0.781, 0.817)),
	"pointe": (model_point(3.48, -1.50), (0.8475, 0.700)),
}
GRIP_CENTER = model_point(-0.75, 0.55)  # milieu du manche, entre l'anneau et la base de la lame
GRIP_ENDS = (model_point(-2.15, 0.30), model_point(0.68, 0.60))  # bouts du manche noir (anneau exclu)
ARM_ANGLE = 45.0  # axe de la manche à l'écran, du poing vers le coude (0 = droite, 90 = bas) : réf. 5:33
ROUND = 0.08


RING_CENTER = model_point(-2.625, 0.145)
RING_RADIUS = 0.62 * 0.3125  # rayon moyen de l'anneau (pouces → studs, avant échelle)
RING_ASPECT = 0.6  # réf. 5:33 agrandie : l'anneau se voit en ellipse étroite (largeur / hauteur ≈ 0,6)


def ring_aspect(rot, pos):
	"""Cette méthode permet de mesurer l'aspect de l'anneau à l'écran (petit axe / grand axe de son ellipse projetée)."""
	pts = []
	for k in range(16):
		a_ = 2 * math.pi * k / 16
		local = RING_CENTER + np.array([0.0, math.cos(a_), math.sin(a_)]) * RING_RADIUS * SCALE
		w = rot @ local + pos
		pts.append(bp.project(w) * [16, 9])
	pts = np.array(pts) - np.mean(pts, axis=0)
	sv = np.linalg.svd(pts, compute_uv=False)
	return float(sv[1] / max(sv[0], 1e-9))


def residuals(x):
	"""Cette méthode permet de calculer les écarts à l'écran (unités du cadre 16:9 : largeur 16, hauteur 9) des 5 points,
	plus l'écart d'aspect de l'anneau (vu presque par la tranche sur la réf.)."""
	rot = Rotation.from_rotvec(x[:3]).as_matrix()
	out = [(ring_aspect(rot, x[3:]) - RING_ASPECT) * 0.4]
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


DEVIATION = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0  # écart permis à la perpendiculaire du manche (degrés)


def place_arm(knife):
	"""Cette méthode permet de placer l'avant-bras : axe ⟂ manche, à l'angle de manche relevé, bout centré sur le manche,
	manche sur la diagonale de la section ; épaule hors de l'écran. Renvoie (bras, mesures)."""
	c = bp.point(knife, GRIP_CENTER)
	h = bp.unit(bp.point(knife, GRIP_ENDS[1]) - bp.point(knife, GRIP_ENDS[0]))
	u = bp.unit(np.cross(h, [0.0, 0.0, 1.0]))
	v = np.cross(h, u)
	best = None
	for k in range(720):
		t = math.radians(k / 2)
		d0 = u * math.cos(t) + v * math.sin(t)  # du poing vers le coude, perpendiculaire au manche
		for dev in np.arange(-DEVIATION, DEVIATION + 0.01, 2.5) if DEVIATION else (0.0,):
			d = bp.unit(d0 * math.cos(math.radians(dev)) + h * math.sin(math.radians(dev)))
			if d[2] < 0.05:  # le coude est plus près de la caméra que le poing
				continue
			err = abs((screen_angle(c, c + d * 0.3) - ARM_ANGLE + 180) % 360 - 180)
			score = (round(err, 0) if err > 1.0 else 0.0, d[2])  # d'abord l'angle à l'écran, puis le moins de profondeur
			if best is None or score < best[0]:
				best = (score, d)
	d = best[1]
	half_end = bp.ARM_WIDTH / 2
	wrist = c - d * half_end  # bout de l'avant-bras au-delà du manche : le manche est au milieu du cube du bout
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
		arm = bp.arm_from_joints(elbow + bp.unit(d + np.array([0.0, -0.5, 0.0])) * bp.UPPER_LEN, elbow, wrist)
	# roulis de la section : une diagonale de la section le long du manche (la plus grande largeur du bout de bras)
	lo = arm["RightLowerArm"]
	y = bp.unit(lo[:3, 1])
	hx = bp.unit(h - y * (h @ y))
	diag = Rotation.from_rotvec(y * math.radians(45)).as_matrix() @ hx
	x_axis = bp.unit(diag)
	z_axis = np.cross(x_axis, y)
	lo = bp.frame(np.column_stack([x_axis, y, z_axis]), lo[:3, 3])
	arm["RightLowerArm"] = lo
	arm["RightHand"] = bp.frame(lo[:3, :3], wrist - (-y) * bp.HAND_SIZE / 2 * 0 + d * bp.HAND_SIZE / 2)
	grip_len = float(np.linalg.norm(bp.point(knife, GRIP_ENDS[1]) - bp.point(knife, GRIP_ENDS[0])))
	diag_len = bp.ARM_WIDTH * math.sqrt(2) - 2 * ROUND * (math.sqrt(2) - 1)
	m = bp.forearm_metrics(arm)
	bords = []
	half = bp.ARM_WIDTH / 2
	for sx in (-1, 1):
		for sz in (-1, 1):
			off = lo[:3, 0] * sx * half + lo[:3, 2] * sz * half
			a0 = wrist + off
			a1 = a0 + d * 0.6
			if -a1[2] > 0.15:
				bords.append(round(screen_angle(a0, a1)))
	tip = bp.point(knife, POINTS["pointe"][0])
	prof = max(-tip[2], -bp.point(knife, POINTS["anneau"][0])[2], -wrist[2])
	return arm, {"angle_ecran": screen_angle(c, c + d * 0.3), "manche": grip_len, "diagonale": diag_len, "mesures": m, "dz": float(d[2]), "bords": sorted(bords), "prof_max": float(prof)}


def main():
	"""Cette méthode permet de caler la pose de repos et d'écrire les CFrames (repère caméra) et un rapport."""
	rig = bp.Rig(sys.argv[1])
	init = rig.parts["Handle"]
	knife, res = fit_knife(init)
	arm, info = place_arm(knife)
	errs = {}
	for name, (p, target) in POINTS.items():
		q = bp.project(bp.point(knife, p))
		errs[name] = round(float(np.linalg.norm((q - np.array(target)) * [960, 540])), 1)
	occ = bp.occlusion(knife, arm["RightLowerArm"], bp.LOWER_LEN + bp.ARM_WIDTH / 2)
	parts = {k: bp.cf_list(arm[k]) for k in ("RightUpperArm", "RightLowerArm", "RightHand")}
	parts["Handle"] = bp.cf_list(knife)
	json.dump({"parts": parts, "scale": SCALE}, open(sys.argv[2], "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	print(f"échelle couteau {SCALE} ; écarts des points (px sur 960) : {errs}")
	print(f"profondeur de l'anneau {-bp.point(knife, POINTS['anneau'][0])[2]:.2f} studs ; lame cachée {occ:.0%}")
	print(f"manche {info['manche']:.2f} studs contre diagonale du bras {info['diagonale']:.2f} (largeur {bp.ARM_WIDTH})")
	print(f"aspect de l'anneau {ring_aspect(knife[:3, :3], knife[:3, 3]):.2f} (réf. {RING_ASPECT}) ; axe de l'avant-bras : composante en profondeur {info['dz']:.2f}")
	print(f"bords de l'avant-bras à l'écran : {info['bords']} ; profondeur max du viewmodel devant la caméra {info['prof_max']:.2f} studs")
	m = info["mesures"]
	if m:
		print(f"avant-bras : angle {info['angle_ecran']:.0f}° (réf. {ARM_ANGLE:.0f}°), largeur {m['width']:.3f} de l'écran, poignet à {m['wrist_dist']:.2f} studs, défauts {bp.arm_defects(arm)}")


if __name__ == "__main__":
	main()
