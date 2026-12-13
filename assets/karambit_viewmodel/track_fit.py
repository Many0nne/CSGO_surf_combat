# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg"]
# ///
"""Pistes du karambit image par image (#695, A1c-A1d) : le couteau d'abord, puis un poing provisoire, puis le bras.

  uv run assets/karambit_viewmodel/track_fit.py fit <Piste> <rig.json> <knife_points.json> <dossier_ref> <sortie.json>
  uv run assets/karambit_viewmodel/track_fit.py compose <Piste> <sortie.json> <dossier_ref> <captures_redressées> <livrables>

Relevés : relev/<Piste>.json (début, nombre d'images, relevés par image : anneau R, pointe T, pied de la lame B, milieu
du dos M, poing F, angle de la manche ; `off` = main hors champ et de quel côté ; `spin` = intervalles des tours autour de
l'index ; `hold` = tenue presque immobile, ajustée une image sur 8 puis interpolée). Images de la réf. : ref_frames.py.

fit :
1. le couteau seul, en 6 degrés de liberté, sur chaque image : ~80 points de la lame et de l'anneau dans la silhouette de
   la réf. (main + couteau, distance au masque), plus les relevés ; continuité forte en profondeur avec l'image voisine.
   Relevés manquants : interpolés entre les images voisines qui les ont. Dernière image = repos du rig (raccord Idle) ;
2. le poing provisoire (`Poing`, bloc à l'échelle d'une main autour du manche) suit le couteau comme au repos ; pendant un
   tour autour de l'index, il garde une orientation interpolée entre avant et après le tour, l'anneau restant au doigt ;
3. l'avant-bras part du poignet (derrière le poing, jamais au-dessus du manche), dans l'angle de la manche relevé,
   l'épaule hors champ, une longueur de manche visible, la lame non cachée.
Le poing ne sert qu'aux rendus de travail : il n'existe ni dans le .rbxm ni dans les pistes.

compose : vidéo côte à côte (flèches pointe / tranchant / axe de l'anneau et contour ajusté sur la réf.), trajectoires de
la pointe et de l'anneau, rapport ; les images `<Piste>_NP_XXXX` (rendu sans poing) donnent la vignette sans poing.
"""

import importlib.util
import json
import math
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("poses_fist", os.path.join(HERE, "poses_fist.py"))
pf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pf)
bp = pf.bp

W, H = 1280, 720
OFF = {"bas": np.array([0.0, -3.0, 0.5]), "droite": np.array([4.0, -2.5, 1.0]), "gauche": np.array([-4.0, -2.5, 1.0]), "haut": np.array([0.0, 3.0, 0.5])}
FIST_SIZE = (0.9, 1.0, 1.0)  # poing provisoire (épaisseur, dos → ventre, long du manche), studs : le gant de la réf.
WIDTH_CAP = 0.15  # largeur apparente maximale de l'avant-bras (fraction de l'écran) : repos 0,138
KEYS = ("R", "T", "B", "M")
REST_REL = {"R": [0.536, 0.763], "T": [0.847, 0.703], "B": [0.712, 0.768], "arm": 60}  # repos relevé sur la réf. (5:33)


def px(p):
	"""Cette méthode permet de projeter un point du repère caméra en pixels de l'image 1280×720 (FOV du jeu)."""
	return pf.safe_project(p) * [W, H]


def ring_samples(kp, n=14):
	"""Cette méthode permet d'échantillonner le bord extérieur de l'anneau dans le repère de la Handle."""
	r = 0.136 * pf.SCALE * 1.45
	return [kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r]) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]


def knife_point(kp, key):
	"""Cette méthode permet de donner le point du couteau qui correspond à une clé de relevé."""
	return {"R": kp.ring, "T": kp.tip, "B": kp.base, "M": kp.spine_mid}[key]


