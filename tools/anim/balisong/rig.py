"""Géométrie du balisong et de son bras fin (#725) : repères, prise soudée, projection, défauts de cadrage.

Repère Handle (couteau ouvert) : pivots en z = 0, manches vers +z, lame vers -z, axe des pivots X ; le bras est du côté +y
du manche tenu, le manche libre s'écarte vers -y puis passe par la lame et revient par +y (course 0 -> 360°).
Espace caméra du jeu : X à droite, Y en haut, -Z devant, FOV 90° vertical en 16:9.
"""

import math

import numpy as np
from scipy.spatial import ConvexHull
from scipy.spatial.transform import Rotation as Rot

BLADE, HANDLE = 1.72, 1.90  # pivots -> pointe, pivots -> bout du manche (studs)
Y_BLADE, Y_LINK = 0.109, 0.218  # hauteur du pivot de la lame, écart entre les deux pivots
WIDTH, LOWER, UPPER = 0.85, 3.325, 1.925  # section du bras, longueurs des pièces


def mat(v):
	"""Cette méthode permet de rendre une CFrame (12 nombres) en matrice 4x4."""
	m = np.eye(4)
	m[:3, 3] = v[:3]
	m[:3, :3] = np.array(v[3:]).reshape(3, 3)
	return m


def cframe(m):
	"""Cette méthode permet de rendre une matrice 4x4 en CFrame (12 nombres)."""
	return m[:3, 3].tolist() + m[:3, :3].reshape(-1).tolist()


def inv(m):
	"""Cette méthode permet d'inverser une pose rigide."""
	r = np.eye(4)
	r[:3, :3] = m[:3, :3].T
	r[:3, 3] = -m[:3, :3].T @ m[:3, 3]
	return r


# prise en travers de l'Equip et de l'Inspect (le repos et les attaques gardent la prise d'origine, couteau au milieu de la
# main) : angle avec le manche (côté +y), recul du bras derrière la face B, hauteur sur le
# manche, bout du bras devant l'axe du manche. Recul : à 0,38 la lame traversait le bras en s'ouvrant, à 0,46 elle le rase
GRIP = (45.0, 0.46, 0.98, 0.62)


def weld(angle, back, centre, ahead):
	"""Cette méthode permet de rendre la pose de l'avant-bras dans le repère Handle, soudé en travers du manche tenu : le bras
	passe derrière le couteau quand la face B est montrée (paume), devant quand c'est la face A (dos de la main)."""
	a = math.radians(angle)
	d = np.array([0.0, math.sin(a), math.cos(a)])
	x = np.array([-1.0, 0.0, 0.0])
	m = np.eye(4)
	m[:3, :3] = np.column_stack([x, d, np.cross(x, d)])
	m[:3, 3] = np.array([back, 0.0, centre]) + d * (LOWER / 2 - ahead)
	return m


def hold_point(w):
	"""Cette méthode permet de rendre le point de l'axe de l'avant-bras à hauteur du milieu du manche (repère Handle)."""
	d = w[:3, 1]
	return w[:3, 3] + d * ((np.array([0, 0, 1.1]) - w[:3, 3]) @ d)


def blend_weld(a, b, w):
	"""Cette méthode permet de passer d'une prise à l'autre (0 = a, 1 = b) en tournant autour du manche, sans que le
	bras ne quitte le couteau."""
	if w <= 0:
		return a.copy()
	if w >= 1:
		return b.copy()
	r = a[:3, :3] @ Rot.from_rotvec(Rot.from_matrix(a[:3, :3].T @ b[:3, :3]).as_rotvec() * w).as_matrix()
	ca, cb = hold_point(a), hold_point(b)
	la, lb = (a[:3, 3] - ca) @ a[:3, 1], (b[:3, 3] - cb) @ b[:3, 1]
	m = np.eye(4)
	m[:3, :3] = r
	m[:3, 3] = ca + (cb - ca) * w + r[:, 1] * (la + (lb - la) * w)
	return m


def upper_arm(lower, bent=None, w=1.0):
	"""Cette méthode permet de poser le bras dans le prolongement de l'avant-bras (une barre droite, sans coude marqué) ;
	`bent` = pose du bras de l'Idle dans le repère de l'avant-bras, rejointe quand `w` tombe à 0 (repos)."""
	m = np.eye(4)
	m[:3, 3] = [0, LOWER / 2 - WIDTH + UPPER / 2, 0]
	if bent is not None and w < 1:
		half = np.array([0, UPPER / 2 - WIDTH / 2, 0])
		r = bent[:3, :3] @ Rot.from_rotvec(Rot.from_matrix(bent[:3, :3].T @ m[:3, :3]).as_rotvec() * w).as_matrix()
		c0 = bent[:3, 3] - bent[:3, :3] @ half
		elbow = c0 + (np.array([0, LOWER / 2 - WIDTH / 2, 0]) - c0) * w
		m[:3, :3], m[:3, 3] = r, elbow + r @ half
	return lower @ m


