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
	anim = json.load(open(os.path.join(HERE, "retarget", "source", f"anim_{name}.json"), encoding="utf-8"))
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


REST_E = 0.30  # repos retenu (R1, 12/12) : avant-bras avancé de 0,30 stud vers l'horizon, dans son axe
BOTTOM_STEPS = {"A": 0.0, "B": 8.0, "C": 16.0}  # bas de la lame ramené vers la caméra (degrés), depuis la pose de la réf.


def grip_e(rig):
	"""Cette méthode permet de donner la prise du repos E (couteau = avant-bras · prise) et l'avant-bras du repos E."""
	k0, lo0 = rest(rig)
	lo_e = shift_arm(lo0, directions(k0, lo0)["horizon"] * REST_E)
	return np.linalg.inv(lo_e) @ k0, lo_e


def bottom_toward_camera(g, knife, deg):
	"""Cette méthode permet de ramener le bas de la lame vers la caméra de `deg` degrés : rotation autour de l'axe
	horizontal de l'écran (X caméra) passant par le centre de la lame (rotation négative autour de X)."""
	c = bp.point(knife, (g.kp.tip + g.blade_root) / 2)
	return rotate_about(knife, c, Rotation.from_rotvec([-math.radians(deg), 0.0, 0.0]).as_matrix())


def in_arm(g, knife, lower):
	"""Cette méthode permet de situer le manche dans l'avant-bras : centre du manche le long de l'axe depuis le bout du
	bras (stud), et décalage dans la section (fractions de la demi-section : 0 = centré, 1 = sur une face) ; et ce qui
	dépasse de l'anneau : plus grande sortie d'un point du cercle extérieur hors du bras (stud), part de l'anneau visible."""
	c = (np.linalg.inv(lower) @ np.r_[knife[:3, 3], 1.0])[:3]
	half = af.HALF
	r = json.load(open(os.environ["KNIFE_POINTS"], encoding="utf-8"))["ring_radius"] * pf.SCALE
	outer = [g.kp.ring + np.array([0.0, math.sin(a), math.cos(a)]) * (r + 0.05) for a in np.linspace(0, 2 * math.pi, 24, endpoint=False)]
	out = af.box_signed(lower, np.array([bp.point(knife, p) for p in outer]))
	return {
		"manche_depuis_bout_du_bras_stud": round(float(c[1] + half[1]), 3),
		"manche_dans_section": [round(float(c[0] / half[0]), 2), round(float(c[2] / half[2]), 2)],
		"anneau_hors_du_bras_max_stud": round(float(max(0.0, out.max())), 3),
		"anneau_visible": round(1.0 - pf.hidden_blade(knife, lower, outer) / len(outer), 2),
	}


def arm_about_handle(knife, lower, deg):
	"""Cette méthode permet de faire arriver l'avant-bras d'un autre angle : rotation de `deg` degrés autour de l'axe du
	manche (passant par son centre), le couteau ne bouge pas (la prise change)."""
	axis = bp.unit(knife[:3, 2])
	return rotate_about(lower, knife[:3, 3], Rotation.from_rotvec(axis * math.radians(deg)).as_matrix())