def load_track(name):
	"""Cette méthode permet de lire les relevés d'une piste et de compléter les images sans relevé par interpolation
	entre les images voisines qui ont la même clé (jamais à travers une image hors champ)."""
	data = json.load(open(os.path.join(HERE, "relev", f"{name}.json"), encoding="utf-8"))
	n = data["count"]
	raw = {int(k): v for k, v in data["frames"].items()}
	if not any(k in raw.get(n - 1, {}) for k in KEYS):  # la piste finit au repos : ses repères ferment l'interpolation
		raw[n - 1] = dict(REST_REL)
	frames = {}
	for i in range(n):
		if i in raw:
			frames[i] = dict(raw[i])
			continue
		prev = max((j for j in raw if j < i), default=None)
		nxt = min((j for j in raw if j > i), default=None)
		if prev is not None and "off" in raw[prev] and (nxt is None or "off" in raw[nxt] or nxt == n - 1 and "off" in raw[prev]):
			frames[i] = {"off": raw[prev]["off"], "arm": raw[prev].get("arm", 60)}
			continue
		rel = {}
		if prev is not None and nxt is not None and "off" not in raw[prev] and "off" not in raw[nxt]:
			u = (i - prev) / (nxt - prev)
			for key in KEYS + ("F", "arm"):
				if key in raw[prev] and key in raw[nxt]:
					a, b = np.array(raw[prev][key], dtype=float), np.array(raw[nxt][key], dtype=float)
					rel[key] = (a + (b - a) * u).tolist()
		frames[i] = rel
	data["frames"] = frames
	return data


class Frame:
	"""Cette classe permet de porter une image de la réf. : masque de la main et du couteau, distance au masque."""

	def __init__(self, ref_dir, i, rel):
		"""Cette méthode permet de lire le masque et de garder les taches proches des relevés (main au couteau)."""
		m = np.asarray(Image.open(os.path.join(ref_dir, f"mask_{i:04d}.png"))) > 0
		lab, _ = ndimage.label(m)
		keep = np.zeros_like(m)
		ys, xs = np.nonzero(lab)
		for key in KEYS + ("F",):
			if key in rel and len(xs):
				x, y = rel[key][0] * W, rel[key][1] * H
				j = np.argmin((xs - x) ** 2 + (ys - y) ** 2)
				if (xs[j] - x) ** 2 + (ys[j] - y) ** 2 < 60**2:
					keep |= lab == lab[ys[j], xs[j]]
		self.mask = keep
		self.dist = ndimage.distance_transform_edt(~keep) if keep.any() else None

	def distance(self, q):
		"""Cette méthode permet de lire la distance (px) d'un point de l'image au masque ; None hors de l'image."""
		if self.dist is None or not (0 <= q[0] < W - 1 and 0 <= q[1] < H - 1):
			return None
		return float(ndimage.map_coordinates(self.dist, [[q[1]], [q[0]]], order=1)[0])