def knife_points(ql, q):
	"""Cette méthode permet de rendre pivots, pointe, bout du manche tenu et bout du manche libre (repère Handle) ;
	`ql` = lame / manche tenu, `q` = course totale du manche libre (degrés, 0 = ouvert, 180 et 360 = fermé)."""
	ql, q = np.radians(ql), np.radians(q)
	z = np.zeros_like(ql)
	tip = np.stack([z, Y_BLADE + BLADE * np.sin(ql), -BLADE * np.cos(ql)], -1)
	py, pz = Y_BLADE - Y_LINK * np.cos(ql), -Y_LINK * np.sin(ql)
	free = np.stack([z, py - HANDLE * np.sin(q), pz + HANDLE * np.cos(q)], -1)
	held = np.stack([z, z + Y_BLADE, z + HANDLE], -1)
	return np.stack([np.zeros_like(tip), tip, held, free], -2)


def project(p):
	"""Cette méthode permet de projeter des points caméra en fraction d'image (x, y de 0 à 1, origine en haut à gauche)."""
	d = np.maximum(-p[..., 2], 1e-3)
	return np.stack([0.5 + p[..., 0] / d / (32 / 9), 0.5 - p[..., 1] / d / 2], -1)


def box_visible(m, size):
	"""Cette méthode permet de dire si une boîte a un point de ses arêtes à l'écran (même contrôle que ThinArms.check)."""
	h = np.array(size) / 2
	c = np.array([(m @ np.array([a * h[0], b * h[1], e * h[2], 1]))[:3] for a in (-1, 1) for b in (-1, 1) for e in (-1, 1)])
	u = np.linspace(0, 1, 17)[:, None]
	for i in range(8):
		for j in range(i + 1, 8):
			if bin(i ^ j).count("1") == 1:
				p = c[i] + (c[j] - c[i]) * u
				d = -p[:, 2]
				ok = d > 0.1
				if np.any(ok & (np.abs(p[:, 0]) <= d * 16 / 9) & (np.abs(p[:, 1]) <= d)):
					return True
	return False


def arm_defects(lower, upper):
	"""Cette méthode permet de lister les défauts de cadrage du bras, comme ThinArms.check : coude ou bras plié visible,
	bout d'un bras droit visible, bras contre la caméra."""
	out = []
	axis, up = lower[:3, 1], upper[:3, 1]
	elbow = lower[:3, 3] + axis * (LOWER / 2 - WIDTH / 2)
	tip = upper[:3, 3] + up * (UPPER / 2 - WIDTH / 2)
	cube = (WIDTH, WIDTH, WIDTH)
	if axis @ up > 0.995:
		end = upper.copy()
		end[:3, 3] = tip + up * WIDTH / 2  # face du bout : tout ce qui est devant elle est une barre continue
		if box_visible(end, (WIDTH, 0.01, WIDTH)):
			out.append("bout")
	else:
		cap = lower.copy()
		cap[:3, 3] = elbow
		if box_visible(cap, cube):
			out.append("coude")
		if box_visible(upper, (WIDTH, UPPER, WIDTH)):
			out.append("bras")
	s = np.linspace(0, 1, 40)[:, None]
	wrist = lower[:3, 3] - axis * (LOWER / 2 - WIDTH / 2)
	line = np.concatenate([wrist + (elbow - wrist) * s, elbow + (tip - elbow) * s])
	if np.min(np.linalg.norm(line, axis=1)) < WIDTH / 2 * math.sqrt(2) + 0.1:
		out.append("caméra")
	return out


def ease(x):
	"""Cette méthode permet de rendre un passage de 0 à 1 sans à-coup."""
	x = min(max(float(x), 0.0), 1.0)
	return x * x * (3 - 2 * x)


def latch(ts, course):
	"""Cette méthode permet de faire suivre le loquet : ballant amorti lancé par l'accélération du manche libre, replié
	couteau fermé, au repos aux deux bouts."""
	dt = 1e-3
	tt = np.arange(0, ts[-1] + dt, dt)
	c = np.interp(tt, ts, course)
	v = np.gradient(c, dt)
	a = np.gradient(v, dt)
	target = 180.0 * np.clip((c - 180) / 180, 0, 1) ** 2
	q, qd, out = target[0], 0.0, []
	for i in range(len(tt)):
		qd += dt * (14.0**2 * (target[i] - q) - 2 * 0.35 * 14.0 * qd - 0.4 * np.clip(a[i], -6e4, 6e4))
		q += dt * qd
		if q < 0 or q > 180:
			q, qd = min(max(q, 0.0), 180.0), -0.3 * qd
		w = min(max((tt[i] - (ts[-1] - 0.25)) / 0.2, 0.0), 1.0)
		out.append(q * (1 - w * w * (3 - 2 * w)))
	return np.interp(ts, tt, out)


def settle(times, start, speed, target, stiff, damp):
	"""Cette méthode permet de rendre le trajet d'une main lancée (position, vecteur de rotation) qui rejoint une cible mobile
	comme un ressort amorti : l'élan du départ est gardé, elle dépasse un peu puis se pose. `stiff` (rad/s) et `damp` par
	composante : une rotation plus molle que la position traîne derrière elle, comme un poignet."""
	dt = 1 / 4800
	clock = np.arange(times[0], times[-1] + dt, dt)
	x, v, out = np.array(start, float), np.array(speed, float), []
	for t in clock:
		out.append(x.copy())
		v += dt * (stiff**2 * (target(t) - x) - 2 * damp * stiff * v)
		x += dt * v
	out = np.array(out)
	return np.column_stack([np.interp(times, clock, out[:, i]) for i in range(out.shape[1])])


