# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Attaques du Karambit, fin de coup en sortie de cadre (#695, reprise S1). Mesures à l'écran d'une piste telle que
Roblox la joue (sortie du bras hors du cadre, angle du bras, côté de la lame par rapport au bras, part de lame visible,
seuils de la prise), et construction du Shoot2 : couteau des images 2 et 3 gardé (joint_fit.py), coude abaissé en
tournant l'avant-bras autour du centre du manche, puis la main qui file hors du cadre par la gauche dans la continuité
des images 2 et 3 (même mouvement rigide prolongé), sans retournement du bras ni de la lame.

  uv run assets/karambit_viewmodel/attack_exit.py mesure <Piste> <anim.json> [anim de comparaison.json]
  uv run assets/karambit_viewmodel/attack_exit.py build <Piste> <joint_<Piste>.json> <dossier sortie>
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


jf = _load("joint_fit")
at, gv, gc_mod = jf.at, jf.gv, jf.gc_mod
ea, af, pf, bp = gv.ea, gv.af, gv.pf, gv.bp
W, H = 1280, 720


def screen(p):
	"""Cette méthode permet de projeter un point du repère caméra en coordonnées d'écran 0..1 (x droite, y bas), sans
	diverger derrière la caméra."""
	return pf.safe_project(p)


def arm_exit(lower):
	"""Cette méthode permet de donner le point où l'axe de l'avant-bras quitte le cadre 16:9 (du bout vers le coude) :
	(bord, x, y) en coordonnées 0..1, ou None si le bout lui-même est hors du cadre."""
	end, d = pf.fist_end(lower), lower[:3, 1]
	a = screen(end)
	if not (0 <= a[0] <= 1 and 0 <= a[1] <= 1):
		return None
	prev = a
	for s in np.arange(0.05, 8.0, 0.05):
		q = end + d * s
		if -q[2] < 0.05:
			break
		b = screen(q)
		if not (0 <= b[0] <= 1 and 0 <= b[1] <= 1):
			# interpolation au bord
			for edge, (i, v) in (("droite", (0, 1.0)), ("gauche", (0, 0.0)), ("bas", (1, 1.0)), ("haut", (1, 0.0))):
				if (b[i] - v) * (prev[i] - v) <= 0 and b[i] != prev[i]:
					t = (v - prev[i]) / (b[i] - prev[i])
					p = prev + (b - prev) * t
					if -1e-6 <= p[1 - i] <= 1 + 1e-6:
						return edge, round(float(p[0]), 3), round(float(p[1]), 3)
			return "?", round(float(b[0]), 3), round(float(b[1]), 3)
		prev = b
	return "derrière", round(float(prev[0]), 3), round(float(prev[1]), 3)


MW, MH = 320, 180  # masque de silhouette du bras (1/4 de 1280×720)
COLUMNS = (0.6, 0.7, 0.8, 0.9, 0.99)  # colonnes où l'on relève le bord haut du bras (réf. : relevé sur la manche)


def _clip_near(poly, near=0.05):
	"""Cette méthode permet de couper un polygone 3D (repère caméra) par le plan de profondeur `near` (Sutherland-Hodgman)."""
	out = []
	for i, a in enumerate(poly):
		b = poly[(i + 1) % len(poly)]
		da, db = -a[2] - near, -b[2] - near
		if da >= 0:
			out.append(a)
		if (da >= 0) != (db >= 0):
			out.append(a + (b - a) * (da / (da - db)))
	return out


def arm_mask(lower):
	"""Cette méthode permet de rendre la silhouette de l'avant-bras et du bras (boîte dans l'axe, du bout à la coupe) en
	masque 320×180 : chaque face coupée au plan proche, projetée et remplie."""
	from PIL import Image, ImageDraw

	end, d = pf.fist_end(lower), lower[:3, 1]
	hx, hz = lower[:3, 0] * af.HALF[0], lower[:3, 2] * af.HALF[2]
	corner = lambda s, sx, sz: end + d * s + hx * sx + hz * sz  # noqa: E731
	faces = []
	for s in (0.0, af.FAR_END):
		faces.append([corner(s, -1, -1), corner(s, 1, -1), corner(s, 1, 1), corner(s, -1, 1)])
	for (ax, az), (bx, bz) in (((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))):
		faces.append([corner(0, ax, az), corner(0, bx, bz), corner(af.FAR_END, bx, bz), corner(af.FAR_END, ax, az)])
	im = Image.new("L", (MW, MH), 0)
	dr = ImageDraw.Draw(im)
	for f in faces:
		poly = _clip_near(f)
		if len(poly) >= 3:
			pts = [tuple(bp.project(p) * [MW, MH]) for p in poly]
			dr.polygon(pts, fill=255)
	return np.array(im) > 0


def arm_top(lower, columns=COLUMNS):
	"""Cette méthode permet de relever le bord haut de la silhouette du bras (y de 0 en haut à 1 en bas) aux colonnes
	données ; None si le bras n'y passe pas."""
	m = arm_mask(lower)
	out = []
	for c in columns:
		col = m[:, min(int(c * MW), MW - 1)]
		ys = np.nonzero(col)[0]
		out.append(round(float(ys.min()) / MH, 3) if len(ys) else None)
	return out