class KnifeFit:
	"""Cette classe permet d'ajuster la pose du couteau seul (6 degrés de liberté) sur une image de la réf."""

	def __init__(self, kp):
		"""Cette méthode permet de préparer les points de silhouette (lame et anneau)."""
		self.kp = kp
		self.samples = list(kp.blade) + ring_samples(kp)

	def residuals(self, x, rel, frame, prev):
		"""Cette méthode permet de calculer les écarts : relevés (px/10), silhouette (px/6), continuité, point derrière
		la caméra."""
		knife = bp.frame(Rotation.from_rotvec(x[:3]).as_matrix(), x[3:6])
		out = []
		for key in KEYS:
			if key in rel:
				q = px(bp.point(knife, knife_point(self.kp, key)))
				w = {"R": 1.5, "T": 1.5, "B": 0.8, "M": 1.0}[key]
				out += [(q[0] - rel[key][0] * W) / 10 * w, (q[1] - rel[key][1] * H) / 10 * w]
			else:
				out += [0.0, 0.0]
		for s in self.samples:
			p3 = bp.point(knife, s)
			d = frame.distance(px(p3)) if -p3[2] > 0.2 else None
			out.append(0.0 if d is None else d / 6)
		ring = bp.point(knife, self.kp.ring)
		out.append(max(0.0, 0.4 + ring[2]) * 20)
		if prev is not None:
			out += list(Rotation.from_matrix(prev[:3, :3].T @ knife[:3, :3]).as_rotvec() * 0.5)
			delta = knife[:3, 3] - prev[:3, 3]
			# continuité, plus forte en profondeur : avec peu de relevés, un petit couteau lointain tiendrait dans la main
			out += [delta[0] * 1.0, delta[1] * 1.0, delta[2] * 4.0]
		else:
			out += [0.0] * 6
		return out

	def fit(self, rel, frame, starts, prev):
		"""Cette méthode permet d'ajuster depuis plusieurs départs et de garder le meilleur ; renvoie (couteau, coût)."""
		best = None
		for s in starts:
			x0 = np.concatenate([Rotation.from_matrix(s[:3, :3]).as_rotvec(), s[:3, 3]])
			sol = least_squares(self.residuals, x0, args=(rel, frame, prev), max_nfev=300)
			if best is None or sol.cost < best[1]:
				best = (sol.x, sol.cost)
		return bp.frame(Rotation.from_rotvec(best[0][:3]).as_matrix(), best[0][3:6]), best[1]

	def measure(self, knife, rel, frame):
		"""Cette méthode permet de mesurer l'écart de silhouette (distance moyenne et maximale des points du couteau au
		masque, part des points dedans) et l'écart aux relevés (px sur 1280)."""
		ds = []
		for s in self.samples:
			p3 = bp.point(knife, s)
			d = frame.distance(px(p3)) if -p3[2] > 0.2 else None
			if d is not None:
				ds.append(d)
		out = {"mean": float(np.mean(ds)) if ds else None, "max": float(np.max(ds)) if ds else None, "inside": sum(1 for d in ds if d < 1.0) / len(ds) if ds else None}
		for key in ("R", "T", "B"):
			if key in rel:
				out[key] = float(np.linalg.norm(px(bp.point(knife, knife_point(self.kp, key))) - np.array(rel[key]) * [W, H]))
		return out


def starts_around(base, k, seed):
	"""Cette méthode permet de proposer des départs : la pose donnée, des rotations voisines et des rotations aléatoires."""
	out = [base]
	rng = np.random.default_rng(seed)
	for _ in range(6):
		m = base.copy()
		m[:3, :3] = Rotation.from_rotvec(rng.normal(0, 0.5, 3)).as_matrix() @ base[:3, :3]
		out.append(m)
	for r in Rotation.random(k, random_state=seed):
		m = base.copy()
		m[:3, :3] = r.as_matrix()
		out.append(m)
	return out


def place_on_ray(knife, kp, uv, depth):
	"""Cette méthode permet de déplacer un couteau pour que son anneau tombe sur un point de l'écran à une profondeur."""
	m = knife.copy()
	m[:3, 3] += bp.ray(uv) * depth - bp.point(knife, kp.ring)
	return m


def interp_pose(a, b, u):
	"""Cette méthode permet d'interpoler deux repères (position linéaire, rotation par slerp)."""
	rot = Slerp([0, 1], Rotation.from_matrix([a[:3, :3], b[:3, :3]]))([u]).as_matrix()[0]
	return bp.frame(rot, a[:3, 3] + (b[:3, 3] - a[:3, 3]) * u)


class Rig:
	"""Cette classe permet de porter la prise : centre du manche (poing provisoire, bout de l'avant-bras) dans le repère
	du couteau."""

	def __init__(self, rig_path, kp):
		"""Cette méthode permet de lire le repos du rig et de placer le centre du manche, où s'arrête l'avant-bras."""
		self.fist = pf.Fist(rig_path, kp)
		self.kp = kp
		self.rest = self.fist.rest_knife
		self.grip = kp.ring * 0.45 + kp.base * 0.55  # centre du manche : le poing l'entoure, l'avant-bras s'y arrête
		self.ring_in_fist = kp.ring - self.grip  # anneau dans le repère du poing (mêmes axes que le couteau)

	def fist_frame(self, knife):
		"""Cette méthode permet de donner le repère du poing quand il tient le couteau comme au repos."""
		return bp.frame(knife[:3, :3], bp.point(knife, self.grip))


