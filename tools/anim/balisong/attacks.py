"""Tailles du balisong (#725, T2) : gestes de la M9 en prise B, gardés tels quels (bras et couteau ensemble), dont le
départ est reporté au bord de l'écran et, pour la taille 1, le balayage accéléré. Durée de jeu inchangée (0,70 s)."""

import numpy as np
from scipy.spatial.transform import Rotation as Rot

import rig

PARTS = ("RightUpperArm", "RightLowerArm", "RightHand", "Handle")


def slide(ctx, name, warp, shift, fps=120):
	"""Cette méthode permet de rejouer une taille : `warp(t)` = instant lu dans la piste d'origine, `shift(t)` = rotation
	(degrés, + = vers la gauche) et déplacement de l'ensemble bras + couteau autour de la caméra."""
	src = ctx["old"][name]
	frames, end = src["frames"], src["length"]
	times = np.unique(np.round(np.concatenate([[0, 1 / 60], np.arange(1 / 60, end, 1 / fps), [end]]), 5))
	out = []
	for t in times:
		s = min(max(warp(t), 0), end)
		i = min(int(s * 240), len(frames) - 2)
		a, b = frames[i], frames[i + 1]
		u = (s - a["t"]) / max(b["t"] - a["t"], 1e-9)
		yaw, move = shift(t)
		g = np.eye(4)
		g[:3, :3] = Rot.from_euler("y", yaw, degrees=True).as_matrix()
		g[:3, 3] = move
		parts = {}
		for n in PARTS:
			ma, mb = rig.mat(a[n]), rig.mat(b[n])
			m = np.eye(4)
			m[:3, 3] = ma[:3, 3] + (mb[:3, 3] - ma[:3, 3]) * u
			m[:3, :3] = ma[:3, :3] @ Rot.from_rotvec(Rot.from_matrix(ma[:3, :3].T @ mb[:3, :3]).as_rotvec() * u).as_matrix()
			parts[n] = rig.cframe(g @ m if 0 < t < end else ma if t <= 0 else mb)
		if 0 < t < 0.2:
			# bras dans le prolongement de l'avant-bras : pas de coude quand le bras traverse l'image
			parts["RightUpperArm"] = rig.cframe(rig.upper_arm(rig.mat(parts["RightLowerArm"])))
		out.append({"t": float(t), "parts": parts, "q": [0.0, 0.0, 0.0]})
	return out


def first(ctx):
	"""Cette méthode permet de rendre la taille 1 (vers la droite) : départ dans le coin bas gauche comme
	CS:GO (revers, 6:21), balayage en arc, sortie à droite 0,15 s plus tard."""
	knots = ([0, 1 / 60, 0.165, 0.27, 0.42, 0.70], [0, 1 / 60, 0.30, 0.40, 0.425, 0.70])

	def shift(t):
		k = 1 - rig.ease((t - 1 / 60) / 0.085)
		return 30 * k, np.array([-0.25, -0.75, 0.0]) * k

	return slide(ctx, "Shoot", lambda t: float(np.interp(t, *knots)), shift)


def second(ctx):
	"""Cette méthode permet de rendre la taille 2 (vers la gauche) : départ rapproché du bord droit, rythme inchangé."""

	def shift(t):
		k = 1 - rig.ease((t - 1 / 60) / 0.16)
		return -13 * k, np.array([0.15, 0.0, 0.0]) * k

	return slide(ctx, "Shoot2", lambda t: t, shift)
