"""Equip du balisong (#725) d'après le Draw 1 de CS:GO : le couteau fermé monte debout, talon vers nous ; le manche libre
part à droite et passe par le haut, la main roule d'un quart de tour, la lame sort VERS LA CAMÉRA puis file vers l'horizon,
puis la main garde son élan jusqu'au repos, sans jamais ralentir pour repartir (contrôle : measure.py). Le couteau sort
un peu décalé dans la main, pour montrer ses deux branches, et s'y recentre pendant le coup de poignet."""

import numpy as np
from scipy.interpolate import BSpline, CubicSpline
from scipy.optimize import brentq, least_squares
from scipy.spatial.transform import Rotation as Rot, RotationSpline

import rig

END = 1.20  # le verrou d'equip du jeu (EquipTime, 1 s) n'en dépend pas : une attaque coupe le tassement
STRIKE = 0.44  # butée : ensuite, la main suit son élan (after)
# suite du coup à l'écran (pixels 1920 x 1080), de la butée au repos : par où passe le bout du bras et quand il se pose. La
# butée le lance déjà vers le repos : il balaie vers la droite, passe un peu dessous et revient en crochet. Faire remonter la
# main avant de la laisser retomber (E5) = deux demi-tours, vus comme un arrêt.
WRIST = [(1222, 742), (1330, 806), (1388, 872), (1386, 902)]
SETTLED = 1.08
DEPTH = [(0.54, 3.80), (0.68, 3.62), (0.86, 3.25)]  # profondeur du bout du bras : le coup part vers l'avant, puis revient
WRIST_TURN = (8.5, 0.70)  # le poignet se redresse comme un ressort amorti (rad/s, amortissement) : il dépasse un peu
BEND = (0.90, 0.26)  # le bras se replie comme au repos : plus tôt, le coude se voit au bout du balayage (départ, durée)
# couteau décalé vers la caméra à la sortie (repère Handle, studs) : au milieu de la main, le bras cache la branche tenue ;
# à 0,24 et 0,30 stud elle affleure et perce le bras par éclats, à 0,35 elle est entière. Aucune rotation. Recentrage (départ,
# durée) : A pendant que les pièces tournent vite, fini avant la butée (parti plus tard, le bras s'arrête presque à 0,26 s) ;
# B étalé sur la redescente
ASIDE = 0.35 * np.array([np.cos(np.radians(35)), -np.sin(np.radians(35)), 0])
CENTRE_A, CENTRE_B = (0.20, 0.23), (0.44, 0.52)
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


# marqueur lu par le jeu (AnimationSounds.Equip) : son de sortie, à l'instant de la piste M9 jouée jusque-là
SOUND = 0.3


def throw(times):
	"""Cette méthode permet de rendre la course du manche libre : lancé par la montée du bras, il garde son élan jusqu'à la
	butée, sans ralentir en chemin, puis un petit rebond."""
	clock = np.linspace(*OPEN, 2000)
	u = np.clip((clock - OPEN[0]) / 0.12, 0, 1)
	speed = 0.12 + 0.88 * u * u * (3 - 2 * u)
	p = np.concatenate([[0], np.cumsum((speed[1:] + speed[:-1]) / 2)])
	k = np.clip((times - OPEN[1]) / 0.08, 0, 1)
	return 360 * (1 - np.interp(times, clock, p / p[-1])) + 4 * np.sin(np.pi * k) * (1 - k)


def glide(start, speed, via, rest, times, end):
	"""Cette méthode permet de rendre le trajet à l'écran d'un point lancé à `speed` (px/s) qui passe par `via` et se pose à
	`end` : la vitesse le long du trajet ne fait que décroître, jamais de creux."""
	pts = np.array([start, *via, rest], float)
	s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
	v0 = np.linalg.norm(speed)
	curve = CubicSpline(s, pts, bc_type=((1, speed / v0), (2, np.zeros(2))))
	fine = np.linspace(0, s[-1], 4000)
	arc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(curve(fine), axis=0), axis=1))])
	u = np.linspace(0, 1, 4000)
	run = lambda p: np.concatenate([[0], np.cumsum((1 - u[1:] ** p) ** 1.7 + (1 - u[:-1] ** p) ** 1.7)]) / 2 / (len(u) - 1)
	p = brentq(lambda p: run(p)[-1] * v0 * (end - STRIKE) - arc[-1], 0.2, 30)
	done = np.interp((times - STRIKE) / (end - STRIKE), u, run(p) * v0 * (end - STRIKE))
	return curve(np.interp(done, arc, fine))


def grip(idle, centre, t):
	"""Cette méthode permet de rendre la prise à l'instant t : décalée à la sortie, celle du repos une fois recentrée."""
	m = idle.copy()
	m[:3, 3] += ASIDE * (1 - rig.ease((t - centre[0]) / centre[1]))
	return m