def sleeve_angle(wrist, d):
	"""Cette méthode permet de lire l'angle à l'écran de la manche (0 = droite, 90 = bas) sur sa partie visible, du poignet
	jusqu'à 1,6 stud ou jusqu'au plan proche : sur 0,8 stud, la perspective d'un bras qui vient vers la caméra faussait
	la direction perçue (estoc : manche vers le haut à droite pour un relevé à 65° vers le bas)."""
	length = 1.6
	if d[2] > 1e-6:  # le bras vient vers la caméra : s'arrêter avant le plan proche
		length = min(length, max(0.2, (-wrist[2] - 0.3) / d[2]))
	return pf.screen_angle(wrist, wrist + d * length)


def forearm_width(end, d):
	"""Cette méthode permet de mesurer la largeur apparente de l'avant-bras (fraction de la largeur d'écran) au milieu de
	sa partie visible, comme ThinArms.apparentWidth ; 0 s'il est hors de l'image."""
	axis = d
	lower = lower_of(end, d, np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([1.0, 0.0, 0.0]))
	m = bp.forearm_metrics({"wrist": end, "elbow": end + axis * bp.LOWER_LEN, "RightLowerArm": lower})
	return m["width"] if m else 0.0


def arm_for(rig, knife, fist, arm_angle, prev_dir):
	"""Cette méthode permet de placer l'avant-bras dont l'axe passe par le centre du manche et s'y arrête (sans poing, le
	bout du bras touche le manche ; rien ne dépasse au-delà) : direction cherchée sur une grille pour l'angle de la manche
	relevé, l'épaule hors champ, une largeur apparente plafonnée (WIDTH_CAP, celle du repos), le manche serré en travers,
	la continuité, puis la lame la moins cachée parmi les meilleures. Renvoie (avant-bras, bras, direction)."""
	end = fist[:3, 3]  # centre du manche
	axis = knife[:3, :3] @ np.array([0.0, 0.0, 1.0])
	cands = []
	for el in np.linspace(-80, 80, 33):
		for az in np.linspace(0, 360, 72, endpoint=False):
			d = np.array([math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el))])
			a = sleeve_angle(end, d)
			cost = abs((a - arm_angle + 180) % 360 - 180) / 4  # angle de la manche relevé : critère principal
			shoulder = end + d * (bp.LOWER_LEN + bp.UPPER_LEN)
			if -shoulder[2] > bp.NEAR:
				u, v = bp.project(shoulder)
				cost += max(0.0, min(u, 1 - u, v, 1 - v) + 0.1) * 40
			cost += max(0.0, 0.8 - bp.camera_distance(end, shoulder)) * 20
			cost += abs(float(d @ axis)) * 0.5  # le poing serre le manche en travers
			if bp.visible(end) and not bp.visible(end + d * 1.2):
				cost += 3.0
			if prev_dir is not None:
				cost += float(np.linalg.norm(d - prev_dir)) * 1.0
			cands.append((cost, d))
	cands.sort(key=lambda c: c[0])
	best = None
	for cost, d in cands[:150]:
		lower = lower_of(end, d, axis)
		cost += pf.hidden_blade(knife, lower, rig.kp.blade) / len(rig.kp.blade) * 6.0  # sur la réf., la lame passe devant
		cost += max(0.0, forearm_width(end, d) - WIDTH_CAP) * 600  # plafond de largeur : un bras qui vient sur la caméra
		if best is None or cost < best[0]:
			best = (cost, d, lower)
	_, d, lower = best
	arm = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)
	return lower, arm, d


def contact(rig, knife, lower, target):
	"""Cette méthode permet de contrôler la prise sans poing : distance (px sur 1280) du bout de l'avant-bras au point du
	couteau qu'il doit toucher (centre du manche, ou anneau pendant un tour autour de l'index), et longueur (studs) dont l'avant-bras dépasserait au-delà du centre du manche, vers le dos ou l'anneau."""
	end = pf.fist_end(lower)
	gap_px = float(np.linalg.norm(px(end) - px(target)))
	beyond = max(0.0, float((bp.point(knife, rig.grip) - end) @ -lower[:3, 1]))
	return gap_px, beyond