HOLD = np.array([0, 0, 1.0])  # point du manche tenu par la main : les retours le guident, le couteau tourne autour


def to_state(home, m):
	"""Cette méthode permet de rendre une pose de la Handle en (position de la main, rotation depuis le repos)."""
	return np.concatenate([m[:3, 3] + m[:3, :3] @ HOLD, Rot.from_matrix(m[:3, :3] @ home[:3, :3].T).as_rotvec()])


def from_state(home, s):
	"""Cette méthode permet de rendre la pose de la Handle d'un état (inverse de to_state)."""
	m = np.eye(4)
	m[:3, :3] = Rot.from_rotvec(s[3:]).as_matrix() @ home[:3, :3]
	m[:3, 3] = s[:3] - m[:3, :3] @ HOLD
	return m


def key(ctx, t, handle, ql=0.0, course=0.0, latch_angle=0.0, w=1.0, straight=1.0, hold=None):
	"""Cette méthode permet de rendre une clé de piste : Handle, avant-bras (`w` = part de la prise en travers, 0 = celle du
	repos ; `hold` = prise imposée à la place), bras (`straight` = 0 : plié comme au repos), main invisible et pivots."""
	lower = handle @ (blend_weld(ctx["idle"], ctx["grip"], w) if hold is None else hold)
	parts = {"RightUpperArm": upper_arm(lower, ctx["bent"], straight), "RightLowerArm": lower, "RightHand": handle @ ctx["hand"], "Handle": handle}
	return {"t": float(t), "parts": {n: cframe(m) for n, m in parts.items()}, "q": np.radians([ql, course - ql, latch_angle]).tolist()}


def outline(m, size):
	"""Cette méthode permet de rendre la silhouette d'une boîte à l'écran (demi-plans, pixels 1920 x 1080), coupée au plan
	proche ; None si elle est derrière la caméra."""
	h = np.array(size) / 2
	c = np.array([(m @ np.array([a * h[0], b * h[1], e * h[2], 1]))[:3] for a in (-1, 1) for b in (-1, 1) for e in (-1, 1)])
	pts = [p for p in c if -p[2] > 0.1]
	for i in range(8):
		for j in range(i + 1, 8):
			if bin(i ^ j).count("1") == 1 and (-c[i][2] > 0.1) != (-c[j][2] > 0.1):
				pts.append(c[i] + (c[j] - c[i]) * ((-0.1 - c[i][2]) / (c[j][2] - c[i][2])))
	if len(pts) < 4:
		return None
	return ConvexHull(project(np.array(pts)) * [1920, 1080]).equations


def outside(outlines, p):
	"""Cette méthode permet de rendre de combien des points (pixels) sortent d'un ensemble de silhouettes (négatif : dedans)."""
	return np.min([(np.atleast_2d(p) @ e[:, :2].T + e[:, 2]).max(axis=1) for e in outlines if e is not None], axis=0)


PIXELS = np.stack(np.meshgrid(np.arange(6, 1920, 12), np.arange(6, 1080, 12)), -1).reshape(-1, 2).astype(float)


def grip_check(frame):
	"""Cette méthode permet de mesurer la prise sur une image (CFrames par pièce) : part visible du manche tenu qui recouvre
	le bras, dépassement du talon (px), distance manche / bras (studs), part de l'écran prise par le bras ; None si le
	manche tenu est hors de l'image."""
	handle, lower, upper = (mat(frame[n]) for n in ("Handle", "RightLowerArm", "RightUpperArm"))
	arm = [outline(lower, (WIDTH, LOWER, WIDTH)), outline(upper, (WIDTH, UPPER, WIDTH))]
	z = np.linspace(0, HANDLE, 40)
	line = handle[:3, 3] + np.outer(z, handle[:3, 2]) + handle[:3, 1] * 0.117
	s = project(line) * [1920, 1080]
	seen = (-line[:, 2] > 0.1) & (s[:, 0] > 0) & (s[:, 0] < 1920) & (s[:, 1] > 0) & (s[:, 1] < 1080)
	area = float(np.mean(outside(arm, PIXELS) <= 0)) if any(e is not None for e in arm) else 0.0
	if seen.sum() < 6 or all(e is None for e in arm):
		return None
	out = outside(arm, s)
	local = (line - lower[:3, 3]) @ lower[:3, :3]
	gap = np.linalg.norm(np.maximum(np.abs(local) - [WIDTH / 2, LOWER / 2, WIDTH / 2], 0), axis=1).min() - 0.09
	return {"cover": float(np.mean(out[seen] <= 0)), "butt": float(out[-1]) if seen[-1] else -1.0, "gap": max(float(gap), 0.0), "area": area,
		"all": bool(seen.all())}
