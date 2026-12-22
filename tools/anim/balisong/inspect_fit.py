"""Inspect du balisong ajusté sur l'Inspect 1 du Butterfly de CS:GO (#725) : à chaque instant du relevé, position des
pivots, direction et raccourci de la lame et des deux manches à l'écran ; le bras, soudé au manche, suit. Moindres
carrés sur une grille à 60 i/s : fidélité au relevé, vitesse lisse, coude hors de l'écran, face montrée."""

import json
import math
import os

import numpy as np
from scipy.interpolate import CubicHermiteSpline, CubicSpline, PchipInterpolator
from scipy.optimize import least_squares
from scipy.sparse import lil_matrix
from scipy.spatial.transform import Rotation as Rot, RotationSpline, Slerp

import rig

HERE = os.path.dirname(os.path.abspath(__file__))
END = 4.0  # fin du geste ajusté sur CS:GO
LAST = 4.10  # fin de la piste, tassement compris
PLUNGE = (3.345, 3.445)  # la main plonge sous le cadre : elle y reprend le couteau en main (prise du repos)
START = 0.12  # durée du changement de prise au départ
RISE = 0.07  # durée de la remontée visée
HOLD = (0.93, 2.62)  # présentation tenue : la vie est ajoutée ensuite
FACING = 0.55  # part de la face visée tournée vers l'œil
LENGTH = 2.5  # poids de la longueur de lame à l'écran
STILL = 6.0  # poids de l'immobilité pendant la tenue
SPREAD = 10.0  # écart des manches à la présentation (degrés ; 38 chez CS:GO)

# angle à l'écran du manche tenu et face vue (1 = A, celle du repos ; -1 = B) : relevé, trous comblés par la lame ouverte
GUIDE = [(0.10, 318, -1), (0.147, 285, -1), (0.187, 270, -1), (0.227, 255, -1), (0.267, 246, -1), (0.307, 248, -1), (0.367, 257, -1),
	(0.42, 264, -1), (0.487, 278, -1), (0.567, 293, -1), (0.627, 298, -1), (0.727, 279, -1), (0.807, 257, -1), (0.932, 241, -1),
	(2.638, 241, -1), (2.678, 257, -1), (2.718, 277, -1), (2.758, 289, -1), (2.798, 285, -1), (2.838, 271, -1), (2.878, 240, -1),
	(2.918, 223, -1), (2.978, 214, -1), (3.038, 226, -1), (3.078, 246, -1), (3.118, 282, -1), (3.158, 300, -1), (3.21, 306, -1),
	(3.27, 318, -1), (3.42, 352, 1), (3.56, 344, 1)]
# pivots : lame / manche tenu, et course du manche libre (0 = ouvert, 360 = fermé)
Q_BLADE = [(0, 0), (0.105, 0), (0.127, 5), (0.147, 17), (0.167, 28), (0.187, 48), (0.207, 80), (0.227, 113), (0.26, 155), (0.295, 180), (0.40, 180),
	(0.427, 134), (0.447, 95), (0.467, 66), (0.487, 46), (0.507, 33), (0.527, 17), (0.547, 6), (0.575, 0), (2.79, 0), (2.838, 3), (2.878, 0),
	(2.918, 1), (2.958, 4), (2.998, 18), (3.038, 70), (3.078, 110), (3.118, 145), (3.155, 180), (3.17, 180), (3.22, 118), (3.27, 45),
	(3.32, 8), (3.36, 0), (END, 0)]
Q_FREE = [(0, 0), (0.095, 0), (0.127, 42), (0.147, 80), (0.167, 112), (0.187, 147), (0.207, 184), (0.25, 268),
	(0.295, 360), (0.375, 360), (0.40, 320), (0.427, 268), (0.467, 214), (0.507, 160), (0.547, 104), (0.575, 60), (0.61, 0), (0.70, 0), (0.86, SPREAD), (2.74, SPREAD), (2.80, 34), (2.838, 51), (2.878, 66), (2.918, 94), (2.958, 127),
	(2.998, 165), (3.038, 220), (3.078, 271), (3.118, 315), (3.155, 360), (3.165, 360), (3.20, 305), (3.25, 205), (3.30, 105), (3.355, 0), (END, 0)]


def smooth(x):
	"""Cette méthode permet de rendre un passage de 0 à 1 sans à-coup."""
	x = np.clip(x, 0, 1)
	return x * x * x * (10 - 15 * x + 6 * x * x)


def grid():
	"""Cette méthode permet de rendre les instants résolus : 60 i/s pendant les gestes, clairsemés pendant la tenue."""
	a = np.arange(0, HOLD[0] + 1e-6, 1 / 60)
	b = np.arange(HOLD[1] - 0.4, END + 1e-6, 1 / 60)
	return np.concatenate([a, np.linspace(HOLD[0] + 0.08, HOLD[1] - 0.46, 12), b, [END] if b[-1] < END - 1e-6 else []])


