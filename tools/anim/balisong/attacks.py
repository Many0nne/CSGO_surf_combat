"""Attaques et repos du balisong (#725) : gestes de la M9 en prise B, trajet du couteau gardé. Le départ des tailles est
reporté vers le bord de l'écran et, pour la taille 1, le balayage accéléré ; durées de jeu inchangées. Le bras prend la
prise commune dès que le couteau est sorti du cadre : tout le retour au repos est rigide."""

import numpy as np
from scipy.spatial.transform import Rotation as Rot

import rig

# instant où le bras passe de celui de la M9 (la frappe validée, avec son jeu de poignet) à la prise commune : bras hors
# cadre des deux côtés de la bascule
SWITCH = {"Shoot": 0.30, "Shoot2": 0.37, "Stab": 0.70}
# marqueur lu par le jeu (WeaponSystem : il résout l'impact du coup), à l'instant des pistes d'origine
MARKERS = {"Shoot": 0.1333, "Shoot2": 0.1167, "Stab": 0.1667}


def slide(ctx, name, warp=lambda t: t, shift=None, fps=240):
	"""Cette méthode permet de rejouer une piste d'origine : `warp(t)` = instant lu, `shift(t)` = rotation (degrés, + = vers
	la gauche) et déplacement de l'ensemble bras + couteau autour de la caméra."""
	src = ctx["old"][name]
	frames, end = src["frames"], src["length"]
	times = np.unique(np.round(np.concatenate([[0, 1 / 60], np.arange(0, end, 1 / fps), [end]]), 5))
	if shift:
		times = times[(times == 0) | (times > 1 / 60 - 1e-4)]  # le départ reporté se joue en une image, comme en E2
	if name in MARKERS:
		times = np.unique(np.append(times, MARKERS[name]))
	out = []
	for t in times:
		s = min(max(warp(t), 0), end)
		i = min(int(s * 240 + 1e-6), len(frames) - 2)
		u = (s - frames[i]["t"]) / max(frames[i + 1]["t"] - frames[i]["t"], 1e-9)
		g = np.eye(4)
		if shift and 0 < t < end:
			yaw, g[:3, 3] = shift(t)
			g[:3, :3] = Rot.from_euler("y", yaw, degrees=True).as_matrix()

		def part(n):
			a, b = rig.mat(frames[i][n]), rig.mat(frames[i + 1][n])
			m = np.eye(4)
			m[:3, 3] = a[:3, 3] + (b[:3, 3] - a[:3, 3]) * u
			m[:3, :3] = a[:3, :3] @ Rot.from_rotvec(Rot.from_matrix(a[:3, :3].T @ b[:3, :3]).as_rotvec() * u).as_matrix()
			return g @ m

		k = rig.key(ctx, t, part("Handle"))
		if 0 < t < SWITCH.get(name, 0):
			lower = part("RightLowerArm")
			k["parts"]["RightLowerArm"] = rig.cframe(lower)
			# tailles : bras dans le prolongement de l'avant-bras, pas de coude quand il traverse l'image
			k["parts"]["RightUpperArm"] = rig.cframe(rig.upper_arm(lower) if shift and t < 0.2 else part("RightUpperArm"))
		out.append(k)
	return out


def idle(ctx):
	"""Cette méthode permet de rendre le repos : couteau inchangé, bras dans la prise commune."""
	return slide(ctx, "Idle", fps=30)


def stab(ctx):
	"""Cette méthode permet de rendre l'estoc : trajet du couteau inchangé."""
	return slide(ctx, "Stab")


def first(ctx):
	"""Cette méthode permet de rendre la taille 1 (vers la droite) : départ à mi-chemin entre la piste d'origine et le coin bas
	gauche de CS:GO (E2, jugé trop loin), balayage en arc, sortie à droite 0,15 s plus tard."""
	knots = ([0, 1 / 60, 0.165, 0.27, 0.42, 0.70], [0, 1 / 60, 0.30, 0.40, 0.425, 0.70])

	def shift(t):
		k = 1 - rig.ease((t - 1 / 60) / 0.085)
		return 18 * k, np.array([-0.15, -0.44, 0.0]) * k

	return slide(ctx, "Shoot", lambda t: float(np.interp(t, *knots)), shift)


def second(ctx):
	"""Cette méthode permet de rendre la taille 2 (vers la gauche) : départ rapproché du bord droit, rythme inchangé."""

	def shift(t):
		k = 1 - rig.ease((t - 1 / 60) / 0.16)
		return -13 * k, np.array([0.15, 0.0, 0.0]) * k

	return slide(ctx, "Shoot2", shift=shift)
