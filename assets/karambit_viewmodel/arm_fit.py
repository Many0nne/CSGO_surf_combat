# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Avant-bras sans main (#695, S4c) : le couteau garde sa trajectoire validée, seul l'avant-bras est replacé pour que
son bout touche le manche ou l'anneau sur chaque image (il prend la place de la main et de l'index), sans que la lame
le traverse.

  uv run assets/karambit_viewmodel/arm_fit.py fit <hand.json> <Piste> <poses.json> <sortie arm/<Piste>.json>
  uv run assets/karambit_viewmodel/arm_fit.py report <hand.json> <Piste> <poses.json> [arm/<Piste>.json]
  (RIG et KNIFE_POINTS en variables d'environnement)

Correction par image (clés aux images de la réf.) : déplacement du bout de l'avant-bras (3) et rotation autour de lui
(3, vecteur de rotation), appliqués à l'avant-bras de la piste ajustée ; entre deux images, interpolation PCHIP.
Ajustement global par moindres carrés : contact manche / anneau (pénétration ≥ CONTACT), lame hors du bras (≤
BLADE_MAX), bras près de sa pose validée (fort là où elle convenait déjà), direction à ≤ 15° hors des tours, bout
opposé hors du champ (21:9), régularité (accélérations).
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.sparse import lil_matrix
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
HALF = np.array([0.425, 4.625 / 2, 0.425])  # demi-boîte de l'avant-bras (RightLowerArm)
CONTACT = 0.04  # pénétration visée du manche ou de l'anneau dans le bout du bras (stud)
CONTACT_MAX = 0.15  # pendant les tours : contact léger, l'anneau tourne contre le bout du bras
BLADE_MAX = 0.02  # pénétration tolérée de la lame (le contrôle exige ≤ 0,03)
FAR_END = 4.2 + 1.5 / 2 + 1.925 / 2  # bout du bras : coude (LOWER_LEN) + demi-bras + demi-pièce RightUpperArm (5,91)
TOURS = {"Equip": [(-3, 9)], "Inspect": [(5, 20), (207, 224)]}  # images de la réf. où l'index tendu portait le couteau
W_CONTACT, W_BLADE, W_OFF, W_DIR = 60.0, 60.0, 150.0, 10.0
W_SMOOTH_P, W_SMOOTH_R = 6.0, 6.0
STEP = 0.25  # pas des corrections (image) sur les pistes avec tours


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


ea = _load("export_anims")
pf, bp = ea.pf, ea.bp


class KnifeSamples:
	"""Cette classe permet de porter les points du couteau (repère de la Handle) : manche et anneau (qui peuvent entrer
	dans le bras), lame (qui ne doit pas y entrer)."""

	def __init__(self, path):
		"""Cette méthode permet de construire les points depuis knife_points.json (échelle du viewmodel)."""
		d = json.load(open(path, encoding="utf-8"))
		kp = pf.Knife(path)
		lo, hi = np.array(d["handle_box"][0]) * pf.SCALE, np.array(d["handle_box"][1]) * pf.SCALE
		lo, hi = np.minimum(lo, hi), np.maximum(lo, hi)
		grid = [np.array([x, y, z]) for x in np.linspace(lo[0], hi[0], 3) for y in np.linspace(lo[1], hi[1], 3) for z in np.linspace(lo[2], hi[2], 7)]
		r = d["ring_radius"] * pf.SCALE
		ring = [kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r]) for a in np.linspace(0, 2 * math.pi, 12, endpoint=False)]
		self.grip = np.array(grid + ring + [kp.ring])
		# lame : ses points hors de l'emprise du manche (la base de la lame longe le manche, elle se lit comme lui)
		self.blade = np.array([p for p in list(kp.blade) + [kp.tip] if not np.all((p > lo) & (p < hi))])


def box_signed(lower, pts):
	"""Cette méthode permet de donner la distance signée de chaque point à la boîte de l'avant-bras (négative dedans)."""
	q = np.abs((np.linalg.inv(lower) @ np.c_[pts, np.ones(len(pts))].T).T[:, :3])
	out = np.linalg.norm(np.maximum(q - HALF, 0.0), axis=1)
	inside = np.all(q < HALF, axis=1)
	return np.where(inside, -np.min(HALF - q, axis=1), out)


apply = ea.move_forearm  # bout déplacé de dp, rotation dr autour du bout (export_anims applique les mêmes corrections)