def late(t):
	"""Cette méthode permet d'étirer la réouverture finale (0,12 s chez CS:GO, 0,18 s ici : manche libre sous 2 200 °/s)."""
	return t if t < 3.158 else 3.158 + (t - 3.158) * 1.5 if t < 3.278 else t + 0.06


def curves():
	"""Cette méthode permet de rendre les deux courbes de pivots (lame, manche libre), sans dépassement."""
	return tuple(PchipInterpolator(*map(np.array, zip(*tab))) for tab in (Q_BLADE, Q_FREE))


def solve(idle_handle, grip, verbose=True):
	"""Cette méthode permet de rendre (instants, poses de la Handle) de l'Inspect à partir du repos et de la prise."""
	ref = json.load(open(os.path.join(HERE, "reference.json")))["inspect1"]
	ts = grid()
	n = len(ts)
	ql, qf = (c(ts) for c in curves())
	welds = np.tile(grip, (n, 1, 1))

	# départ : repos, puis orientation à plat face à l'œil d'après GUIDE
	rots, when = [idle_handle[:3, :3]], [0.0]
	for t, h, face in GUIDE:
		z = np.array([math.cos(math.radians(h)), math.sin(math.radians(h)), 0.0])
		x = np.array([0, 0, float(face)])
		rots.append(np.column_stack([x, np.cross(z, x), z]))
		when.append(t)
	rots.append(idle_handle[:3, :3])
	when.append(END)
	r0 = Slerp(when, Rot.from_matrix(np.array(rots)))(ts)

	keys = [k for k in ref if 0.06 < k["t"] < 3.6]
	hold = min(ref, key=lambda k: abs(k["t"] - 0.932))
	keys = sorted(keys + [dict(hold, t=t) for t in ts[(ts > HOLD[0]) & (ts < HOLD[1])]], key=lambda k: k["t"])
	at = np.array([late(k["t"]) for k in keys])
	idx = np.clip(np.searchsorted(ts, at) - 1, 0, n - 2)
	frac = (at - ts[idx]) / (ts[idx + 1] - ts[idx])
	kp = np.array([k["P"] for k in keys], float) / [640, 360]
	home = rig.project(idle_handle[:3, 3])
	kp += (home - np.array([410, 282]) / [640, 360]) * np.interp(at, [0, 0.16, 3.2, 3.5], [1, 0, 0, 1])[:, None]
	seg, has = np.zeros((len(keys), 3, 2)), np.zeros((len(keys), 3))
	for i, k in enumerate(keys):
		for j, name in enumerate(("T", "H", "F")):
			if k[name] and not (name == "F" and (0.6 < k["t"] < 2.8 or 0.23 < k["t"] < 0.3 or 3.17 < k["t"] < 3.25)) and not (name == "T" and 3.17 < k["t"] < 3.27):
				seg[i, j] = (np.array(k[name], float) - k["P"]) / 180.0
				has[i, j] = 1
	p0 = np.array([kp[np.argmin(np.abs(at - t))] for t in ts])
	px = np.column_stack([np.interp(ts, at, kp[:, 0]), np.interp(ts, at, kp[:, 1])])
	px[0], px[-1] = home, home
	d0 = np.interp(ts, [0, 0.2, 2.9, 3.2, END], [-idle_handle[2, 3], 2.35, 2.35, 2.65, -idle_handle[2, 3]])
	x0 = np.column_stack([px, np.log(d0), np.zeros((n, 3))])
	face = np.interp(ts, [0, 0.07, 0.115, 3.28, 3.36, 3.44], [1, 0, -1, -1, 0.0, 1])
	dt = np.diff(ts)
	still = ((ts[:-1] >= HOLD[0]) & (ts[1:] <= HOLD[1])).astype(float)

	def poses(x):
		d = np.exp(x[:, 2])
		pos = np.column_stack([(x[:, 0] - 0.5) * 32 / 9 * d, (0.5 - x[:, 1]) * 2 * d, -d])
		return pos, (r0 * Rot.from_rotvec(x[:, 3:])).as_matrix()

	def residuals(v):
		x = v.reshape(n, 6)
		pos, r = poses(x)
		pts = rig.knife_points(ql, qf)
		cam = pos[:, None] + np.einsum("nij,nkj->nki", r, pts)
		scr = rig.project(cam)
		at_key = scr[idx] + (scr[idx + 1] - scr[idx]) * frac[:, None, None]
		out = [((at_key[:, 0] - kp) * [16 / 9, 1] * 70).ravel()]
		v2 = (at_key[:, 1:] - at_key[:, :1]) * [32 / 9, 2] * [1, 1]
		length = np.linalg.norm(seg, axis=2) + 1e-6
		mine = np.linalg.norm(v2, axis=2) + 1e-3
		unit = v2 / np.maximum(mine, 0.12)[..., None] - seg / length[..., None]
		weight = has * np.clip(length / 0.45, 0.25, 1)
		out.append((unit * weight[..., None] * 9).ravel())
		out.append(((np.minimum(mine, 1.4) - length * [1.0, 0.95, 0.95]) * has * [LENGTH, 2.5, 2.5]).ravel())
		# face montrée
		eye = -pos / np.linalg.norm(pos, axis=1)[:, None]
		facing = np.einsum("ni,ni->n", r[:, :, 0], eye)
		out.append(np.maximum(0, FACING * np.abs(face) - facing * np.sign(face)) * 4)
		# bout du bras hors de l'écran
		low = np.einsum("nij,njk->nik", r, welds[:, :3, :3])
		lp = pos + np.einsum("nij,nj->ni", r, welds[:, :3, 3])
		e = lp + low[:, :, 1] * (rig.LOWER / 2 + rig.UPPER - rig.WIDTH * 1.5)
		deep, m = -e[:, 2], 0.62
		out.append(np.maximum(0, np.minimum(e[:, 1] + deep + m, 16 / 9 * deep + m - e[:, 0])) * 8)
		out.append(np.maximum(0, low[:, 1, 1] + 0.42) * 10 * np.clip(np.minimum(ts / 0.1, (END - ts) / 0.4), 0, 1))  # bras qui vient d'en bas
		# lissage : accélérations de position et de rotation
		vel = np.diff(np.column_stack([pos, x[:, 0:2] * 2]), axis=0) / dt[:, None]
		acc = np.diff(vel, axis=0) / ((dt[1:] + dt[:-1]) / 2)[:, None]
		out.append((acc * 0.0035).ravel())
		rel = Rot.from_matrix(np.einsum("nji,njk->nik", r[:-1], r[1:])).as_rotvec() / dt[:, None]
		ang = np.diff(rel, axis=0) / ((dt[1:] + dt[:-1]) / 2)[:, None]
		out.append((ang * 0.0028).ravel())
		out.append((np.maximum(0, np.linalg.norm(rel, axis=1) - math.radians(1300)) * 0.4))
		out.append((x[:, 2] - np.log(d0)) * (0.5 + 5 * ((ts > 3.12) & (ts < 3.7))))
		# bouts : repos exact, vitesse nulle
		for a, b in ((0, 1), (-1, -2)):
			ends = np.concatenate([pos[a] - idle_handle[:3, 3], Rot.from_matrix(idle_handle[:3, :3].T @ r[a]).as_rotvec()])
			nxt = np.concatenate([pos[b] - idle_handle[:3, 3], Rot.from_matrix(idle_handle[:3, :3].T @ r[b]).as_rotvec()])
			out += [ends * 300, nxt * 12]
		# présentation tenue : la lame ne dérive pas (sans cela, l'ajustement l'inclinait de 20° sans qu'on l'ait demandé)
		out.append((np.column_stack([np.diff(pos, axis=0) / dt[:, None], rel]) * still[:, None] * STILL).ravel())
		return np.concatenate(out)

	# voisinage dans le temps : chaque résidu ne dépend que de quelques instants (jacobienne creuse)
	def pattern():
		rng = np.random.default_rng(0)
		base_x = x0.ravel() + rng.normal(0, 1e-3, n * 6)
		base = residuals(base_x)
		s = lil_matrix((len(base), n * 6), dtype=np.int8)
		for k in range(n):
			hit = np.zeros(len(base), bool)
			for _ in range(2):
				y = base_x.reshape(n, 6).copy()
				y[k] += rng.normal(0, 0.05, 6)
				hit |= residuals(y.ravel()) != base
			# contraintes à seuil (face, coude) : dépendent de l'instant k même si elles sont inactives ici
			s[np.nonzero(hit)[0][:, None], np.arange(k * 6, k * 6 + 6)] = 1
		m1 = len(keys) * 2 + len(keys) * 6 + len(keys) * 3  # position, directions, longueurs
		for k in range(n):
			for row in (m1 + k, m1 + n + k, m1 + 2 * n + k):
				s[row, k * 6 : k * 6 + 6] = 1
		speed = m1 + 3 * n + (n - 2) * 5 + (n - 2) * 3
		for k in range(n - 1):
			s[speed + k, k * 6 : k * 6 + 12] = 1
		return s

	sol = least_squares(residuals, x0.ravel(), jac_sparsity=pattern(), loss="soft_l1", f_scale=1.5, max_nfev=60, x_scale="jac")
	x = sol.x.reshape(n, 6)
	pos, r = poses(x)
	if verbose:
		print("ajustement : coût %.1f -> %.1f, %d évaluations" % (0.5 * np.sum(residuals(x0.ravel()) ** 2), sol.cost, sol.nfev))
	out = np.tile(np.eye(4), (n, 1, 1))
	out[:, :3, :3], out[:, :3, 3] = r, pos
	out[0], out[-1] = idle_handle, idle_handle
	return ts, out