def after(home, idle, centre, state, speed, times):
	"""Cette méthode permet de rendre la suite du coup : la pose de la main, courbe lisse lancée à la vitesse de la butée et
	posée au repos. Le bout du bras suit WRIST à l'écran, le poignet se redresse, la pointe suit sans jamais réaccélérer."""
	rest = rig.to_state(home, home)
	grid = np.linspace(STRIKE, END, 77)

	def marks(clock):
		welds = [grip(idle, centre, t) for t in clock]
		return np.array([[w[:3, 3] - w[:3, 1] * rig.LOWER / 2, [0, rig.Y_BLADE, -rig.BLADE]] for w in welds])

	during = marks(grid)

	def seen(s, where):
		r = Rot.from_rotvec(s[:, 3:]).as_matrix() @ home[:3, :3]
		p = (s[:, :3] - r @ rig.HOLD)[:, None] + np.einsum("nij,nkj->nki", r, where)
		return rig.project(p) * [1920, 1080], -p[:, 0, 2]

	(a, da), (b, db) = seen(state[None], during[:1]), seen((state + speed * 1e-4)[None], during[:1])
	final, depth_end = seen(rest[None], during[-1:])
	want = glide(a[0, 0], (b - a)[0, 0] / 1e-4, WRIST, final[0, 0], grid, SETTLED)
	deep = CubicSpline(*zip((STRIKE, da[0]), *DEPTH, (END, depth_end[0])), bc_type=((1, (db - da)[0] / 1e-4), (1, 0.0)))(grid)
	turn = rig.settle(grid, state[3:], speed[3:], lambda t: np.zeros(3), *WRIST_TURN)

	deg, inner = 5, 11
	knots = np.concatenate([[STRIKE] * deg, np.linspace(STRIKE, END, inner), [END] * deg])
	n = len(knots) - deg - 1
	first = np.array([state, state + speed * (knots[deg + 1] - STRIKE) / deg])  # position et vitesse de la butée
	basis = BSpline(knots, np.eye(n), deg)
	at, jerk = basis(grid), basis.derivative(3)(grid)
	points = lambda x: np.concatenate([first, x.reshape(-1, 6), [rest] * 3])

	def cost(x):
		c = points(x)
		s = at @ c
		px, z = seen(s, during)
		v = np.linalg.norm(np.diff(px, axis=0), axis=2) / (grid[1] - grid[0])
		again = np.maximum(np.diff(v, axis=0) + 4, 0)  # px/s gagnés d'un pas à l'autre : jamais, la vitesse décroît
		return np.concatenate([((px[:, 0] - want) / 6).ravel(), (z - deep) / 0.08, ((s[:, 3:] - turn) / 0.06).ravel(), (again / 6).ravel(), ((jerk @ c) / 4000).ravel()])

	w = np.linspace(0, 1, n - 5)[:, None]
	x = least_squares(cost, (state + (rest - state) * w).ravel(), max_nfev=60).x
	return basis(times) @ points(x)


def keys(ctx, centre=CENTRE_A):
	"""Cette méthode permet de rendre les clés de l'Equip (120 i/s) : trajet passant par PATH jusqu'à la butée, puis `after` ;
	`centre` = moment où le couteau se recentre dans la main."""
	home = ctx["home"]
	# la fin du trajet d'origine (vers le repos) reste dans la courbe : l'ouverture validée ne bouge pas
	pos = [[(x - 0.5) * 32 / 9 * d, (0.5 - y) * 2 * d, -d] for _, x, y, d, _, _ in PATH] + [home[:3, 3]]
	rots = np.array([frame(z, y) for *_, z, y in PATH] + [home[:3, :3]])
	when = [k[0] for k in PATH] + [0.675]
	p, r = CubicSpline(when, np.array(pos) + rots @ rig.HOLD), RotationSpline(when, Rot.from_matrix(rots))
	times = np.unique(np.round(np.concatenate([np.arange(0, END, 1 / 120), [STRIKE, END]]), 5))

	def handle_at(t):
		m = np.eye(4)
		m[:3, :3] = r(t).as_matrix()
		m[:3, 3] = p(t) - m[:3, :3] @ rig.HOLD
		return m

	here, before = rig.to_state(home, handle_at(STRIKE)), rig.to_state(home, handle_at(STRIKE - 1e-3))
	late = times[times >= STRIKE]
	tail = after(home, ctx["idle"], centre, here, (here - before) / 1e-3, late)
	course = throw(times)
	ql = np.where(times < OPEN[1], fold(course), 0)
	loose = rig.latch(times, course)
	out = []
	for i, t in enumerate(times):
		h = home if t == END else handle_at(t) if t < STRIKE else rig.from_state(home, tail[i - (len(times) - len(late))])
		out.append(rig.key(ctx, t, h, float(ql[i]), float(course[i]), loose[i], 0.0, 1 - rig.ease((t - BEND[0]) / BEND[1]), grip(ctx["idle"], centre, t)))
	return out