def far_points(lower):
	"""Cette méthode permet de donner les coins du bout visible opposé du bras (hors champ attendu) : le bras (pièce
	RightUpperArm, dans l'axe de l'avant-bras) prolonge l'avant-bras jusqu'à FAR_END du bout ; seule sa coupe se verrait."""
	end, d = pf.fist_end(lower), lower[:3, 1]
	hx, hz = lower[:3, 0] * HALF[0], lower[:3, 2] * HALF[2]
	return [end + d * FAR_END + hx * sx + hz * sz for sx in (-1, 1) for sz in (-1, 1)]


def inside_frame(p, aspect):
	"""Cette méthode permet de mesurer de combien un point entre dans le cadre (FOV vertical 90°, rapport `aspect`) :
	0 hors champ ou derrière la caméra, sinon la marge au bord le plus proche (coordonnées normalisées)."""
	if -p[2] < 0.05:
		return 0.0
	x, y = p[0] / -p[2] / aspect, p[1] / -p[2]
	return max(0.0, min(1.0 - abs(x), 1.0 - abs(y)))


def in_tour(name, frame):
	"""Cette méthode permet de savoir si une image de la réf. est dans un tour (couteau porté par l'index tendu)."""
	return any(a <= frame <= b for a, b in TOURS.get(name, []))


def setup(hand_json, name, poses, step=1.0):
	"""Cette méthode permet de lire la piste validée tous les `step` d'image : instants (numéros de la réf.), couteau et
	avant-bras de S4b."""
	keys, t0, sample = ea.track_poses(name, hand_json, poses, arm=False)
	n = int(round(keys[-1] - t0))
	frames = np.arange(0.0, n + 1e-9, step) + t0
	got = sample(frames)
	return frames, [k for k, _ in got], [lo for _, lo in got], t0, sample


def measures(knives, lowers, ks):
	"""Cette méthode permet de mesurer, par image, le contact (distance signée la plus faible du manche / anneau) et la
	pénétration maximale de la lame."""
	out = []
	for k, lo in zip(knives, lowers):
		g = box_signed(lo, np.array([bp.point(k, p) for p in ks.grip]))
		b = box_signed(lo, np.array([bp.point(k, p) for p in ks.blade]))
		out.append((float(g.min()), float(max(0.0, -b.min()))))
	return out


def fit(hand_json, name, poses, out):
	"""Cette méthode permet d'ajuster les corrections de l'avant-bras de toute une piste et de les écrire."""
	ks = KnifeSamples(os.environ["KNIFE_POINTS"])
	# pistes avec tours : corrections aux quarts d'image, sinon l'interpolation entre deux images perd le contact
	step = STEP if name in ea.HAND_TRACKS else 1.0
	frames, knives, lowers, t0, _ = setup(hand_json, name, poses, step)
	n = len(frames)
	smooth_p, smooth_r = W_SMOOTH_P / step**2, W_SMOOTH_R / step**2  # même raideur par seconde quel que soit le pas
	before = measures(knives, lowers, ks)
	ok = [g <= -CONTACT + 1e-3 and b <= BLADE_MAX for g, b in before]
	grip = [np.array([bp.point(k, p) for p in ks.grip]) for k in knives]
	blade = [np.array([bp.point(k, p) for p in ks.blade]) for k in knives]
	tour = [in_tour(name, f) for f in frames]
	w_prior = np.array([8.0 if o and not t else 0.6 for o, t in zip(ok, tour)])

	def residuals(x):
		"""Cette méthode permet de calculer les écarts de toutes les images pour les corrections x."""
		x = x.reshape(n, 6)
		res = []
		for i in range(n):
			lo = apply(lowers[i], x[i, :3], x[i, 3:])
			g = box_signed(lo, grip[i])
			c = float(g.min())
			res.append(max(0.0, c + CONTACT) * W_CONTACT)
			res.append(max(0.0, -c - CONTACT_MAX) * W_CONTACT * 0.3 if tour[i] else 0.0)
			b = box_signed(lo, blade[i])
			res.extend(np.maximum(0.0, -b - BLADE_MAX) * W_BLADE)
			res.extend(x[i, :3] * w_prior[i])
			res.extend(x[i, 3:] * w_prior[i] * 2.0)
			ang = math.degrees(np.linalg.norm(x[i, 3:]))
			res.append(0.0 if tour[i] else max(0.0, ang - 14.0) * W_DIR / 10)
			res.extend([inside_frame(p, 21 / 9) * W_OFF for p in far_points(lo)])
		for i in range(1, n - 1):
			res.extend((x[i - 1, :3] - 2 * x[i, :3] + x[i + 1, :3]) * smooth_p)
			res.extend((x[i - 1, 3:] - 2 * x[i, 3:] + x[i + 1, 3:]) * smooth_r)
		return np.array(res)

	per = len(residuals(np.zeros(n * 6))) - (n - 2) * 6
	per //= n
	sp = lil_matrix((n * per + (n - 2) * 6, n * 6), dtype=int)
	for i in range(n):
		sp[i * per : (i + 1) * per, i * 6 : i * 6 + 6] = 1
	for i in range(1, n - 1):
		r0 = n * per + (i - 1) * 6
		sp[r0 : r0 + 6, (i - 1) * 6 : (i + 2) * 6] = 1
	x0 = np.zeros(n * 6)
	sol = least_squares(residuals, x0, jac_sparsity=sp, method="trf", x_scale=0.1, max_nfev=200, verbose=0)
	x = sol.x.reshape(n, 6)
	data = {"name": name, "frames": frames.tolist(), "dp": x[:, :3].tolist(), "dr": x[:, 3:].tolist(), "cost": float(sol.cost)}
	json.dump(data, open(out, "w", encoding="utf-8"), indent=1)
	report(hand_json, name, poses, out)