def life(t):
	"""Cette méthode permet de rendre les petits mouvements de vie de la présentation : une respiration légère (E2, 9°
	d'inclinaison de la lame, bougeait trop) ; nuls hors de la tenue."""
	w = smooth((t - 0.80) / 0.45) * (1 - smooth((t - 2.28) / 0.36))
	u = t - 0.93
	move = np.array([0.012 * math.sin(2.1 * u + 0.3), 0.016 * math.sin(2.6 * u), 0.015 * math.sin(1.7 * u + 0.8)]) * w
	turn = np.radians([1.0 * math.sin(2.6 * u + 0.4), 2.2 * math.sin(2.4 * u - 0.5), 0.8 * math.sin(1.9 * u)]) * w
	return move, turn


def ending(home, handle_at, times):
	"""Cette méthode permet de rendre la fin de l'Inspect : la main plonge sous le bord de l'écran avec l'élan de la
	réouverture, puis remonte au repos, le poignet en retard, en le dépassant un peu avant de se poser."""
	a, b = PLUNGE
	state = [rig.to_state(home, handle_at(t)) for t in (a - 1e-3, a)]
	low = rig.to_state(home, handle_at(3.42)) + np.array([0.05, -1.12, 0.10, 0, 0, 0])
	dive = CubicHermiteSpline([a, b], [state[1], low], [(state[1] - state[0]) / 1e-3, np.array([0, -6.0, 0, 0, 0, 0])])
	rest = np.concatenate([home[:3, 3] + home[:3, :3] @ rig.HOLD, [0, 0, 0]])
	up = times[times >= b]
	path = rig.settle(np.append(b, up), low, np.array([0, 8.0, 0, 0, 0, 0]), lambda t: low + (rest - low) * rig.ease((t - b) / RISE),
		np.array([15, 15, 15, 11.5, 11.5, 11.5]), np.array([0.60] * 3 + [0.52] * 3))[1:]
	calm = 1 - np.array([rig.ease((t - (LAST - 0.2)) / 0.2) for t in up])
	return np.concatenate([dive(times[times < b]), rest + (path - rest) * calm[:, None]])