def lower_of(wrist, d, axis):
	"""Cette méthode permet de construire la pièce d'avant-bras depuis le poignet et sa direction (vers le coude)."""
	hx = bp.unit(axis - d * (axis @ d))
	if not np.all(np.isfinite(hx)):
		hx = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
	return bp.frame(np.column_stack([hx, d, np.cross(hx, d)]), wrist + d * pf.LOWER_PIECE / 2)


def segments(frames, n):
	"""Cette méthode permet de découper une piste en suites d'images visibles consécutives."""
	out, cur = [], []
	for i in range(n):
		if "off" in frames[i]:
			if cur:
				out.append(cur)
			cur = []
		else:
			cur.append(i)
	if cur:
		out.append(cur)
	return out


def fit(name, rig_path, kp_path, ref_dir, out):
	"""Cette méthode permet de poser le couteau image par image, puis le poing et le bras, et d'écrire pièces et rapport."""
	kp = pf.Knife(kp_path)
	rig = Rig(rig_path, kp)
	track = load_track(name)
	n, frames = track["count"], track["frames"]
	holds = [range(a, b + 1) for a, b in track.get("hold", [])]
	kf = KnifeFit(kp)
	knives, info = {}, {}
	last = n - 1
	poses_path = out.replace(".json", "_poses.json")
	reuse = os.environ.get("REUSE_KNIVES") == "1" and os.path.exists(poses_path)
	if reuse:  # poses du couteau déjà validées : seuls poing et bras sont recalculés
		old = json.load(open(poses_path, encoding="utf-8"))
		knives = {int(k): bp.cf_matrix(v) for k, v in old["knives"].items()}
		info = {int(k): {kk: vv for kk, vv in v.items() if kk not in ("arm", "arm_ref", "hidden")} for k, v in old["info"].items()}
	for seg in [] if reuse else segments(frames, n):
		backward = seg[-1] == last
		order = list(reversed(seg)) if backward else seg
		prev = rig.rest if backward else None
		if not backward:
			before = max((j for j in knives if j < seg[0]), default=None)
			prev = knives[before] if before is not None else None
		for k, i in enumerate(order):
			rel = frames[i]
			if i == last:
				knives[i] = rig.rest  # raccord à l'Idle : la piste finit sur le repos du rig
				info[i] = kf.measure(rig.rest, rel, Frame(ref_dir, i, rel))
				prev = rig.rest
				continue
			in_hold = any(i in h for h in holds)
			if in_hold and i % 8 and not any(i in (h.start, h.stop - 1) for h in holds):
				continue  # tenue : ajustée une image sur 8, le reste est interpolé plus bas
			frame = Frame(ref_dir, i, rel)
			base = prev if prev is not None else rig.rest
			if "R" in rel:
				base = place_on_ray(base, kp, rel["R"], max(1.2, -bp.point(base, kp.ring)[2]))
			starts = starts_around(base, 24 if prev is None else 10, seed=i)
			knife, _ = kf.fit(rel, frame, starts, prev)
			knives[i] = knife
			info[i] = kf.measure(knife, rel, frame)
			prev = knife
	fitted = sorted(i for i in knives if "interp" not in info.get(i, {}) and "off" not in info.get(i, {}))
	for h in holds:  # images de tenue non ajustées : interpolées entre les images ajustées voisines
		for i in h:
			if i not in knives:
				a = max(j for j in fitted if j < i)
				b = min(j for j in fitted if j > i)
				knives[i] = interp_pose(knives[a], knives[b], (i - a) / (b - a))
				info[i] = {"interp": True}
	for i in range(n):  # hors champ : pose voisine visible poussée loin du cadre
		if i not in knives:
			side = frames[i]["off"]
			vis = sorted(j for j in knives if "off" not in frames[j] and j in fitted)
			src = min(vis, key=lambda j: abs(j - i))
			m = knives[src].copy()
			m[:3, 3] += OFF[side]
			knives[i] = m
			info[i] = {"off": side}
	# poing : comme au repos, sauf pendant un tour autour de l'index (orientation interpolée, anneau au doigt)
	fists = {i: rig.fist_frame(knives[i]) for i in range(n)}
	for a, b in track.get("spin", []):
		fa, fb = fists[max(a - 1, 0)], fists[min(b + 1, n - 1)]
		for i in range(a, b + 1):
			u = (i - a + 1) / (b - a + 2)
			rot = interp_pose(fa, fb, u)[:3, :3]
			ring = bp.point(knives[i], kp.ring)
			fists[i] = bp.frame(rot, ring - rot @ rig.ring_in_fist)
	# bout de l'avant-bras : centre du manche ; pendant un tour autour de l'index, le couteau tourne autour du doigt et le
	# bras va jusqu'à l'anneau (transition sur 2 images), sinon un vide s'ouvre entre le bras et le couteau sans poing
	anchors = {i: bp.point(knives[i], rig.grip) for i in range(n)}
	for a, b in track.get("spin", []):
		for i in range(max(a - 1, 0), min(b + 2, n)):
			w = max(0.0, min(1.0, (i - a + 2) / 3, (b - i + 2) / 3))
			anchors[i] = anchors[i] + (bp.point(knives[i], kp.ring) - anchors[i]) * w
	parts, prev_dir, report = {}, None, []
	for i in range(n):
		rel = frames[i]
		arm_angle = rel.get("arm", 60)
		anchor = bp.frame(fists[i][:3, :3], anchors[i])
		lower, arm, prev_dir = arm_for(rig, knives[i], anchor, arm_angle, prev_dir)
		upper = arm["RightUpperArm"]
		hand = lower.copy()
		hand[:3, 3] = pf.fist_end(lower) + lower[:3, 1] * bp.HAND_SIZE / 2
		entry = {"Handle": bp.cf_list(knives[i]), "RightLowerArm": bp.cf_list(lower), "RightUpperArm": bp.cf_list(upper), "RightHand": bp.cf_list(hand)}
		parts[f"{name}_{i:04d}"] = dict(entry, Poing=bp.cf_list(fists[i]))
		parts[f"{name}_NP_{i:04d}"] = entry
		inf = info[i]
		inf["arm_ref"] = rel.get("arm")
		inf["arm"] = sleeve_angle(pf.fist_end(lower), lower[:3, 1])
		inf["hidden"] = pf.hidden_blade(knives[i], lower, kp.blade) / len(kp.blade)
		inf["gap"], inf["beyond"] = contact(rig, knives[i], lower, anchors[i])
		inf["width"] = forearm_width(pf.fist_end(lower), lower[:3, 1])
		report.append((i, inf))
	json.dump(parts, open(out, "w", encoding="utf-8"))
	json.dump({"name": name, "start": track["start"], "count": n, "knives": {str(i): bp.cf_list(knives[i]) for i in range(n)}, "info": {str(i): inf for i, inf in report}}, open(out.replace(".json", "_poses.json"), "w", encoding="utf-8"), indent=1)
	lines = [
		f"### {name} ({n} images, {track['start']:.2f} s)",
		"",
		"| image | silhouette moy. / max (px sur 1280) | dans le masque | anneau | pointe | pied | manche réf. / nous | lame cachée | largeur avant-bras | bout du bras → manche (px) |",
		"|---|---|---|---|---|---|---|---|---|---|",
	]
	for i, inf in report:
		if "off" in inf:
			lines.append(f"| {i} | hors champ ({inf['off']}) | | | | | | | | |")
		elif inf.get("interp"):
			lines.append(f"| {i} | tenue, interpolée | | | | | {inf['arm_ref']}° / {inf['arm']:.0f}° | {inf['hidden']:.0%} | {inf['width']:.3f} | {inf['gap']:.0f} |")
		elif inf["mean"] is None:
			lines.append(f"| {i} | (rien dans l'image) | | | | | | |")
		else:
			g = lambda k: f"{inf[k]:.0f}" if k in inf else "—"  # noqa: E731
			ref_arm = f"{inf['arm_ref']:.0f}" if inf["arm_ref"] is not None else "—"
			lines.append(f"| {i} | {inf['mean']:.1f} / {inf['max']:.0f} | {inf['inside']:.0%} | {g('R')} | {g('T')} | {g('B')} | {ref_arm}° / {inf['arm']:.0f}° | {inf['hidden']:.0%} | {inf['width']:.3f} | {inf['gap']:.0f} (dépasse {inf['beyond']:.2f}) |")
	open(out.replace(".json", "_rapport.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
	sys.stdout.reconfigure(encoding="utf-8")
	print("\n".join(lines))


ARROWS = (("pointe", (255, 60, 60)), ("tranchant", (255, 200, 0)), ("anneau", (60, 220, 255)))


def directions(knife, kp, grip):
	"""Cette méthode permet de donner les flèches de direction du couteau en pixels : pointe (prise → pointe), tranchant
	(dos → fil au milieu de la lame, allongé), axe de l'anneau (normale à la lame, depuis l'anneau)."""
	g = bp.point(knife, grip)
	mid_s = bp.point(knife, kp.spine_mid)
	mid_e = bp.point(knife, kp.edge[len(kp.edge) // 2])
	ring = bp.point(knife, kp.ring)
	return {
		"pointe": (px(g), px(bp.point(knife, kp.tip))),
		"tranchant": (px(mid_s), px(mid_s + (mid_e - mid_s) * 3.0)),
		"anneau": (px(ring), px(ring + knife[:3, :3] @ np.array([0.4, 0.0, 0.0]))),
	}


def draw_overlay(img, knife, kp, grip, contour=True):
	"""Cette méthode permet de dessiner sur une image 1280×720 le contour du couteau ajusté et ses flèches de direction."""
	d = ImageDraw.Draw(img)
	if contour:
		blade = list(kp.spine) + list(reversed(kp.edge))
		pts = [tuple(px(bp.point(knife, p))) for p in blade]
		d.line(pts + [pts[0]], fill=(0, 255, 120), width=2)
		rp = [tuple(px(bp.point(knife, p))) for p in ring_samples(kp, 24)]
		d.line(rp + [rp[0]], fill=(0, 255, 120), width=2)
	for name, col in ARROWS:
		a, b = directions(knife, kp, grip)[name]
		d.line([tuple(a), tuple(b)], fill=col, width=4)
		v = b - a
		nrm = np.linalg.norm(v)
		if nrm > 1:
			u = v / nrm
			p = np.array([-u[1], u[0]])
			d.polygon([tuple(b), tuple(b - u * 14 + p * 7), tuple(b - u * 14 - p * 7)], fill=col)
	return img


def render_frame(path):
	"""Cette méthode permet de lire une capture redressée (viewport) et de la recadrer au centre en 16:9, 1280×720."""
	im = Image.open(path).convert("RGB")
	w = round(im.height * 16 / 9)
	cx = im.width // 2
	return im.crop((cx - w // 2, 0, cx - w // 2 + w, im.height)).resize((W, H))


def compose(name, out_json, ref_dir, cap_dir, deliv):
	"""Cette méthode permet de produire la vidéo côte à côte avec surcouches, les trajectoires et la vignette sans poing."""
	import imageio_ffmpeg

	data = json.load(open(out_json.replace(".json", "_poses.json"), encoding="utf-8"))
	n, start = data["count"], data["start"]
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	rig = Rig(os.environ["RIG"], kp)
	track = load_track(name)
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 24)
	small = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 14)
	os.makedirs(deliv, exist_ok=True)
	prefix = "NP_" if os.environ.get("NO_FIST") == "1" else ""  # vidéo sans poing : ce que montre le jeu
	ff = imageio_ffmpeg.get_ffmpeg_exe()
	video = os.path.join(deliv, f"{name}_cote_a_cote.mp4")
	proc = subprocess.Popen([ff, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1280x380", "-r", "30", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", video], stdin=subprocess.PIPE)
	pairs = []
	for i in range(n):
		knife = bp.cf_matrix(data["knives"][str(i)])
		ref = draw_overlay(Image.open(os.path.join(ref_dir, f"ref_{i:04d}.png")).convert("RGB"), knife, kp, rig.grip)
		ren = draw_overlay(render_frame(os.path.join(cap_dir, f"{name}_{prefix}{i:04d}.png")), knife, kp, rig.grip, contour=False)
		board = Image.new("RGB", (W * 2, H + 40), (20, 20, 22))
		board.paste(ref, (0, 40))
		board.paste(ren, (W, 40))
		d = ImageDraw.Draw(board)
		d.text((10, 6), f"{name} réf. image {i} ({start + i / 30:.3f} s), contour vert = notre couteau posé sur la réf.", fill=(255, 220, 60), font=font)
		d.text((W + 10, 6), f"rendu sans skin, {'sans poing (jeu)' if prefix else 'poing provisoire'}, image {i}", fill=(120, 220, 255), font=font)
		pairs.append(board.resize((1280, 380)))
	seq = list(range(n)) * 3 + [i for i in range(n) for _ in range(4)]
	if n > 100:  # Inspect : une seule fois à vitesse réelle, ralenti sur les tours seulement
		spins = [i for a, b in track.get("spin", []) for i in range(max(a - 4, 0), min(b + 5, n))]
		seq = list(range(n)) + [i for i in spins for _ in range(4)]
	for k, i in enumerate(seq):
		frame = pairs[i].copy()
		label = "×1" if k < (3 * n if n <= 100 else n) else "ralenti ×4"
		ImageDraw.Draw(frame).text((600, 350), label, fill=(255, 255, 255), font=font)
		proc.stdin.write(frame.tobytes())
	proc.stdin.close()
	proc.wait()
	plate = Image.open(os.path.join(ref_dir, "plate.png")).convert("RGB")
	d = ImageDraw.Draw(plate)
	rel = track["frames"]
	for key, pt, col_ref, col_us in (("T", kp.tip, (255, 40, 40), (255, 170, 170)), ("R", kp.ring, (0, 160, 0), (140, 255, 140))):
		ref_pts = [(i, np.array(rel[i][key]) * [W, H]) for i in range(n) if key in rel[i]]
		us_pts = [(i, px(bp.point(bp.cf_matrix(data["knives"][str(i)]), pt))) for i in range(n) if "off" not in rel[i]]
		for seg, col, width in ((ref_pts, col_ref, 5), (us_pts, col_us, 2)):
			runs, cur = [], []
			for i, p in seg:
				if cur and i != cur[-1][0] + 1:
					runs.append(cur)
					cur = []
				cur.append((i, p))
			runs.append(cur)
			for run in runs:
				if len(run) > 1:
					d.line([tuple(p) for _, p in run], fill=col, width=width)
				for i, p in run:
					if 0 <= p[0] <= W and 0 <= p[1] <= H and (n <= 100 or i % 6 == 0):
						d.ellipse([p[0] - 4, p[1] - 4, p[0] + 4, p[1] + 4], outline=col, width=2)
						d.text((p[0] + 6, p[1] - 16), str(i), fill=col, font=small)
	d.rectangle([0, 0, W, 34], fill=(255, 255, 255))
	d.text((10, 6), f"{name} : pointe rouge épais = réf., rose fin = nous ; anneau vert épais = réf., vert clair fin = nous", fill=(0, 0, 0), font=font)
	plate.save(os.path.join(deliv, f"{name}_trajectoires.png"))
	picks = [int(v) for v in os.environ.get("NP_FRAMES", "").split(",") if v]
	tiles = []
	for i in picks:
		path = os.path.join(cap_dir, f"{name}_NP_{i:04d}.png")
		if os.path.exists(path):
			ref = Image.open(os.path.join(ref_dir, f"ref_{i:04d}.png")).convert("RGB").resize((640, 360))
			ren = render_frame(path).resize((640, 360))
			t = Image.new("RGB", (1280, 390), (20, 20, 22))
			t.paste(ref, (0, 30))
			t.paste(ren, (640, 30))
			ImageDraw.Draw(t).text((8, 4), f"{name} image {i} : réf. / rendu sans poing (ce que montre le jeu)", fill=(255, 220, 60), font=font)
			tiles.append(t)
	if tiles:
		b = Image.new("RGB", (1280, 390 * len(tiles)))
		for j, t in enumerate(tiles):
			b.paste(t, (0, 390 * j))
		b.save(os.path.join(deliv, f"{name}_sans_poing.jpg"), quality=85)
	print("ok", video)


if __name__ == "__main__":
	if sys.argv[1] == "fit":
		fit(*sys.argv[2:7])
	else:
		compose(*sys.argv[2:7])