def arm_width(lower):
	"""Cette méthode permet de donner la plus grande largeur apparente du bras dans le cadre (part de la hauteur d'écran) :
	section de 0,85 stud vue à la profondeur du point de l'axe le plus proche de la caméra qui est dans le cadre 16:9."""
	end, d = pf.fist_end(lower), lower[:3, 1]
	best = 0.0
	for s in np.arange(0.0, af.FAR_END + 1e-9, 0.1):
		q = end + d * s
		if -q[2] < 0.05:
			continue
		p = screen(q)
		if 0 <= p[0] <= 1 and 0 <= p[1] <= 1:
			best = max(best, 2 * af.HALF[0] / (2 * -q[2]))
	return round(best, 3)


def mask_axis(mask):
	"""Cette méthode permet de donner le grand axe de la partie visible du bras (angle à l'écran, 0 = droite, 90 = bas,
	compté vers la droite) et son centre (coordonnées 0..1), comme relevé sur la manche de la réf. ; None si invisible."""
	ys, xs = np.nonzero(mask)
	if len(xs) < 20:
		return None, None
	pts = np.stack([xs / MW * 16 / 9, ys / MH], 1)
	c = pts.mean(0)
	_, vec = np.linalg.eigh(np.cov((pts - c).T))
	d = vec[:, 1] if vec[0, 1] >= 0 else -vec[:, 1]
	return round(math.degrees(math.atan2(d[1], d[0])), 1), [round(float(c[0] * 9 / 16), 3), round(float(c[1]), 3)]


def blade_side(knife, lower, g):
	"""Cette méthode permet de dire de quel côté de l'axe du bras (à l'écran) se trouve la lame : signe du produit
	vectoriel entre la direction du bras (bout → coude) et le milieu de la lame vu depuis le bout (+1 / -1), et la
	distance (px) du milieu de la lame à l'axe."""
	end = pf.fist_end(lower)
	a = gv.px(end)
	d = gv.px(end + lower[:3, 1] * 1.5) - a
	mid = np.mean([gv.px(bp.point(knife, p)) for p in list(g.kp.blade) + [g.kp.tip]], axis=0) - a
	c = float(d[0] * mid[1] - d[1] * mid[0]) / max(float(np.linalg.norm(d)), 1e-9)
	return (1 if c >= 0 else -1), round(c, 1)


def on_screen_share(knife, g):
	"""Cette méthode permet de donner la part des points de la lame dans le cadre 16:9."""
	pts = [screen(bp.point(knife, p)) for p in list(g.kp.blade) + [g.kp.tip]]
	return float(np.mean([0 <= p[0] <= 1 and 0 <= p[1] <= 1 for p in pts]))


def measure_pose(g, knife, lower):
	"""Cette méthode permet de mesurer une pose jouée : écran (bras, lame) et seuils de la prise."""
	blade_pts = list(g.kp.blade) + [g.kp.tip]
	side, dist = blade_side(knife, lower, g)
	fm = at.frame_measures(g, knife, lower)
	end = gv.px(pf.fist_end(lower)) / [W, H]
	elbow = screen(pf.fist_end(lower) + lower[:3, 1] * pf.bp.LOWER_LEN) if hasattr(pf.bp, "LOWER_LEN") else None
	return {
		"bout": [round(float(end[0]), 3), round(float(end[1]), 3)],
		"coude": [round(float(elbow[0]), 3), round(float(elbow[1]), 3)] if elbow is not None else None,
		"sortie_bras": arm_exit(lower),
		"bras_haut": arm_top(lower),
		"bras_ecran": round(float(arm_mask(lower).mean()), 3),
		"bras_axe": mask_axis(arm_mask(lower)),
		"angle_bras": round(gv.arm_dir(lower), 1),
		"cote_lame": side,
		"lame_a_axe_px": dist,
		"lame_dans_cadre": round(on_screen_share(knife, g), 2),
		"lame_visible": round(jf.visible_share(knife, lower, blade_pts), 2),
		"bras_largeur": arm_width(lower),
		"coude_coupe_cadre": round(jf.frame_penalty(lower), 3),
		"coupe_cadre": round(gc_mod.cut_in_frame(lower), 3),
		"coude_cadre": round(max(af.inside_frame(p, 16 / 9) for p in jf.elbow_points(lower)), 3),
		"section": fm["section"],
		"axe_dans_bras": fm["axe_dans_bras"],
		"anneau_hors": fm["anneau_hors"],
		"lame_dans_bras": fm["lame_dans_bras"],
		"contact": fm["contact"],
	}