def keys(ctx):
	"""Cette méthode permet de rendre les clés de l'Inspect (120 i/s pendant les gestes, 60 i/s ailleurs)."""
	ts, fit = solve(ctx["home"], ctx["grip"])

	pos = CubicSpline(ts, fit[:, :3, 3])

	rot = RotationSpline(ts, Rot.from_matrix(fit[:, :3, :3]))
	ql, qf = curves()
	times = np.unique(np.round(np.concatenate([np.arange(0, 0.1, 1 / 240), np.arange(0.1, 0.95, 1 / 120), np.arange(0.95, 2.6, 1 / 60), np.arange(2.6, 3.4, 1 / 120), np.arange(3.4, LAST, 1 / 120), [PLUNGE[1] - 1e-3, PLUNGE[1], LAST]]), 5))
	latch = rig.latch(times, qf(np.minimum(times, END)))

	def handle_at(t):
		h = np.eye(4)
		move, turn = life(t)
		h[:3, 3] = pos(t) + move
		h[:3, :3] = Rot.from_rotvec(turn).as_matrix() @ rot(t).as_matrix()
		return h

	late = times[times >= PLUNGE[0]]
	tail = ending(ctx["home"], handle_at, late)
	out = []
	for i, t in enumerate(times):
		h = ctx["home"] if t in (0, LAST) else handle_at(t) if t < PLUNGE[0] else rig.from_state(ctx["home"], tail[i - (len(times) - len(late))])
		T = min(t, END)
		# au départ, la prise en travers s'installe avec le roulis du poignet ; à la fin, elle change sous le bord de l'écran
		w = float(rig.ease(t / START)) if t < PLUNGE[1] else 0.0
		straight = rig.ease(t / 0.05) if t < PLUNGE[1] else 1 - rig.ease((t - PLUNGE[1] - 0.1) / 0.3)
		out.append(rig.key(ctx, t, h, float(ql(T)), float(qf(T)), latch[i], w, straight))
	return out
