"""Géométrie du balisong et de son bras fin (#725) : repères, prise soudée, projection, défauts de cadrage.

Repère Handle (couteau ouvert) : pivots en z = 0, manches vers +z, lame vers -z, axe des pivots X ; le bras est du côté +y
du manche tenu, le manche libre s'écarte vers -y puis passe par la lame et revient par +y (course 0 -> 360°).
Espace caméra du jeu : X à droite, Y en haut, -Z devant, FOV 90° vertical en 16:9.
"""

import math

import numpy as np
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


def weld(angle, centre, ahead, like):
	"""Cette méthode permet de rendre la pose de l'avant-bras dans le repère Handle lorsqu'il est soudé en travers du
	manche : `angle` depuis le manche (plan des pivots, côté +y), axe passant par `centre`, bout `ahead` studs devant ;
	parmi les quatre roulis équivalents d'une section carrée, celui qui est le plus proche de `like`."""
	a = math.radians(angle)
	d = np.array([0.0, math.sin(a), math.cos(a)])
	best = None
	for k in range(4):
		x = Rot.from_rotvec(d * k * math.pi / 2).apply([1.0, 0.0, 0.0])
		r = np.column_stack([x, d, np.cross(x, d)])
		gap = Rot.from_matrix(like[:3, :3].T @ r).magnitude()
		if best is None or gap < best[0]:
			best = (gap, r)
	m = np.eye(4)
	m[:3, :3] = best[1]
	m[:3, 3] = np.array(centre) + d * (LOWER / 2 - ahead)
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


def key(ctx, t, handle, w, ql, course, latch_angle, straight=None):
	"""Cette méthode permet de rendre une clé de piste : Handle, avant-bras soudé (`w` = part de la prise en travers), bras,
	main invisible et pivots."""
	lower = handle @ blend_weld(ctx["idle"], ctx["across"], w)
	upper = upper_arm(lower, ctx["bent"], min(1.0, w * 12) if straight is None else straight)
	parts = {"RightUpperArm": upper, "RightLowerArm": lower, "RightHand": handle @ ctx["hand"], "Handle": handle}
	return {"t": float(t), "parts": {n: cframe(m) for n, m in parts.items()}, "q": np.radians([ql, course - ql, latch_angle]).tolist()}
