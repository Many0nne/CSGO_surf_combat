# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Prise du Karambit sans main (#695, reprise R1) : variantes du repos (avant-bras avancé par rapport au couteau) et de
la tenue de l'Inspect (lame inclinée vers la caméra), poses fixes au format de chain_render.luau, et leurs mesures.

  uv run assets/karambit_viewmodel/grip_variants.py explore
  uv run assets/karambit_viewmodel/grip_variants.py build <sortie frames.json> <sortie mesures.json>
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)

Repos : le couteau ne bouge pas (même place à l'écran), seul l'avant-bras est translaté. Tenue : la prise (couteau dans
le repère de l'avant-bras) est celle d'une variante de repos ; main et couteau tournent ensemble autour du manche pour
amener la lame vers la caméra, puis glissent le long du rayon de visée jusqu'à la longueur de lame de la réf.
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.optimize import brentq
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


ea = _load("export_anims")
af = _load("arm_fit")
pf, bp = ea.pf, ea.bp
W, H = 1280, 720
# Manche proprement dit (repère de la Handle, échelle du viewmodel) : de la garde (pied de la lame) au bord intérieur de
# l'anneau ; section du manche (demi-hauteur, demi-épaisseur) d'après handle_box.
GUARD_Z, RING_IN_Z = -0.60, 0.56
# Réf. Inspect image 100 (1280×720) : milieu du pied de la lame (835, 476) → pointe (597, 613), relevé sur l'image agrandie
REF_BLADE_LEN = math.hypot(835 - 597, 476 - 613) / W
INSPECT_FRAME = 100


def px(p):
	"""Cette méthode permet de projeter un point du repère caméra en pixels 1280×720 (FOV vertical 90°)."""
	return bp.project(p) * np.array([W, H])


class Grip:
	"""Cette classe permet de mesurer une prise : couteau et avant-bras dans le repère caméra."""

	def __init__(self, kp_path):
		"""Cette méthode permet de lire les repères du couteau et d'échantillonner le manche."""
		d = json.load(open(kp_path, encoding="utf-8"))
		self.kp = pf.Knife(kp_path)
		self.ks = af.KnifeSamples(kp_path)
		hy = abs(d["handle_box"][0][1]) * pf.SCALE * 0.75
		hx = abs(d["handle_box"][0][0]) * pf.SCALE
		zs = np.linspace(GUARD_Z, RING_IN_Z, 25)
		# surface du manche (deux plats, dos et ventre) : ce qu'on peut voir couvert ou non par le bras
		self.handle = np.array([[x, y, z] for z in zs for x, y in ((hx, 0), (-hx, 0), (0, hy), (0, -hy), (hx, hy * 0.6), (-hx, hy * 0.6), (hx, -hy * 0.6), (-hx, -hy * 0.6))])
		self.axis = np.array([[0.0, 0.0, z] for z in zs])
		self.guard = np.array([0.0, 0.0, GUARD_Z])
		sp, ed = self.kp.spine, self.kp.edge
		self.blade_root = (sp[2] + ed[2]) / 2  # milieu du pied de la lame, entre dos et tranchant à la garde

	def covered(self, knife, lower, pts):
		"""Cette méthode permet de donner la part des points (repère de la Handle) cachés par l'avant-bras vus de la caméra."""
		n = pf.hidden_blade(knife, lower, list(pts))
		return n / len(pts)

	def measure(self, knife, lower):
		"""Cette méthode permet de mesurer une prise : part du manche couverte (à l'écran ; dans le bras en 3D), distance du
		bras à la garde, lame dans le bras, bout opposé du bras dans le cadre, longueur de lame à l'écran."""
		ax = np.array([bp.point(knife, p) for p in self.axis])
		inside = af.box_signed(lower, ax) < 0
		zs = self.axis[:, 2]
		g = bp.point(knife, self.guard)
		blade = af.box_signed(lower, np.array([bp.point(knife, p) for p in self.ks.blade]))
		grip = af.box_signed(lower, np.array([bp.point(knife, p) for p in self.ks.grip]))
		far = af.far_points(lower)
		root, tip = bp.point(knife, self.blade_root), bp.point(knife, self.kp.tip)
		ring = bp.point(knife, self.kp.ring)
		end = pf.fist_end(lower)
		return {
			"manche_couvert_ecran": round(self.covered(knife, lower, self.handle), 3),
			"axe_manche_dans_bras": round(float(inside.mean()), 3),
			"axe_dans_bras_de_z": [round(float(zs[inside].min()), 3), round(float(zs[inside].max()), 3)] if inside.any() else None,
			"bras_garde_stud": round(max(0.0, float(af.box_signed(lower, g[None])[0])), 3),
			"bras_garde_le_long_du_manche": round(float(zs[inside].min() - GUARD_Z), 3) if inside.any() else None,
			"contact_stud": round(float(-grip.min()), 3),
			"lame_dans_bras_stud": round(float(max(0.0, -blade.min())), 3),
			"bout_oppose_cadre_16_9": round(max(af.inside_frame(p, 16 / 9) for p in far), 3),
			"lame_ecran": round(float(np.linalg.norm(px(tip) - px(root)) / W), 4),
			"anneau_pointe_ecran": round(float(np.linalg.norm(px(tip) - px(ring)) / W), 4),
			"anneau_px": [round(v, 1) for v in px(ring)],
			"pointe_px": [round(v, 1) for v in px(tip)],
			"bout_bras_px": [round(v, 1) for v in px(end)],
			"lame_vers_camera_deg": round(blade_toward_camera(knife, self), 1),
			"face_plat": round(face(knife, self), 3),
		}


def blade_toward_camera(knife, g):
	"""Cette méthode permet de mesurer l'inclinaison de la lame vers la caméra : angle (degrés) entre la direction pied de
	lame → pointe et le plan perpendiculaire au rayon de visée ; positif = pointe plus près de la caméra que le pied."""
	root, tip = bp.point(knife, g.blade_root), bp.point(knife, g.kp.tip)
	v = bp.unit(tip - root)
	ray = bp.unit((root + tip) / 2)  # caméra → lame
	return math.degrees(math.asin(float(np.clip(-v @ ray, -1, 1))))


def face(knife, g):
	"""Cette méthode permet de mesurer combien le plat de la lame est tourné vers la caméra : |cos| entre l'épaisseur du
	couteau et le rayon de visée (1 = plat de face, 0 = par la tranche)."""
	n = knife[:3, :3] @ g.kp.axis
	ray = bp.unit(bp.point(knife, (g.blade_root + g.kp.tip) / 2))
	return abs(float(n @ ray))


def shift_arm(lower, v):
	"""Cette méthode permet de translater l'avant-bras de v (repère caméra), sans le tourner."""
	out = lower.copy()
	out[:3, 3] = lower[:3, 3] + v
	return out


def rest(rig):
	"""Cette méthode permet de donner le couteau et l'avant-bras du repos du rig livré."""
	return rig.parts["Handle"], rig.parts["RightLowerArm"]


def directions(knife, lower):
	"""Cette méthode permet de donner les axes candidats pour avancer le bras : le long du manche vers la lame, vers
	l'horizon (devant, dans l'axe de l'avant-bras), et vers l'horizon sans glisser le long du manche."""
	handle_to_blade = -knife[:3, 2]
	forward = -lower[:3, 1]
	across = bp.unit(forward - handle_to_blade * (forward @ handle_to_blade))
	return {"manche": handle_to_blade, "horizon": forward, "horizon_perp": across}


def explore():
	"""Cette méthode permet d'afficher les mesures du repos actuel et des bras avancés selon chaque axe candidat."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = Grip(os.environ["KNIFE_POINTS"])
	k, lo = rest(rig)
	print("repos actuel", g.measure(k, lo))
	for name, v in directions(k, lo).items():
		print("== axe", name, np.round(v, 3), "dans le repère du manche", np.round(k[:3, :3].T @ v, 3))
		for s in (0.1, 0.15, 0.2, 0.3, 0.45, 0.6):
			m = g.measure(k, shift_arm(lo, v * s))
			print(f"  +{s:.2f}", {key: m[key] for key in ("manche_couvert_ecran", "axe_manche_dans_bras", "axe_dans_bras_de_z", "bras_garde_stud", "lame_dans_bras_stud", "bout_bras_px")})


def played(rig, name, frame):
	"""Cette méthode permet de donner le couteau et l'avant-bras d'une piste exportée, tels que Roblox les joue à une image."""
	anim = json.load(open(os.path.join(HERE, "export", f"anim_{name}.json"), encoding="utf-8"))
	p = rig.forward(ea.roblox_at(anim["frames"], frame / ea.FPS))
	return p["Handle"], p["RightLowerArm"]


def rotate_about(m, pivot, rot):
	"""Cette méthode permet de tourner une pièce (matrice 4×4, repère caméra) de `rot` autour d'un point."""
	out = m.copy()
	out[:3, :3] = rot @ m[:3, :3]
	out[:3, 3] = pivot + rot @ (m[:3, 3] - pivot)
	return out


def arm_look(lower):
	"""Cette méthode permet de mesurer l'avant-bras à l'écran : largeur apparente (fraction de la largeur d'écran, comme
	ThinArms.apparentWidth) et angle (degrés) entre son axe et le rayon de visée de son bout (0 = pointé vers la caméra,
	on ne voit plus que sa coupe)."""
	end = pf.fist_end(lower)
	arm = {"wrist": end, "elbow": end + lower[:3, 1] * bp.LOWER_LEN, "RightLowerArm": lower}
	m = bp.forearm_metrics(arm)
	toward = math.degrees(math.acos(abs(float(lower[:3, 1] @ bp.unit(end)))))
	return (round(m["width"], 3) if m else None), round(toward, 1)


def tilt_hold(g, knife, lower, extra_deg, roll=0.0):
	"""Cette méthode permet d'incliner la tenue : main (avant-bras et couteau, prise rigide) roulée de `roll` degrés autour
	de la lame (choisit où part l'avant-bras sans changer la direction de la lame), puis tournée autour du centre du manche,
	autour de l'axe perpendiculaire à la lame et au rayon de visée, jusqu'à `extra_deg` de plus d'inclinaison de la lame
	vers la caméra ; puis glissée le long du rayon qui passe par le centre du manche jusqu'à la longueur de lame de la réf.
	(le manche garde sa place à l'écran)."""
	base = blade_toward_camera(knife, g)
	pivot = knife[:3, 3]
	root, tip = bp.point(knife, g.blade_root), bp.point(knife, g.kp.tip)
	blade_dir = bp.unit(tip - root)
	axis = bp.unit(np.cross(blade_dir, bp.unit((root + tip) / 2)))
	r_roll = Rotation.from_rotvec(blade_dir * math.radians(roll)).as_matrix()

	def turned(a):
		"""Cette méthode permet de rouler la main autour de la lame, puis de la tourner de `a` degrés autour de l'axe
		d'inclinaison."""
		r = Rotation.from_rotvec(axis * math.radians(a)).as_matrix() @ r_roll
		return rotate_about(knife, pivot, r), rotate_about(lower, pivot, r)

	sign = 1.0 if blade_toward_camera(turned(1.0)[0], g) > base else -1.0

	def placed(a):
		"""Cette méthode permet de tourner la main de `a` degrés, puis de la glisser le long du rayon du manche jusqu'à la
		longueur de lame de la réf. ; renvoie couteau, avant-bras et glissement."""
		k, lo = turned(sign * a)
		ray = bp.unit(k[:3, 3])

		def length_at(s):
			"""Cette méthode permet de mesurer l'écart de la lame à l'écran, main glissée de s le long du rayon."""
			kk = shift_arm(k, ray * s)
			return float(np.linalg.norm(px(bp.point(kk, g.kp.tip)) - px(bp.point(kk, g.blade_root))) / W) - REF_BLADE_LEN

		s = brentq(length_at, -(np.linalg.norm(k[:3, 3]) - 0.9), 3.0)
		return shift_arm(k, ray * s), shift_arm(lo, ray * s), s

	# l'inclinaison se mesure après le glissement (le rayon de visée change) ; cible = tenue actuelle + extra_deg ; borne
	# à 55° de rotation : au-delà, la lame passe dans l'axe du regard et l'inclinaison mesurée redescend
	slid = blade_toward_camera(placed(0.0)[0], g)
	target = base + extra_deg
	a = 0.0
	if target > slid:
		# premier passage par la cible sur une grille de 2°, puis affinage (la fonction n'est pas monotone au-delà)
		f = lambda t: blade_toward_camera(placed(t)[0], g) - target  # noqa: E731
		grid = np.arange(0.0, 80.1, 2.0)
		vals = [f(t) for t in grid]
		hit = next((i for i in range(len(grid) - 1) if vals[i] < 0 <= vals[i + 1]), None)
		if hit is None:
			raise ValueError(f"inclinaison {target:.1f}° hors d'atteinte (roulis {roll}°)")
		a = brentq(f, grid[hit], grid[hit + 1])
	k, lo, s = placed(a)
	return k, lo, {"rotation_deg": round(sign * a, 1), "glissement_stud": round(float(s), 3), "inclinaison_visee_deg": round(target, 1), "inclinaison_rapprochee_sans_rotation_deg": round(slid, 1)}


ARM_WIDTH_MAX = 0.215  # largeur apparente tolérée de l'avant-bras en tenue (actuelle 0,164 ; gant de la réf. ≈ 0,19)
ROLLS = range(0, 26, 5)  # roulis essayés autour de la lame (degrés) ; au-delà de ~30°, la longueur de lame n'est plus atteinte


def best_roll(g, knife, lower, extra_deg):
	"""Cette méthode permet de choisir le roulis autour de la lame qui montre le plus le plat (cos ≤ cos de l'inclinaison)
	sans élargir l'avant-bras au-delà de ARM_WIDTH_MAX ni faire entrer son bout opposé dans le cadre."""
	best = None
	for roll in ROLLS:
		try:
			k, lo, info = tilt_hold(g, knife, lower, extra_deg, roll)
		except ValueError:
			continue
		width, _ = arm_look(lo)
		far = max(af.inside_frame(p, 16 / 9) for p in af.far_points(lo))
		if width is None or width > ARM_WIDTH_MAX or far > 0:
			continue
		if best is None or face(k, g) > best[0]:
			info = dict(info, roulis_deg=roll)
			best = (face(k, g), k, lo, info)
	return best[1], best[2], best[3]


REST_STEPS = {"A": 0.10, "B": 0.20, "C": 0.30}  # le long du manche, vers la lame (stud)
HORIZON_STEPS = {"D": 0.15, "E": 0.30, "F": 0.45}  # vers l'horizon, dans l'axe de l'avant-bras (stud)
TILT_STEPS = {"A": 15.0, "B": 30.0, "C": 45.0}  # inclinaison de la lame vers la caméra en plus de l'actuelle (degrés)


def build(frames_out, measures_out):
	"""Cette méthode permet d'écrire les poses fixes de R1 (pièces en repère caméra, format chain_render.luau) et leurs
	mesures : repos actuel et variantes, tenue de l'Inspect actuelle et variantes."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = Grip(os.environ["KNIFE_POINTS"])
	k0, lo0 = rest(rig)
	dirs = directions(k0, lo0)
	poses, meas = {}, {}
	poses["repos_actuel"] = (k0, lo0)
	for n, s in REST_STEPS.items():
		poses[f"repos_{n}"] = (k0, shift_arm(lo0, dirs["manche"] * s))
	for n, s in HORIZON_STEPS.items():
		poses[f"repos_{n}"] = (k0, shift_arm(lo0, dirs["horizon"] * s))
	grip_b = np.linalg.inv(poses["repos_B"][1]) @ k0  # prise de la variante médiane : couteau = avant-bras · grip_b
	ki, loi = played(rig, "Inspect", INSPECT_FRAME)
	poses["tenue_actuel"] = (ki, loi)
	lo_b = ki @ np.linalg.inv(grip_b)  # couteau de la tenue actuelle, bras à la prise B
	for n, t in TILT_STEPS.items():
		k, lo, info = best_roll(g, ki, lo_b, t)
		poses[f"tenue_{n}"] = (k, lo)
		meas[f"tenue_{n}"] = info
	k, lo, info = tilt_hold(g, ki, lo_b, 0.0)
	poses["tenue_prise_B"] = (k, lo)
	meas["tenue_prise_B"] = info
	frames = {}
	for name, (k, lo) in poses.items():
		placed = rig.placed(k, lo)
		frames[name] = {p: bp.cf_list(placed[p]) for p in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
		meas.setdefault(name, {}).update(g.measure(k, lo))
		meas[name]["bras_largeur_ecran"], meas[name]["bras_angle_rayon_deg"] = arm_look(lo)
		meas[name]["bout_bras_repere_manche"] = [round(float(v), 3) for v in (np.linalg.inv(k) @ np.r_[pf.fist_end(lo), 1.0])[:3]]
	meas["_ref_inspect_100"] = {"lame_ecran": round(REF_BLADE_LEN, 4), "anneau_pointe_ecran": round(math.hypot(905 - 597, 272 - 613) / W, 4)}
	json.dump(frames, open(frames_out, "w", encoding="utf-8"))
	json.dump(meas, open(measures_out, "w", encoding="utf-8"), indent=1, default=float)
	for name, m in meas.items():
		print(name, m)


if __name__ == "__main__":
	if sys.argv[1] == "explore":
		explore()
	elif sys.argv[1] == "build":
		build(sys.argv[2], sys.argv[3])