def mesure(track, anim_path, other=None, last=None, step=0.25):
	"""Cette méthode permet d'afficher, image par image et par quart d'image, les mesures d'écran d'une piste exportée
	(et d'une seconde pour comparaison)."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	anims = [json.load(open(anim_path, encoding="utf-8"))]
	if other:
		anims.append(json.load(open(other, encoding="utf-8")))
	end = last if last is not None else int(round(anims[0]["frames"][-1]["t"] * at.FPS))
	rows = []
	for q in np.arange(0, end + 1e-9, step):
		row = {"image": round(float(q), 2)}
		for i, anim in enumerate(anims):
			p = at.played_anim(rig, anim, q)
			row["ab"[i]] = measure_pose(g, p["Handle"], p["RightLowerArm"])
		rows.append(row)
	return rows


RING_MAX = float(os.environ.get("RING_MAX", "0.40"))  # anneau hors du bras toléré (stud)


def ok_grip(g, knife, lower):
	"""Cette méthode permet de dire si une pose tient les seuils de la prise (axe dans le bras, anneau, lame, section,
	coude et coupe hors du cadre) et de les donner."""
	fm = at.frame_measures(g, knife, lower)
	fine = (
		fm["axe_dans_bras"] >= 0.5
		and fm["anneau_hors"] <= RING_MAX
		and fm["lame_dans_bras"] <= 0.02
		and max(abs(v) for v in fm["section"]) <= 0.30
		and jf.frame_penalty(lower) <= 0.0
	)
	return fine, fm


def options(joint_json, frames=(2, 3)):
	"""Cette méthode permet d'explorer, aux images données, les poses de l'avant-bras autour du couteau gardé (pli,
	déviation, décalage dans la section) et d'afficher, parmi celles qui tiennent les seuils, le compromis entre la
	hauteur du bras à l'écran (bord haut aux colonnes 0,7 à 0,9) et la part de lame visible."""
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	joint = json.load(open(joint_json, encoding="utf-8"))
	blade_pts = list(g.kp.blade) + [g.kp.tip]
	res = {}
	for f in frames:
		k = bp.cf_matrix(joint["images"][str(f)]["cf"])
		rows = []
		for pli in range(-60, 61, 5):
			for dev in range(-40, 41, 5):
				for ox in (-0.3, -0.15, 0.0, 0.15, 0.3):
					for oz in (-0.3, -0.15, 0.0, 0.15, 0.3):
						# place visée du manche dans la section (fractions) ; le bras se décale d'autant en sens inverse
						# depuis la prise E centrée (-0,15 ; 0)
						lo = jf.wrist_arm(k, grip, math.radians(pli), math.radians(dev), (-0.15 - ox) * 0.425, -oz * 0.425)
						fine, fm = ok_grip(g, k, lo)
						if not fine:
							continue
						top = arm_top(lo, (0.7, 0.8, 0.9))
						rows.append((pli, dev, ox, oz, top, round(jf.visible_share(k, lo, blade_pts), 2), round(gv.arm_dir(lo), 1), fm["section"]))
		res[f] = rows
	return res


def _hat(w):
	"""Cette méthode permet de donner la matrice antisymétrique d'un vecteur."""
	return np.array([[0, -w[2], w[1]], [w[2], 0, -w[0]], [-w[1], w[0], 0]])


def _v_matrix(w):
	"""Cette méthode permet de donner la matrice V de l'exponentielle de SE(3) pour la rotation w (vecteur rotation)."""
	th = float(np.linalg.norm(w))
	k = _hat(w)
	if th < 1e-8:
		return np.eye(3) + k / 2
	return np.eye(3) + (1 - math.cos(th)) / th**2 * k + (th - math.sin(th)) / th**3 * (k @ k)


def screw_power(d, s):
	"""Cette méthode permet d'élever un déplacement rigide (4×4) à une puissance réelle s : même vissage (axe, pas),
	angle et avance multipliés par s."""
	from scipy.spatial.transform import Rotation

	w = Rotation.from_matrix(d[:3, :3]).as_rotvec()
	u = np.linalg.solve(_v_matrix(w), d[:3, 3])
	out = np.eye(4)
	out[:3, :3] = Rotation.from_rotvec(w * s).as_matrix()
	out[:3, 3] = _v_matrix(w * s) @ (u * s)
	return out


def blend_pose(a, b, w):
	"""Cette méthode permet de mélanger deux poses (4×4) : rotation par Slerp, position linéaire."""
	from scipy.spatial.transform import Rotation, Slerp

	r = Slerp([0, 1], Rotation.from_matrix(np.stack([a[:3, :3], b[:3, :3]])))([w]).as_matrix()[0]
	return bp.frame(r, a[:3, 3] * (1 - w) + b[:3, 3] * w)


def smooth(x):
	"""Cette méthode permet de donner une montée douce de 0 à 1 (smoothstep, vitesse nulle aux bouts)."""
	x = min(max(x, 0.0), 1.0)
	return x * x * (3 - 2 * x)


# Shoot2 : poses du poignet aux images (pli, déviation en degrés ; place du manche dans la section, fractions X, Z).
# Images 2 et 3 : bord haut du bras sur celui de la manche de la réf. (relevé à x = 0,7 / 0,8 / 0,9), lame visible.
EXIT = {
	"Shoot2": {
		"wrist": {1: (-30, -10, -0.30, 0.30), 2: (-30, -10, -0.30, 0.30), 3: (5, 20, -0.30, 0.30)},
		"wrist_after": float(os.environ.get("EXIT_WRIST_AFTER", "0")),  # part du dernier pas du poignet (2 → 3) prolongée après 3, puis tenue
		"keep": 3.0,  # dernière image où le couteau suit l'ajustement (joint_fit)
		"rate_end": float(os.environ.get("EXIT_RATE_END", "3.0")),  # vitesse du vissage en fin de sortie (part de celle de 3)
		"exit_to": float(os.environ.get("EXIT_TO", "6.0")),  # fin du vissage prolongé (la main est hors du cadre)
		"join_to": float(os.environ.get("EXIT_JOIN", "13.0")),  # raccord hors champ avec le retour publié
	}
}


