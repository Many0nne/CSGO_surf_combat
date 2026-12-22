"""Equip du balisong (#725) d'après le Draw 1 de CS:GO : le couteau fermé monte debout, talon vers nous ; le manche libre
part à droite et passe par le haut, la main roule d'un quart de tour, la lame sort VERS LA CAMÉRA puis file vers l'horizon,
et l'élan se couche au repos. Un seul geste : le bras ralentit sans jamais s'arrêter (contrôle : measure.py)."""

import numpy as np
from scipy.interpolate import CubicSpline
from scipy.spatial.transform import Rotation as Rot, RotationSpline

import rig

END = 0.90
SETTLE = 0.45  # début du ralenti final
OPEN = (0.09, 0.44)  # départ du manche libre, claquement
# manche tenu : instant, pivots à l'écran (x, y de 0 à 1), profondeur, direction du
# manche (pivots -> bout) et côté +y, espace caméra. +y est le côté par où sort la lame : vers la droite à l'entrée, vers
# nous à l'ouverture (l'inverse, +y vers le fond, faisait venir la lame d'en bas : rejeté par l'utilisateur)
PATH = [
	(0.00, 0.86, 1.12, 1.85, (-0.25, -0.85, 0.45), (0.95, -0.10, 0.20)),
	(0.08, 0.78, 0.71, 2.05, (-0.24, -0.88, 0.38), (0.95, -0.12, 0.25)),
	(0.16, 0.705, 0.49, 2.35, (-0.14, -0.92, 0.34), (0.88, -0.05, 0.48)),
	(0.24, 0.625, 0.44, 2.76, (0.06, -0.94, 0.26), (0.50, 0.10, 0.85)),
	(0.31, 0.575, 0.485, 3.10, (0.26, -0.92, 0.20), (-0.30, 0.10, 0.95)),
	(0.38, 0.56, 0.54, 3.36, (0.42, -0.87, 0.14), (-0.48, -0.02, 0.88)),
	(0.46, 0.575, 0.605, 3.46, (0.57, -0.79, 0.08), (-0.46, -0.18, 0.87)),
	(0.56, 0.62, 0.695, 3.26, (0.73, -0.67, 0.02), (-0.35, -0.38, 0.85)),
]


def frame(z, y):
	"""Cette méthode permet de rendre l'orientation de la Handle d'après la direction du manche et le côté du bras."""
	z = np.array(z) / np.linalg.norm(z)
	x = np.cross(np.array(y), z)
	x /= np.linalg.norm(x)
	return np.column_stack([x, np.cross(z, x), z])


def fold(course):
	"""Cette méthode permet de rendre l'angle de la lame pour une course du manche libre (360 fermé -> 0 ouvert) : la lame
	reste au manche tenu pendant le premier demi-tour, puis le manche libre l'emporte et les deux tournent d'un bloc."""
	return 180 - 28 * np.logaddexp(0, (180 - course) / 28)


def throw(times):
	"""Cette méthode permet de rendre la course du manche libre : lancé par la montée du bras, il garde son élan jusqu'à la
	butée, sans ralentir en chemin, puis un petit rebond."""
	clock = np.linspace(*OPEN, 2000)
	u = np.clip((clock - OPEN[0]) / 0.12, 0, 1)
	speed = 0.12 + 0.88 * u * u * (3 - 2 * u)
	p = np.concatenate([[0], np.cumsum((speed[1:] + speed[:-1]) / 2)])
	k = np.clip((times - OPEN[1]) / 0.08, 0, 1)
	return 360 * (1 - np.interp(times, clock, p / p[-1])) + 4 * np.sin(np.pi * k) * (1 - k)


def pace(t):
	"""Cette méthode permet de rendre l'instant lu sur le trajet : celui de PATH jusqu'à SETTLE, puis l'élan s'éteint
	doucement jusqu'au repos (vitesse nulle à END seulement)."""
	d = np.maximum(np.asarray(t, float) - SETTLE, 0)
	return np.asarray(t, float) - d * d / (2 * (END - SETTLE))


def keys(ctx):
	"""Cette méthode permet de rendre les clés de l'Equip (120 i/s) : trajet passant par PATH aux instants dits."""
	home = ctx["home"]
	pos = [[(x - 0.5) * 32 / 9 * d, (0.5 - y) * 2 * d, -d] for _, x, y, d, _, _ in PATH] + [home[:3, 3]]
	rots = np.array([frame(z, y) for *_, z, y in PATH] + [home[:3, :3]])
	hold = np.array([0, 0, 1.0])
	when = [k[0] for k in PATH] + [float(pace(END))]
	p, r = CubicSpline(when, np.array(pos) + rots @ hold), RotationSpline(when, Rot.from_matrix(rots))
	times = np.unique(np.round(np.append(np.arange(0, END, 1 / 120), END), 5))

	def handle_at(t):
		m = np.eye(4)
		m[:3, :3] = r(pace(t)).as_matrix()
		m[:3, 3] = p(pace(t)) - m[:3, :3] @ hold
		return m

	course = throw(times)
	ql = np.where(times < OPEN[1], fold(course), 0)
	loose = rig.latch(times, course)
	return [rig.key(ctx, t, home if t == END else handle_at(t), float(ql[i]), float(course[i]), loose[i]) for i, t in enumerate(times)]