def corrected(name, arm_path, frames_wanted, lowers):
	"""Cette méthode permet d'appliquer les corrections d'une piste (interpolées en PCHIP) aux avant-bras donnés."""
	d = json.load(open(arm_path, encoding="utf-8"))
	f = np.array(d["frames"])
	dp, dr = PchipInterpolator(f, np.array(d["dp"])), PchipInterpolator(f, np.array(d["dr"]))
	return [apply(lo, dp(t), dr(t)) for t, lo in zip(frames_wanted, lowers)]


def report(hand_json, name, poses, arm_path=None):
	"""Cette méthode permet de résumer une piste : contact, lame, direction, hors champ, vitesse angulaire du bras."""
	ks = KnifeSamples(os.environ["KNIFE_POINTS"])
	frames, knives, lowers, t0, _ = setup(hand_json, name, poses, STEP)
	news = corrected(name, arm_path, frames, lowers) if arm_path else lowers
	m = measures(knives, news, ks)
	gaps = [(float(f - t0), round(max(0.0, g), 3)) for f, (g, _) in zip(frames, m) if g > -0.02 + 1e-4]
	blades = [(float(f - t0), round(b, 3)) for f, (_, b) in zip(frames, m) if b > 0.03]
	dirs = [math.degrees(math.acos(min(1.0, float(a[:3, 1] @ b[:3, 1])))) for a, b in zip(lowers, news)]
	tours = [in_tour(name, f) for f in frames]
	moved = [float(np.linalg.norm(pf.fist_end(a) - pf.fist_end(b))) for a, b in zip(lowers, news)]
	off = max(inside_frame(p, 21 / 9) for lo in news for p in far_points(lo))
	off169 = max(inside_frame(p, 16 / 9) for lo in news for p in far_points(lo))
	whole = [lo for f, lo in zip(frames, news) if abs((f - t0) - round(f - t0)) < 1e-6]  # images entières seulement
	rots = [Rotation.from_matrix(b[:3, :3] @ a[:3, :3].T).magnitude() for a, b in zip(whole, whole[1:])]
	var = [abs(math.degrees(b - a)) for a, b in zip(rots, rots[1:])]
	print(f"== {name}" + (" (corrigé)" if arm_path else " (S4b)"))
	print(f"  contact manquant aux quarts d'image (pénétration < 0,02 ; image de piste, vide en stud) : {gaps or 'aucun'}")
	print(f"  lame dans le bras > 0,03 : {blades or 'aucune'}")
	print(f"  direction / S4b : hors tours max {max([d for d, t in zip(dirs, tours) if not t] or [0]):.1f}°, tours max {max([d for d, t in zip(dirs, tours) if t] or [0]):.1f}°")
	print(f"  bout du bras déplacé : max {max(moved):.3f} stud ; images validées hors tours déplacées de plus de 0,05 : {sorted({int(f - t0) for f, d, t in zip(frames, moved, tours) if d > 0.05 and not t})}")
	print(f"  bout opposé du bras dans le cadre 16:9 / 21:9 : {off169:.3f} / {off:.3f} ; variation de vitesse angulaire max {max(var):.1f}°/image (image {int(np.argmax(var)) + 1})")
	return m, news


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "fit":
		fit(*sys.argv[2:6])
	elif cmd == "report":
		report(*sys.argv[2:6])