def wrist_lower(knife, grip, w):
	"""Cette méthode permet de placer l'avant-bras par la prise et le poignet (pli, déviation, place du manche)."""
	return jf.wrist_arm(knife, grip, math.radians(w[0]), math.radians(w[1]), (-0.15 - w[2]) * 0.425, -w[3] * 0.425)


def exit_model(track, joint_json):
	"""Cette méthode permet de donner la fonction t → (couteau, avant-bras) du coup : couteau de l'ajustement et poignet
	réglé jusqu'à `keep`, puis vissage du bras prolongé (même mouvement qu'à `keep`, poignet tenu) jusqu'à la sortie du
	cadre, puis raccord hors champ avec la piste publiée (prise E centrée)."""
	from scipy.interpolate import PchipInterpolator

	cfg = EXIT[track]
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	joint = json.load(open(joint_json, encoding="utf-8"))
	keep = cfg["keep"]
	fits = {int(f): bp.cf_matrix(v["cf"]) for f, v in joint["images"].items() if int(f) <= keep}
	corr = at.correction_schedule(track, rig, fits)
	wk = cfg["wrist"]
	t2, t3 = sorted(wk)[-2], sorted(wk)[-1]
	last_step = np.array(wk[t3], float) - np.array(wk[t2], float)
	after = np.array(wk[t3], float) + last_step * cfg["wrist_after"]
	knots = [0.0] + [float(t) for t in sorted(wk)] + [keep + 1.0, cfg["join_to"]]
	vals = [np.zeros(4)] + [np.array(wk[t], float) for t in sorted(wk)] + [after, np.zeros(4)]
	vals[0] = np.array([0.0, 0.0, -0.15, 0.0])  # repos : prise E centrée
	vals[-1] = vals[0]
	wcur = [PchipInterpolator(knots[:-1], [v[i] for v in vals[:-1]]) for i in range(4)]

	def wrist(t):
		"""Cette méthode permet de donner le poignet à l'instant t (tenu après keep + 1, ramené au repos au raccord)."""
		if t <= keep + 1.0:
			return [float(c(t)) for c in wcur]
		x = smooth((t - cfg["exit_to"]) / (cfg["join_to"] - cfg["exit_to"]))
		return list(after * (1 - x) + vals[0] * x)

	def early(t):
		"""Cette méthode permet de donner couteau et avant-bras jusqu'à keep (couteau ajusté, poignet en courbes)."""
		pub = gv.played(rig, track, t)[0]
		r, dp = corr(t)
		k = bp.frame(r @ pub[:3, :3], pub[:3, 3] + dp)
		return k, wrist_lower(k, grip, wrist(t))

	h = 0.25
	lo_a, lo_b = early(keep - h)[1], early(keep)[1]
	step = lo_b @ np.linalg.inv(lo_a)  # déplacement de l'avant-bras sur le dernier quart d'image

	# rotation autour de la coupe du bras (fixe, hors du cadre) : vitesse de la main gardée à keep (ω0), plus une part
	# (a) le long de ω0 et une part (b) qui courbe la trajectoire (axe ⟂ au bras et à ω0) ; jamais de roulis
	from scipy.spatial.transform import Rotation

	end_b = pf.fist_end(lo_b)
	pivot = end_b + lo_b[:3, 1] * af.FAR_END
	v_hand = (end_b - pf.fist_end(lo_a)) / h
	r = end_b - pivot
	w0 = np.cross(r, v_hand) / float(r @ r)
	m = bp.unit(np.cross(bp.unit(r), bp.unit(w0)))
	pa, pb = float(os.environ.get("EXIT_A", "0")), float(os.environ.get("EXIT_B", "0"))
	omega = w0 * (1 + pa) + m * float(np.linalg.norm(w0)) * pb
	mode = os.environ.get("EXIT_MODE", "slide")
	# glissement (S1b) : le bout du bras file dans le plan de l'écran (profondeur gardée, la vitesse en profondeur de keep
	# s'éteint), avec une accélération constante qui l'amène à la place de la main de la réf. une image plus tard ; la
	# rotation de l'avant-bras à keep s'éteint aussi (autour du bout), d'où une manche qui garde sa largeur à l'écran
	tau_z, tau_r = float(os.environ.get("EXIT_TAU_Z", "0.3")), float(os.environ.get("EXIT_TAU_R", "0.3"))
	target = [float(v) for v in os.environ.get("EXIT_TARGET", "0.15,0.78").split(",")]
	w_arm = Rotation.from_matrix(step[:3, :3]).as_rotvec() / h
	v_xy = np.array([v_hand[0], v_hand[1], 0.0])
	dz = lambda u: v_hand[2] * tau_z * (1 - math.exp(-u / tau_z))  # noqa: E731
	d1 = -(end_b[2] + dz(1.0))
	goal = np.array([(target[0] - 0.5) * 2 * bp.ASPECT * bp.K * d1, -(target[1] - 0.5) * 2 * bp.K * d1, 0.0])
	acc = 2 * (goal - np.array([end_b[0], end_b[1], 0.0]) - v_xy)
	half_piece = pf.LOWER_PIECE / 2

	def slid(t):
		"""Cette méthode permet de donner l'avant-bras glissé dans le plan de l'écran après keep."""
		u = t - keep
		ua = min(u, ACC_SPAN)  # accélération jusqu'à keep + ACC_SPAN, puis vitesse tenue
		p = end_b + v_xy * u + acc * (0.5 * ua * ua + ua * (u - ua)) + np.array([0.0, 0.0, dz(u)])
		if os.environ.get("EXIT_AIM", "1") == "1":
			# le bras vise la place de sa coupe à keep (hors du cadre) : rotation minimale de son axe, sans roulis
			# point visé : la coupe à keep, qui descend de AIM_DOWN stud par image (le bras se redresse en sortant)
			want = bp.unit(pivot + np.array([0.0, -AIM_DOWN * u, 0.0]) - p)
			cur = lo_b[:3, 1]
			ax = np.cross(cur, want)
			ang = math.atan2(float(np.linalg.norm(ax)), float(cur @ want))
			rv = bp.unit(ax) * ang if np.linalg.norm(ax) > 1e-9 else np.zeros(3)
			r = Rotation.from_rotvec(rv).as_matrix() @ lo_b[:3, :3]
		else:
			r = Rotation.from_rotvec(w_arm * tau_r * (1 - math.exp(-u / tau_r))).as_matrix() @ lo_b[:3, :3]
		return bp.frame(r, p + r[:, 1] * half_piece)

	def swept(t):
		"""Cette méthode permet de donner l'avant-bras prolongé après keep : glissement dans le plan de l'écran (slide),
		rotation autour de la coupe (pivot) ou vissage du dernier quart d'image prolongé (screw)."""
		if mode == "slide":
			return slid(min(t, cfg["exit_to"]))
		span = cfg["exit_to"] - keep
		x = min(t - keep, span)
		# vitesse linéaire de 1 à rate_end sur la sortie : avance = intégrale, en images
		s = x - (1 - cfg["rate_end"]) * x * x / (2 * span)
		if mode == "screw":
			return screw_power(step, s / h) @ lo_b
		rot = Rotation.from_rotvec(omega * s).as_matrix()
		return gv.rotate_about(lo_b, pivot, rot)

	unit = lambda w: np.linalg.inv(wrist_lower(np.eye(4), grip, w))  # couteau = avant-bras · unit  # noqa: E731

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if t <= keep:
			return early(t)
		if t <= cfg["exit_to"]:
			lo = swept(t)
			return lo @ unit(wrist(t)), lo
		lo_e = swept(cfg["exit_to"])
		if t >= cfg["join_to"]:
			k = gv.played(rig, track, t)[0]
			return k, wrist_lower(k, grip, vals[0])
		# raccord : l'avant-bras glisse de la fin de la sortie (tenue) vers celui de la piste publiée
		kp = gv.played(rig, track, t)[0]
		lo_p = wrist_lower(kp, grip, vals[0])
		x = smooth((t - cfg["exit_to"]) / (cfg["join_to"] - cfg["exit_to"]))
		lo = blend_pose(lo_e, lo_p, x)
		return lo @ unit(wrist(t)), lo

	return pose, rig, fits


