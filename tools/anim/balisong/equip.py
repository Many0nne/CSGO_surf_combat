"""Equip du balisong (#725, T2) : le couteau fermé vient de la caméra, le bras s'étend vers l'horizon, un coup de poignet
ouvre la lame par inertie dans le plan de la profondeur, et l'élan se couche au repos. Un seul geste, sans arrêt : les
vitesses du bras, de la lame et du manche libre sont des bosses uniques (contrôle : measure.py)."""

import numpy as np
from scipy.interpolate import CubicSpline
from scipy.spatial.transform import Rotation as Rot, RotationSpline

import rig

END = 0.90
OPEN = (0.08, 0.45)  # départ du manche libre, claquement
# pose du manche tenu : instant visé (indicatif, l'allure vient de `pace`), pivots à l'écran (x, y de 0 à 1), profondeur, direction du manche tenu (pivots -> bout)
# et côté +y (celui du bras et du passage de la lame), espace caméra
PATH = [
	(0.00, 0.60, 1.30, 0.95, (0.30, -0.80, 0.52), (0.10, -0.50, -0.86)),
	(0.11, 0.60, 0.82, 1.65, (0.32, -0.62, 0.72), (0.10, -0.72, -0.68)),
	(0.24, 0.605, 0.60, 2.50, (0.36, -0.40, 0.84), (0.08, -0.90, -0.42)),
	(0.37, 0.61, 0.555, 3.05, (0.42, -0.30, 0.86), (0.05, -0.96, -0.29)),
	(0.50, 0.625, 0.615, 3.15, (0.62, -0.32, 0.72), (0.00, -0.94, -0.34)),
	(0.64, 0.655, 0.725, 3.00, (0.80, -0.42, 0.42), (-0.12, -0.80, 0.30)),
]


def frame(z, y):
	"""Cette méthode permet de rendre l'orientation de la Handle d'après la direction du manche et le côté du bras."""
	z = np.array(z) / np.linalg.norm(z)
	x = np.cross(np.array(y), z)
	x /= np.linalg.norm(x)
	return np.column_stack([x, np.cross(z, x), z])


def fold(p):
	"""Cette méthode permet de rendre (lame, course du manche libre) pour un avancement p de l'ouverture (0 fermé, 1
	ouvert) : la lame s'ouvre à mi-vitesse du manche libre, les deux butent ensemble."""
	return 180 * (1 - p**1.12), 360 * (1 - p)


def throw(handle_at):
	"""Cette méthode permet de rendre l'avancement de l'ouverture sur une horloge fine, lorsque la pointe de la lame (et,
	pour une part, le bout du manche libre) doit garder la même vitesse du lancement à la butée malgré les mouvements du bras : à chaque pas, l'ouverture fournit ce
	que le bras ne donne pas. La vitesse tenue est cherchée pour que la butée tombe à OPEN[1]."""
	clock = np.arange(OPEN[0], OPEN[1] + 1e-9, 1 / 960)
	poses = [handle_at(t) for t in clock]

	def ends(m, p):
		return rig.knife_points(*fold(p))[[1, 3]] @ m[:3, :3].T + m[:3, 3]

	def rate(a, b):
		# le manche libre va environ 2,4 fois plus vite que la lame : ramené à la même échelle
		v = np.linalg.norm(b - a, axis=1) * 960
		return 0.6 * v[0] + 0.4 * v[1] / 2.4

	start = rate(ends(poses[0], 0), ends(poses[1], 0))

	def run(speed):
		p, out = 0.0, [0.0]
		for i in range(1, len(clock)):
			u = min((clock[i] - OPEN[0]) / 0.12, 1)
			want = start + (speed - start) * u * u * (3 - 2 * u)
			here, lo, hi = ends(poses[i - 1], p), p, p + 0.03
			for _ in range(18):
				mid = (lo + hi) / 2
				lo, hi = (mid, hi) if rate(here, ends(poses[i], mid)) < want else (lo, mid)
			p = max(lo, p + 1e-4)
			out.append(p)
		return np.array(out)

	lo, hi = start, 60.0
	for _ in range(22):
		mid = (lo + hi) / 2
		lo, hi = (mid, hi) if run(mid)[-1] < 1 else (lo, mid)
	p = np.minimum(run(hi), 1)
	p[-1] = 1
	return clock, p


def pace(t):
	"""Cette méthode permet de rendre l'allure du bras : lancé dès l'entrée, il décroît sans jamais remonter ni s'arrêter
	avant le repos (une seule bosse)."""
	t = np.asarray(t, float)
	rise = np.clip(t / 0.07, 0, 1)
	fall = np.clip((t - 0.10) / (END - 0.10), 0, 1)
	return (0.35 + 0.65 * rise * rise * (3 - 2 * rise)) * (1 - fall) ** 1.25 * (1 + 1.1 * fall)


def keys(ctx):
	"""Cette méthode permet de rendre les clés de l'Equip (120 i/s) : trajet passant par PATH, parcouru à l'allure `pace`."""
	home = ctx["home"]
	pos = [[(x - 0.5) * 32 / 9 * d, (0.5 - y) * 2 * d, -d] for _, x, y, d, _, _ in PATH] + [home[:3, 3]]
	rots = np.array([frame(z, y) for *_, z, y in PATH] + [home[:3, :3]])
	hold = np.array([0, 0, 1.1])
	grips = np.array(pos) + rots @ hold
	# abscisse du trajet : chemin du poing et rotation du bras (0,9 stud par radian : la pointe de la lame la voit)
	turn = Rot.from_matrix(np.einsum("nji,njk->nik", rots[:-1], rots[1:])).magnitude()
	s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(grips, axis=0), axis=1) + 0.9 * turn)])
	p, r = CubicSpline(s, grips), RotationSpline(s, Rot.from_matrix(rots))
	fine = np.linspace(0, s[-1], 4000)
	step = np.linalg.norm(np.diff(p(fine), axis=0), axis=1) + 0.9 * (r(fine[:-1]).inv() * r(fine[1:])).magnitude()
	walked = np.concatenate([[0], np.cumsum(step)]) / step.sum()
	clock = np.linspace(0, END, 4000)
	done = np.concatenate([[0], np.cumsum((pace(clock[1:]) + pace(clock[:-1])) / 2)])
	times = np.unique(np.round(np.append(np.arange(0, END, 1 / 120), END), 5))

	def handle_at(t):
		u = np.interp(np.interp(t, clock, done / done[-1]), walked, fine)
		m = np.eye(4)
		m[:3, :3] = r(u).as_matrix()
		m[:3, 3] = p(u) - m[:3, :3] @ hold
		return m

	ql, course = fold(np.interp(times, *throw(handle_at)))
	k = np.clip((times - OPEN[1]) / 0.07, 0, 1)
	course = course + 3 * np.sin(np.pi * k) * (1 - k)  # petit rebond contre la butée
	across = rig.weld(55, (-0.42, 0, 1.30), 0.75, ctx["idle"])  # bras derrière le couteau vu de l'œil : l'ouverture se voit
	ctx = dict(ctx, across=across)
	loose = rig.latch(times, course)
	out = []
	for i, t in enumerate(times):
		h = home if t == END else handle_at(t)
		w = 1 - float(np.clip((t - 0.46) / 0.42, 0, 1))
		out.append(rig.key(ctx, t, h, w * w * (3 - 2 * w), float(ql[i]), float(course[i]), loose[i], rig.ease((0.87 - t) / 0.40)))
	return out