def build_r1b(fit_json, frames_out, measures_out, alt_deg=None):
	"""Cette méthode permet d'écrire les poses fixes de R1b : repos E, tenue actuelle, tenues A, B, C (pose de la réf. tirée
	de l'ajustement de la silhouette, `fit_json` = {"cf": ...} ; bas de la lame ramené de 0, 8, 16°) à la prise E, et A'
	(bras tourné autour du manche de `alt_deg`) si demandé ; avec leurs mesures."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = Grip(os.environ["KNIFE_POINTS"])
	ge, lo_e = grip_e(rig)
	k0, lo0 = rest(rig)
	poses = {"repos_actuel": (k0, lo0), "repos_E": (k0, lo_e), "tenue_actuel": played(rig, "Inspect", INSPECT_FRAME)}
	k_ref = bp.cf_matrix(json.load(open(fit_json, encoding="utf-8"))["cf"])
	for n, deg in BOTTOM_STEPS.items():
		k = bottom_toward_camera(g, k_ref, deg)
		poses[f"tenue_{n}"] = (k, k @ np.linalg.inv(ge))
	if alt_deg is not None:
		k, lo = poses["tenue_A"]
		poses["tenue_A2"] = (k, arm_about_handle(k, lo, alt_deg))
	frames, meas = {}, {}
	for name, (k, lo) in poses.items():
		placed = rig.placed(k, lo)
		frames[name] = {p: bp.cf_list(placed[p]) for p in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
		m = g.measure(k, lo)
		m["bras_largeur_ecran"], m["bras_angle_rayon_deg"] = arm_look(lo)
		m.update(in_arm(g, k, lo))
		end, far = pf.fist_end(lo), pf.fist_end(lo) + lo[:3, 1] * 1.5
		d = px(far) - px(end)
		m["bras_direction_ecran_deg"] = round(math.degrees(math.atan2(d[1], d[0])), 1)  # du bout vers le coude ; 90 = bas
		meas[name] = m
	gl = np.linalg.inv(k0) @ lo_e  # avant-bras E dans le repère du couteau
	gl0 = np.linalg.inv(k0) @ lo0
	meas["_prise_E"] = {
		"decalage_avant_bras_repere_camera_stud": [round(float(v), 4) for v in lo_e[:3, 3] - lo0[:3, 3]],
		"decalage_avant_bras_repere_manche_stud": [round(float(v), 4) for v in gl[:3, 3] - gl0[:3, 3]],
		"rotation": "aucune (translation pure dans l'axe de l'avant-bras)",
		"couteau_dans_repere_avant_bras_E": bp.cf_list(ge),
	}
	json.dump(frames, open(frames_out, "w", encoding="utf-8"))
	json.dump(meas, open(measures_out, "w", encoding="utf-8"), indent=1, default=float)
	for name, m in meas.items():
		print(name, json.dumps(m, default=float, ensure_ascii=False))


SCAN_DEGS = (-35, -30, -25, -20, -15, -10, 0)


def scan_alt(fit_json):
	"""Cette méthode permet de balayer l'angle d'arrivée de l'avant-bras autour du manche (tenue A) : largeur, angle au
	rayon, direction à l'écran, lame dans le bras, bout opposé dans le cadre."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = Grip(os.environ["KNIFE_POINTS"])
	ge, _ = grip_e(rig)
	k = bp.cf_matrix(json.load(open(fit_json, encoding="utf-8"))["cf"])
	lo = k @ np.linalg.inv(ge)
	for deg in SCAN_DEGS:
		l2 = arm_about_handle(k, lo, deg)
		m = g.measure(k, l2)
		end, far = pf.fist_end(l2), pf.fist_end(l2) + l2[:3, 1] * 1.5
		dd = px(far) - px(end)
		print(deg, arm_look(l2), "dir", round(math.degrees(math.atan2(dd[1], dd[0])), 1), "lame", m["lame_dans_bras_stud"], "bout opposé", m["bout_oppose_cadre_16_9"], in_arm(g, k, l2))


def blend_pose(a, b, w):
	"""Cette méthode permet de mélanger deux poses (rotation par le plus court chemin, position linéaire), w de 0 (a) à 1 (b)."""
	from scipy.spatial.transform import Slerp

	r = Slerp([0.0, 1.0], Rotation.from_matrix(np.stack([a[:3, :3], b[:3, :3]])))([w]).as_matrix()[0]
	return bp.frame(r, a[:3, 3] * (1 - w) + b[:3, 3] * w)


def smoothstep(x):
	"""Cette méthode permet de donner une rampe douce de 0 à 1 (vitesse nulle aux deux bouts) pour x entre 0 et 1."""
	x = min(max(x, 0.0), 1.0)
	return x * x * (3 - 2 * x)


MONTEE = (19, 52)  # images de la montée vers la tenue (le tour autour de l'index finit à 19)
CATCH = 20  # la main referme le couteau entre 19 et 20 (fermeture en une image de la piste actuelle, gardée)
START_FRAME = 26  # première image de la réf. où la lame se lit assez pour fixer son orientation (presque par la tranche)
TURN = (22, 46)  # la réf. tourne le poignet pour présenter le plat entre ~22 et 46 (plat 0,40 à 26, plateau à 44-48)
ARM_BLEND = (16, 24)  # l'avant-bras passe de sa trajectoire actuelle à celle que donne la prise (fin du tour, fermeture)
# angle de la manche à l'écran relevé sur la réf. (relev/Inspect.json, « arm » : 0 = droite, 90 = bas), par image
SLEEVE = [(20, 45.0), (24, 45.0), (27, 43.0), (60, 43.0)]


def arm_dir(lower):
	"""Cette méthode permet de lire l'angle de la manche à l'écran (degrés, 0 = droite, 90 = bas), du bout vers le coude."""
	end = pf.fist_end(lower)
	d = px(end + lower[:3, 1] * 1.5) - px(end)
	return math.degrees(math.atan2(d[1], d[0]))