def build(track, joint_json, out_dir):
	"""Cette méthode permet de construire la piste du coup avec sortie de cadre (exit_model), de l'exporter au format de
	make_rbxm.luau (clés aux quarts d'image pendant le coup), de la contrôler telle que Roblox la joue et d'écrire les
	mesures d'écran par quart d'image."""
	os.makedirs(out_dir, exist_ok=True)
	cfg = at.TRACKS[track]
	pose, rig, fits = exit_model(track, joint_json)
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	dense = {round(1 + 0.25 * i, 2) for i in range(int((EXIT[track]["join_to"] - 1) / 0.25) + 1)}
	keys = sorted(set(float(v) for v in range(cfg["last"] + 1)) | dense)
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = rig.transforms(rig.placed(k, lo))
		frames.append({"t": round(t / at.FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": track, "loop": False, "frames": frames, "markers": [{"name": n, "t": tt} for n, tt in ea.MARKERS[track]], "parents": ea.PARENTS}
	json.dump(anim, open(os.path.join(out_dir, f"anim_{track}.json"), "w", encoding="utf-8"))
	print(track, len(frames), "clés, durée", frames[-1]["t"], "s, marqueurs", anim["markers"])
	at.check(track, rig, g, anim, fits, out_dir)
	rows = mesure(track, os.path.join(out_dir, f"anim_{track}.json"), os.path.join(HERE, "retarget", "source", f"anim_{track}.json"))
	json.dump(rows, open(os.path.join(out_dir, f"ecran_{track}.json"), "w", encoding="utf-8"), indent=1)


AIM_DOWN = float(os.environ.get("EXIT_AIM_DOWN", "0.15"))  # descente du point visé par le bras pendant la sortie (stud / image)
ACC_SPAN = float(os.environ.get("EXIT_ACC_SPAN", "0.5"))  # durée de l'accélération de la sortie en glissement (images)
REST_WRIST = (0.0, 0.0, -0.15, 0.0)  # prise E centrée telle quelle
PLI_LIMIT, DEV_LIMIT = 45.0, 25.0  # poignet (degrés) : bornes de joint_fit.py
NDOWN = 10  # réglages de la redescente : cloche (3), contrôle (3), rythme du poignet (1), S (3)
DIR_SCALE = float(os.environ.get("STAB_DIR_SCALE", "4"))  # degrés d'écart de l'angle du bout du bras qui pèsent 1
REDO_MODE = os.environ.get("STAB_REDO_MODE", "bras")  # redescente refaite côté bras (« bras ») ou côté couteau (« couteau »)
CUT_WEIGHT = float(os.environ.get("STAB_CUT_WEIGHT", "400"))  # coude et coupe hors du cadre, face au suivi de la direction
# Stab : redescente refaite entre `down` (bras encore levé, réf. et publié d'accord) et le repos, atteint à `rest_at`
STAB = {"last": 36, "down": float(os.environ.get("STAB_DOWN", "18")), "rest_at": float(os.environ.get("STAB_REST", "28"))}


def stab_model(redo=True):
	"""Cette méthode permet de donner la fonction t → (couteau, avant-bras) du Stab : couteau de la piste publiée, avant-bras
	porté par la prise E centrée ; si `redo`, redescente refaite d'un seul mouvement (rotation par Slerp, position sur la
	trajectoire publiée recalée pour finir au repos sans le dépasser, vitesse en cloche)."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	t0, t1 = STAB["down"], STAB["rest_at"]
	k0 = gv.played(rig, "Stab", t0)[0]
	k_rest = gv.played(rig, "Stab", STAB["last"])[0]
	# trajectoire publiée du centre du couteau, paramétrée par la longueur parcourue (sans ses arrêts ni ses retours)
	ts = np.arange(t0, STAB["last"] + 1e-9, 0.05)
	path = np.array([gv.played(rig, "Stab", t)[0][:3, 3] for t in ts])
	cut = int(np.argmin([np.linalg.norm(p - k_rest[:3, 3]) for p in path]))  # point le plus proche du repos
	path = path[: cut + 1]
	path[-1] = k_rest[:3, 3]
	seg = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
	from scipy.spatial.transform import Rotation, Slerp

	slerp = Slerp([0, 1], Rotation.from_matrix(np.stack([k0[:3, :3], k_rest[:3, :3]])))

	def knife(t):
		"""Cette méthode permet de donner le couteau à l'instant t (publié hors de la redescente)."""
		if not redo or t <= t0:
			return gv.played(rig, "Stab", t)[0]
		if t >= t1:
			return k_rest
		x = smooth((t - t0) / (t1 - t0))
		d = x * seg[-1]
		p = np.array([np.interp(d, seg, path[:, i]) for i in range(3)])
		return bp.frame(slerp([x]).as_matrix()[0], p)

	# poignet de l'aller : pli et déviation qui gardent l'avant-bras dans la direction publiée (prise E centrée, manche
	# au même point de la section), un quart d'image après l'autre en partant du précédent ; puis ramené au repos sur la
	# redescente
	from scipy.optimize import least_squares

	step = 0.25
	tw = np.arange(0.0, t0 + 1e-9, step)
	wts = []
	x = np.zeros(2)
	for t in tw:
		k = gv.played(rig, "Stab", t)[0]
		want = gv.played(rig, "Stab", t)[1][:3, 1]

		def res(v, k=k, want=want, prev=x.copy()):
			"""Cette méthode permet de mesurer l'écart de direction de l'avant-bras à la publiée, coude et coupe dans le
			cadre, l'écart au quart d'image précédent et un rappel au neutre."""
			lo = wrist_lower(k, grip, (v[0], v[1], REST_WRIST[2], REST_WRIST[3]))
			return np.r_[(lo[:3, 1] - want) * 10.0, jf.frame_penalty(lo) * CUT_WEIGHT, (v - prev) * 0.05, v * 0.002]

		x = least_squares(res, x, bounds=([-PLI_LIMIT, -DEV_LIMIT], [PLI_LIMIT, DEV_LIMIT]), diff_step=1e-3).x
		wts.append(x.copy())
	wts = np.array(wts)
	w_end = wts[-1]

	def wrist_at(t):
		"""Cette méthode permet de donner (pli, déviation) à l'instant t : suivi de la publiée à l'aller, ramené à zéro sur
		la redescente (vitesse en cloche)."""
		if t <= t0:
			return np.array([np.interp(t, tw, wts[:, i]) for i in range(2)])
		if not redo:
			return np.array([np.interp(min(t, t0), tw, wts[:, i]) for i in range(2)]) * (1 - smooth((t - t0) / (t1 - t0)))
		return w_end * (1 - smooth((t - t0) / (t1 - t0)))

	# redescente côté bras : l'avant-bras tourne d'un seul tenant (Slerp) de sa pose à t0 à celle du repos, son bout suit
	# une courbe qui descend d'abord puis va à gauche (Bézier dont le point de contrôle garde l'écart latéral de t0 et
	# prend la hauteur du repos), le couteau suit par la prise, poignet ramené au neutre
	k_t0 = gv.played(rig, "Stab", t0)[0]
	lo_t0 = wrist_lower(k_t0, grip, (w_end[0], w_end[1], REST_WRIST[2], REST_WRIST[3]))
	lo_rest = wrist_lower(k_rest, grip, REST_WRIST)
	arm_slerp = Slerp([0, 1], Rotation.from_matrix(np.stack([lo_t0[:3, :3], lo_rest[:3, :3]])))
	p0, p1 = pf.fist_end(lo_t0), pf.fist_end(lo_rest)
	ctrl = np.array([p0[0], p1[1], (p0[2] + p1[2]) / 2])
	half = pf.LOWER_PIECE / 2

	g = gv.Grip(os.environ["KNIFE_POINTS"])
	shape = {"v": np.zeros(NDOWN)}
	# vitesse du bout du bras juste avant t0 (aller), pour repartir sans à-coup
	k_b = gv.played(rig, "Stab", t0 - 0.25)[0]
	w_b = wrist_at(t0 - 0.25)
	v_pre = (p0 - pf.fist_end(wrist_lower(k_b, grip, (w_b[0], w_b[1], REST_WRIST[2], REST_WRIST[3])))) / 0.25

	def timing(u, c):
		"""Cette méthode permet de donner l'avancement de la redescente (0 → 1) : Hermite qui part à la vitesse de l'aller
		le long de la courbe (point de contrôle c) et arrive au repos à vitesse nulle."""
		u = min(max(u, 0.0), 1.0)
		tangent = 2 * (c - p0)
		s0 = float(np.clip(v_pre @ tangent / max(float(tangent @ tangent), 1e-9) * (t1 - t0), 0.0, 2.5))
		return s0 * (u - 2 * u * u + u**3) + 3 * u * u - 2 * u**3

	def arm_down(t, v=None):
		"""Cette méthode permet de donner (couteau, avant-bras) sur la redescente côté bras : Slerp de l'avant-bras corrigé
		par deux rotations nulles aux bouts (une en cloche, une en S), bout sur une Bézier dont le point de contrôle est
		réglé, poignet ramené au neutre à un rythme réglé (exposant)."""
		v = shape["v"] if v is None else v
		rm, dc, q, rm2 = v[:3], v[3:6], v[6], v[7:10]
		x = timing((t - t0) / (t1 - t0), ctrl + dc)
		bump = rm * 4 * x * (1 - x) + rm2 * 10.4 * x * (1 - x) * (1 - 2 * x)
		r = Rotation.from_rotvec(bump).as_matrix() @ arm_slerp([x]).as_matrix()[0]
		c = ctrl + dc
		end = (1 - x) ** 2 * p0 + 2 * x * (1 - x) * c + x * x * p1
		lo = bp.frame(r, end + r[:, 1] * half)
		w = w_end * (1 - x) ** math.exp(q)
		return lo @ np.linalg.inv(wrist_lower(np.eye(4), grip, (w[0], w[1], REST_WRIST[2], REST_WRIST[3]))), lo

	def down_residuals(v):
		"""Cette méthode permet de mesurer, sur la redescente, ce qui fait un mouvement parasite : angle du bout du bras
		qui s'écarte de la droite entre ses deux valeurs, grand axe visible qui remonte, bout qui revient en arrière, et
		les seuils (coude et coupe hors du cadre, lame hors du bras)."""
		ts = np.arange(t0, t1 + 1e-9, 0.25)
		a0, a1 = gv.arm_dir(lo_t0), gv.arm_dir(lo_rest)
		tip_rest = screen(bp.point(k_rest, g.kp.tip))
		end_rest = screen(pf.fist_end(lo_rest))
		out, prev = [], None
		for t in ts:
			k, lo = arm_down(t, v)
			x = (t - t0) / (t1 - t0)
			out.append((gv.arm_dir(lo) - (a0 + (a1 - a0) * x)) / DIR_SCALE)
			ax = mask_axis(arm_mask(lo))[0]
			end = screen(pf.fist_end(lo))
			tip = screen(bp.point(k, g.kp.tip))
			# rotations restantes jusqu'au repos (degrés) : elles ne doivent que décroître
			rk = math.degrees(Rotation.from_matrix(k_rest[:3, :3] @ k[:3, :3].T).magnitude())
			ra = math.degrees(Rotation.from_matrix(lo_rest[:3, :3] @ lo[:3, :3].T).magnitude())
			out.append(jf.frame_penalty(lo) * 400.0)
			out.append(max(0.0, g.measure(k, lo)["lame_dans_bras_stud"] - 0.02) * 100.0)
			out.append(max(0.0, tip[1] - tip_rest[1] - 0.02) * 100.0)  # la pointe ne passe pas sous sa place de repos
			out.append(max(0.0, end[1] - end_rest[1] - 0.01) * 200.0)  # le bout du bras non plus
			if prev is not None:
				pax, pend, prk, pra = prev
				out.append(max(0.0, (ax or 0) - (pax or 0)) / 2.0 if ax is not None and pax is not None else 0.0)
				out.append(max(0.0, end[0] - pend[0]) * 200.0)
				out.append(max(0.0, pend[1] - end[1]) * 200.0)
				out.append(max(0.0, rk - prk) / 2.0)
				out.append(max(0.0, ra - pra) / 2.0)
			prev = (ax, end, rk, ra)
		out.extend(v * 0.5)
		return np.array(out)

	if redo and REDO_MODE == "bras" and os.environ.get("STAB_FIT", "1") == "1":
		sol = least_squares(down_residuals, np.zeros(NDOWN), diff_step=1e-2, max_nfev=120)
		shape["v"] = sol.x
		print("redescente : coût", round(float(np.sum(down_residuals(np.zeros(NDOWN)) ** 2) / 2), 2), "->", round(float(sol.cost), 2), "réglages", np.round(sol.x, 3))

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) à l'instant t (images)."""
		if redo and REDO_MODE == "bras" and t > t0:
			return arm_down(min(t, t1))
		k = knife(t)
		w = wrist_at(t)
		return k, wrist_lower(k, grip, (w[0], w[1], REST_WRIST[2], REST_WRIST[3]))

	pose.wrist = (tw, wts)
	return pose, rig


def build_stab(out_dir, redo=True):
	"""Cette méthode permet de construire le Stab (prise E centrée, redescente refaite), de l'exporter au format de
	make_rbxm.luau (clés aux images, quarts d'image pendant la redescente), et d'écrire les mesures d'écran par quart
	d'image (publié / nouveau)."""
	os.makedirs(out_dir, exist_ok=True)
	pose, rig = stab_model(redo)
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	pub = json.load(open(os.path.join(HERE, "retarget", "source", "anim_Stab.json"), encoding="utf-8"))
	# clés : celles de la piste publiée (aller validé), plus les quarts d'image de la redescente
	keys = sorted({round(f["t"] * at.FPS, 4) for f in pub["frames"]} | {round(STAB["down"] + 0.25 * i, 2) for i in range(int((STAB["rest_at"] - STAB["down"]) / 0.25) + 1)})
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = rig.transforms(rig.placed(k, lo))
		frames.append({"t": round(t / at.FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": "Stab", "loop": False, "frames": frames, "markers": [{"name": n, "t": tt} for n, tt in ea.MARKERS["Stab"]], "parents": ea.PARENTS}
	path = os.path.join(out_dir, "anim_Stab.json")
	json.dump(anim, open(path, "w", encoding="utf-8"))
	print("Stab", len(frames), "clés, durée", frames[-1]["t"], "s, marqueurs", anim["markers"])
	rows = mesure("Stab", path, os.path.join(HERE, "retarget", "source", "anim_Stab.json"))
	json.dump(rows, open(os.path.join(out_dir, "ecran_Stab.json"), "w", encoding="utf-8"), indent=1)
	worst = {
		"anneau": max(r["a"]["anneau_hors"] for r in rows),
		"lame_dans_bras": max(r["a"]["lame_dans_bras"] for r in rows),
		"axe_min": min(r["a"]["axe_dans_bras"] for r in rows),
		"section": max(max(abs(v) for v in r["a"]["section"]) for r in rows),
		"coude_coupe": max(r["a"]["coude_coupe_cadre"] for r in rows),
	}
	print("Stab pire (images et quarts) :", worst)
	render = {}
	for i in range(STAB["last"] + 1):
		p = at.played_anim(rig, anim, i)
		render[f"Stab_{i:04d}"] = {n: bp.cf_list(p[n]) for n in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
	json.dump(render, open(os.path.join(out_dir, "frames_Stab.json"), "w", encoding="utf-8"))


if __name__ == "__main__":
	if sys.argv[1] == "build":
		build(sys.argv[2], sys.argv[3], sys.argv[4])
		sys.exit(0)
	if sys.argv[1] == "stab":
		build_stab(sys.argv[2], os.environ.get("STAB_REDO", "1") == "1")
		sys.exit(0)
	if sys.argv[1] == "options":
		res = options(sys.argv[2])
		if len(sys.argv) > 3:
			json.dump({str(f): rows for f, rows in res.items()}, open(sys.argv[3], "w", encoding="utf-8"))
		for f, rows in res.items():
			print("image", f, len(rows), "poses qui tiennent les seuils")
			# hauteur : moyenne du bord haut aux colonnes (None = le bras n'y passe pas, compté bas)
			def low(r):
				"""Cette méthode permet de résumer la hauteur du bras (plus grand = plus bas)."""
				return float(np.mean([1.0 if v is None else v for v in r[4]]))
			for thr in (0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8):
				cand = [r for r in rows if low(r) >= thr]
				if cand:
					best = max(cand, key=lambda r: (r[5], low(r)))
					print(f"  bras ≥ {thr:.2f} : meilleure lame visible {best[5]:.2f} avec pli {best[0]} dév {best[1]} ox {best[2]} oz {best[3]} haut {best[4]} angle {best[6]} section {best[7]}")
	elif sys.argv[1] == "mesure":
		last = float(os.environ["LAST"]) if "LAST" in os.environ else None
		for r in mesure(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None, last):
			a = r["a"]
			line = f"{r['image']:5.2f} bout {a['bout']} écran {a['bras_ecran']:.2f} axe_vis {a['bras_axe']} haut {a['bras_haut']} sortie {a['sortie_bras']} angle {a['angle_bras']:6.1f} côté {a['cote_lame']:+d} ({a['lame_a_axe_px']:6.1f}px) cadre {a['lame_dans_cadre']:.2f} vis {a['lame_visible']:.2f} coude/coupe {a['coude_coupe_cadre']:.2f} sect {a['section']} axe {a['axe_dans_bras']:.2f} ann {a['anneau_hors']:.3f} lame {a['lame_dans_bras']:.3f}"
			print(line)