def montee(fit_json, a_json, frames_out, measures_out, alt_deg=None):
	"""Cette méthode permet de construire la montée de l'Inspect vers la tenue A. Le tour (jusqu'à 19) est gardé ; à la
	fermeture de la main (20), la lame prend l'orientation de la réf. à l'image 26 (presque par la tranche), puis tourne en
	un seul mouvement continu (Slerp, sans retour) jusqu'à celle de la tenue ; la position suit la montée actuelle et
	glisse vers celle de la tenue ; l'avant-bras rejoint la prise E (ou E tournée de `alt_deg` autour du manche, A').
	Écrit les images au format de chain_render.luau (« Montee_A_0019 »…) et les mesures par image."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = Grip(os.environ["KNIFE_POINTS"])
	ge, _ = grip_e(rig)
	a = json.load(open(a_json, encoding="utf-8"))
	k_a, k_opt = bp.cf_matrix(a["cf"]), bp.cf_matrix(a["optimum_cf"])
	corr = np.linalg.inv(k_opt) @ k_a  # correction de la tenue A dans le repère du couteau (plus à plat que l'optimum)
	fits = {}
	for path in fit_json.split(","):
		fits.update(json.load(open(path, encoding="utf-8")))
	keys = sorted(int(f) for f in fits)
	r_start = (bp.cf_matrix(fits[str(START_FRAME)]["solutions"][0]["cf"]) @ corr)[:3, :3]
	k100, _ = played(rig, "Inspect", INSPECT_FRAME)
	hold = np.linalg.inv(k100) @ k_a  # tenue : la piste actuelle (respiration comprise) corrigée pour tomber sur A
	first, last = MONTEE
	variants = {"A": None}
	if alt_deg is not None:
		variants["A2"] = alt_deg

	def wrist_plan(hold_deg):
		"""Cette méthode permet de choisir, image par image, la rotation de l'avant-bras autour du manche (pli du poignet)
		qui met la manche à l'angle relevé sur la réf. (SLEEVE), lissée, rendue à `hold_deg` à la fin de la rotation."""
		from scipy.ndimage import gaussian_filter1d

		ts = list(range(CATCH, TURN[1] + 1))
		cands = np.arange(-45.0, 15.1, 2.5)  # pli du poignet plausible
		cost = []  # coût par image et par pli candidat : écart à l'angle de la manche, bout du bras dans le cadre
		for t in ts:
			k = knife_at(t)
			lo0 = k @ np.linalg.inv(ge)
			want = float(np.interp(t, *zip(*SLEEVE)))
			row = []
			for d in cands:
				lo = arm_about_handle(k, lo0, d)
				row.append(abs(arm_dir(lo) - want) + 50 * max(af.inside_frame(p, 16 / 9) for p in af.far_points(lo)))
			cost.append(row)
		# programmation dynamique : chemin de plis le moins coûteux, chaque changement de pli d'une image à l'autre payé
		# 6 par degré (le pli ne saute pas), arrivée imposée au pli de la tenue
		cost = np.array(cost)
		jump = np.abs(cands[:, None] - cands[None, :]) * 6.0
		acc, back = cost[0].copy(), []
		for i in range(1, len(ts)):
			tot = acc[:, None] + jump
			back.append(np.argmin(tot, axis=0))
			acc = tot.min(axis=0) + cost[i]
		acc += np.abs(cands - hold_deg) * 10
		j = int(np.argmin(acc))
		path = [j]
		for b in reversed(back):
			j = int(b[j])
			path.append(j)
		raw = cands[np.array(path[::-1])]
		raw = raw + (hold_deg - raw) * np.array([smoothstep((t - (TURN[1] - 8)) / 8) for t in ts])
		sm = gaussian_filter1d(raw, 1.5, mode="nearest")
		sm[-1] = hold_deg
		print("pli du poignet (brut, lissé) :", [(t, float(r), round(float(s), 1)) for t, r, s in zip(ts, raw, sm)])
		return dict(zip(ts, sm.tolist()))

	def knife_at(t):
		"""Cette méthode permet de donner le couteau de la nouvelle montée à l'image t (dès la fermeture ; avant, la pose
		de la fermeture prolongée, qui ne sert qu'à placer l'avant-bras)."""
		tt = max(t, CATCH)
		k_cur = played(rig, "Inspect", tt)[0]
		target = k_cur @ hold
		w_turn = smoothstep((tt - TURN[0]) / (TURN[1] - TURN[0]))
		r = blend_pose(bp.frame(r_start, np.zeros(3)), bp.frame(target[:3, :3], np.zeros(3)), w_turn)[:3, :3]
		w_pos = smoothstep((tt - CATCH) / (TURN[1] - CATCH))
		p = k_cur[:3, 3] + (target[:3, 3] - k_cur[:3, 3]) * w_pos
		if t < CATCH:  # avant la fermeture : suivre la position actuelle (l'avant-bras s'y rend en douceur)
			p = played(rig, "Inspect", t)[0][:3, 3]
		return bp.frame(r, p)

	frames, meas = {}, {}
	for vname, hold_deg in variants.items():
		plan = {} if hold_deg is None else wrist_plan(hold_deg)

		def arm_for(t, k_new):
			"""Cette méthode permet de donner l'avant-bras porté par la prise E, plié autour du manche selon le plan."""
			lo0 = k_new @ np.linalg.inv(ge)
			if hold_deg is None:
				return lo0
			d = plan[min(max(t, CATCH), TURN[1])] if t <= TURN[1] else hold_deg
			return arm_about_handle(k_new, lo0, d)

		rows = []
		prev = None
		for t in range(first - 8, last + 5):
			k_cur, lo_cur = played(rig, "Inspect", t)
			k_new = knife_at(t)
			k = k_cur if t < CATCH else k_new  # le tour autour de l'index (jusqu'à 19) : couteau inchangé
			# avant-bras : il quitte sa trajectoire actuelle pendant la fin du tour (ARM_BLEND) pour arriver, à la fermeture,
			# là où la prise le met ; sans cela il sautait de 55° entre 19 et 20 (le couteau tourne de 118° en se refermant)
			w_arm = smoothstep((t - ARM_BLEND[0]) / (ARM_BLEND[1] - ARM_BLEND[0]))
			lo = blend_pose(lo_cur, arm_for(t, k_new), w_arm)
			placed = rig.placed(k, lo)
			frames[f"Montee_{vname}_{t:04d}"] = {p_: bp.cf_list(placed[p_]) for p_ in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
			m = g.measure(k, lo)
			speed = None if prev is None else round(math.degrees(Rotation.from_matrix(k[:3, :3] @ prev[0][:3, :3].T).magnitude()), 1)
			arm_speed = None if prev is None else round(math.degrees(Rotation.from_matrix(lo[:3, :3] @ prev[1][:3, :3].T).magnitude()), 1)
			to_end = round(math.degrees(Rotation.from_matrix(k[:3, :3] @ (k_cur @ hold)[:3, :3].T).magnitude()), 1)
			rows.append({"image": t, "manche_ecran_deg": round(arm_dir(lo), 1), "bras_angle_rayon_deg": arm_look(lo)[1], "plat": m["face_plat"], "inclinaison": m["lame_vers_camera_deg"], "couteau_deg_par_image": speed, "bras_deg_par_image": arm_speed, "ecart_a_la_tenue_deg": to_end, "lame_dans_bras": m["lame_dans_bras_stud"], "bout_oppose_cadre": m["bout_oppose_cadre_16_9"], "anneau_px": m["anneau_px"], "contact": m["contact_stud"]})
			prev = (k, lo)
		meas[vname] = rows
	ref = {f: describe_fit(fits[str(f)]["solutions"][0]) for f in keys}
	meas["reference"] = ref
	json.dump(frames, open(frames_out, "w", encoding="utf-8"))
	json.dump(meas, open(measures_out, "w", encoding="utf-8"), indent=1, default=float)
	for vname in variants:
		for r in meas[vname]:
			print(vname, json.dumps(r, default=float))
	print("réf.", json.dumps(ref))


def describe_fit(s):
	"""Cette méthode permet de résumer un ajustement de la réf. (plat, inclinaison, anneau)."""
	return {"plat": s["plat"], "inclinaison": s["inclinaison_deg"], "anneau_px": s["anneau_px"], "contour_px": s["contour_px"][0]}


if __name__ == "__main__":
	if sys.argv[1] == "montee":
		montee(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], float(sys.argv[6]) if len(sys.argv) > 6 else None)
	elif sys.argv[1] == "explore":
		explore()
	elif sys.argv[1] == "build":
		build(sys.argv[2], sys.argv[3])
	elif sys.argv[1] == "build_r1b":
		build_r1b(sys.argv[2], sys.argv[3], sys.argv[4], float(sys.argv[5]) if len(sys.argv) > 5 else None)
	elif sys.argv[1] == "scan_alt":
		scan_alt(sys.argv[2])
