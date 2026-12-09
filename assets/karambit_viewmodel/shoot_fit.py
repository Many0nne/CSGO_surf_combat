# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg"]
# ///
"""Taille 1 (Shoot) du karambit image par image (#695, A1c) : le couteau d'abord, le bras ensuite.

  uv run assets/karambit_viewmodel/shoot_fit.py fit <rig.json> <knife_points.json> <dossier_ref> <sortie.json>
  uv run assets/karambit_viewmodel/shoot_fit.py compose <sortie.json> <dossier_ref> <captures_redressées> <dossier_livrables>

fit : pour chaque image de la réf. (ref_frames.py : ref_XXXX.png, mask_XXXX.png), pose du couteau en 6 degrés de liberté
(position + rotation complète) qui superpose sa silhouette (lame et anneau, ~80 points) au masque de la main et du
couteau (distance au masque), et l'anneau, la pointe et le pied de la lame aux relevés (shoot_relev.json). Une clé par
image ; images hors champ : pose de sortie poussée loin du cadre. La dernière image est le repos du rig (raccord à l'Idle).
Puis l'avant-bras suit le couteau : son bout sur la prise du repos (point du manche), direction choisie pour l'angle de la
manche relevé, l'épaule hors champ, la lame non cachée. Écrit les pièces par image (repère caméra, ids Shoot_XXXX) plus une
aide visuelle provisoire `AideGant` (bloc autour du manche, rendu seulement) et le rapport des écarts.

compose : surcouche des directions du couteau (pointe, tranchant, axe de l'anneau) et du contour ajusté, sur la réf. et sur
le rendu ; vidéo côte à côte (vitesse réelle ×3, puis ralenti ×4) ; trajectoires de la pointe et de l'anneau ; tableau.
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
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("poses_fist", os.path.join(HERE, "poses_fist.py"))
pf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pf)
bp = pf.bp

W, H = 1280, 720
N_FRAMES = 27  # 0,87 s à 30 i/s
OFF = {"bas": np.array([0.0, -3.0, 0.5]), "droite": np.array([4.0, -2.5, 1.0])}


def px(p):
	"""Cette méthode permet de projeter un point du repère caméra en pixels de l'image 1280×720 (FOV du jeu)."""
	return pf.safe_project(p) * [W, H]


def ring_samples(kp, n=14):
	"""Cette méthode permet d'échantillonner l'anneau (cercle du trou + épaisseur) dans le repère de la Handle."""
	r = 0.136 * pf.SCALE * 1.45  # bord extérieur de l'anneau
	return [kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r]) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]


def outline(kp):
	"""Cette méthode permet de lister le contour du couteau (dos, pointe, tranchant, anneau) pour la superposition."""
	return list(kp.spine) + list(reversed(kp.edge)), ring_samples(kp, 24)


class Frame:
	"""Cette classe permet de porter une image de la réf. : masque du couteau et de sa main, distance au masque."""

	def __init__(self, ref_dir, i, rel):
		"""Cette méthode permet de lire le masque et de garder la tache qui contient les relevés (main au couteau)."""
		m = np.asarray(Image.open(os.path.join(ref_dir, f"mask_{i:04d}.png"))) > 0
		lab, n = ndimage.label(m)
		keep = np.zeros_like(m)
		for key in ("R", "T", "B"):
			if key in rel:
				x, y = int(min(max(rel[key][0], 0), 0.999) * W), int(min(max(rel[key][1], 0), 0.999) * H)
				ys, xs = np.nonzero(lab)
				if len(xs):
					j = np.argmin((xs - x) ** 2 + (ys - y) ** 2)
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
		"""Cette méthode permet de calculer les écarts : relevés (px/10), silhouette (distance au masque, px/6), continuité
		avec l'image précédente (faible), point derrière la caméra."""
		knife = bp.frame(Rotation.from_rotvec(x[:3]).as_matrix(), x[3:6])
		out = []
		for key, p in (("R", self.kp.ring), ("T", self.kp.tip), ("B", self.kp.base)):
			if key in rel:
				q = px(bp.point(knife, p))
				w = 1.5 if key != "B" else 1.0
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
			# continuité, plus forte en profondeur : avec l'anneau seul comme relevé (poing qui rentre par le bas), la
			# silhouette ne fixe pas la taille et un petit couteau lointain tiendrait dans le masque de la main
			out += [delta[0] * 1.0, delta[1] * 1.0, delta[2] * 4.0]
		else:
			out += [0.0] * 6
		return out

	def fit(self, rel, frame, starts, prev):
		"""Cette méthode permet d'ajuster depuis plusieurs départs et de garder le meilleur ; renvoie (couteau, coût)."""
		best = None
		for s in starts:
			x0 = np.concatenate([Rotation.from_matrix(s[:3, :3]).as_rotvec(), s[:3, 3]])
			sol = least_squares(self.residuals, x0, args=(rel, frame, prev), max_nfev=400)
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
		err = {}
		for key, p in (("R", self.kp.ring), ("T", self.kp.tip), ("B", self.kp.base)):
			if key in rel:
				err[key] = float(np.linalg.norm(px(bp.point(knife, p)) - np.array(rel[key]) * [W, H]))
		inside = sum(1 for d in ds if d < 1.0) / len(ds) if ds else None
		return {"mean": float(np.mean(ds)) if ds else None, "max": float(np.max(ds)) if ds else None, "inside": inside, "n": len(ds), **err}


def starts_around(base, k=24, seed=0):
	"""Cette méthode permet de proposer des départs : la pose donnée et des rotations aléatoires autour de son centre."""
	out = [base]
	rng = np.random.default_rng(seed)
	for r in Rotation.random(k, random_state=seed):
		m = base.copy()
		m[:3, :3] = r.as_matrix()
		out.append(m)
	for _ in range(6):
		m = base.copy()
		m[:3, :3] = Rotation.from_rotvec(rng.normal(0, 0.5, 3)).as_matrix() @ base[:3, :3]
		out.append(m)
	return out


def place_on_ray(knife, kp, uv, depth):
	"""Cette méthode permet de déplacer un couteau pour que son anneau tombe sur un point de l'écran à une profondeur."""
	m = knife.copy()
	ring = bp.point(knife, kp.ring)
	m[:3, 3] += bp.ray(uv) * depth - ring
	return m


def arm_for(knife, grip_local, arm_angle, prev_dir, kp):
	"""Cette méthode permet de placer l'avant-bras qui suit le couteau : bout de l'avant-bras sur le point de prise du
	manche, direction (vers le coude) choisie sur une grille de directions pour l'angle de la manche relevé, l'épaule hors
	champ (bras dans l'axe), la lame non cachée, la continuité avec l'image précédente. Renvoie (avant-bras, bras)."""
	end = bp.point(knife, grip_local)
	axis = knife[:3, :3] @ np.array([0.0, 0.0, 1.0])  # axe du manche
	best = None
	for el in np.linspace(-80, 80, 33):
		for az in np.linspace(0, 360, 72, endpoint=False):
			d = np.array([math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el))])
			a = pf.screen_angle(end, end + d * 0.8)
			cost = abs((a - arm_angle + 180) % 360 - 180) / 10
			shoulder = end + d * (bp.LOWER_LEN + bp.UPPER_LEN)
			if -shoulder[2] > bp.NEAR:
				u, v = bp.project(shoulder)
				cost += max(0.0, min(u, 1 - u, v, 1 - v) + 0.1) * 40
			cost += max(0.0, 0.8 - bp.camera_distance(end, shoulder)) * 20
			cost += abs(float(d @ axis)) * 1.0  # le poing serre le manche en travers
			seen = end + d * 1.2  # la manche se voit sur la réf. : une longueur d'avant-bras reste dans le champ
			if not bp.visible(seen):
				cost += 5.0
			if prev_dir is not None:
				cost += float(np.linalg.norm(d - prev_dir)) * 2.0
			if best is None or cost < best[0]:
				best = (cost, d)
	d = best[1]
	hx = bp.unit(axis - d * (axis @ d))
	if np.linalg.norm(hx) < 1e-6:
		hx = bp.unit(np.cross(d, [0.0, 1.0, 0.0]))
	z = np.cross(hx, d)
	lower = bp.frame(np.column_stack([hx, d, z]), end + d * pf.LOWER_PIECE / 2)
	arm = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)
	hidden = pf.hidden_blade(knife, lower, kp.blade) / len(kp.blade)
	return lower, arm, d, hidden


def fit(rig_path, kp_path, ref_dir, out):
	"""Cette méthode permet de poser le couteau image par image, puis le bras, et d'écrire pièces, poses et rapport."""
	kp = pf.Knife(kp_path)
	fist = pf.Fist(rig_path, kp)
	rel_all = json.load(open(os.path.join(HERE, "shoot_relev.json"), encoding="utf-8"))
	kf = KnifeFit(kp)
	rest = fist.rest_knife
	rest_end = pf.fist_end(fist.rest_lower)
	grip_local = (np.linalg.inv(rest) @ np.append(rest_end, 1.0))[:3]  # point du manche où le poing serre (repos)
	knives, info = {}, {}
	# images visibles, dans l'ordre du geste ; chaque ajustement part du précédent
	order_a = [0, 2, 3, 4]
	order_b = [26, 25, 24, 23, 22, 21, 20, 19, 18, 17]  # retour : en partant du repos (vers l'arrière dans le temps)
	for order in (order_a, order_b):
		prev = None
		for i in order:
			rel = rel_all[str(i)]
			frame = Frame(ref_dir, i, rel)
			if prev is None:
				starts = [rest]
			else:
				starts = starts_around(place_on_ray(prev, kp, rel["R"], -bp.point(prev, kp.ring)[2]) if "R" in rel else prev, seed=i)
			knife, cost = kf.fit(rel, frame, starts, prev)
			knives[i] = knife
			info[i] = kf.measure(knife, rel, frame)
			prev = knife
	knives[26] = rest  # raccord à l'Idle : la piste finit sur le repos du rig
	info[26] = kf.measure(rest, rel_all["26"], Frame(ref_dir, 26, rel_all["26"]))
	for i in range(N_FRAMES):  # hors champ : pose voisine poussée loin du cadre
		if i not in knives:
			side = rel_all[str(i)]["off"]
			src = knives[0] if i == 1 else knives[4] if i < 16 else knives[17]
			m = src.copy()
			m[:3, 3] += OFF[side]
			knives[i] = m
			info[i] = {"off": side}
	frames, prev_dir, report = {}, None, []
	for i in range(N_FRAMES):
		rel = rel_all[str(i)]
		arm_angle = rel.get("arm", 60)
		if i == N_FRAMES - 1:
			lower, arm = fist.rest_lower, {"RightUpperArm": fist.rest_upper}
			hidden = 0.0
		else:
			lower, arm, prev_dir, hidden = arm_for(knives[i], grip_local, arm_angle, prev_dir, kp)
		knife = knives[i]
		hand = lower.copy()
		hand[:3, 3] = pf.fist_end(lower) + lower[:3, 1] * bp.HAND_SIZE / 2
		glove = knife.copy()
		glove[:3, 3] = bp.point(knife, grip_local)
		frames[f"Shoot_{i:04d}"] = {
			"Handle": bp.cf_list(knife),
			"RightLowerArm": bp.cf_list(lower),
			"RightUpperArm": bp.cf_list(arm["RightUpperArm"]),
			"RightHand": bp.cf_list(hand),
			"AideGant": bp.cf_list(glove),
		}
		inf = info[i]
		inf["arm_ref"] = arm_angle if "arm" in rel else None
		inf["arm"] = pf.screen_angle(pf.fist_end(lower), pf.fist_end(lower) + lower[:3, 1] * 0.8)
		inf["hidden"] = hidden
		report.append((i, inf))
	json.dump(frames, open(out, "w", encoding="utf-8"))
	poses = {str(i): bp.cf_list(knives[i]) for i in range(N_FRAMES)}
	json.dump({"knives": poses, "info": {str(i): inf for i, inf in report}}, open(out.replace(".json", "_poses.json"), "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	print("| image | silhouette : écart moyen / max (px sur 1280) | points dans le masque | anneau | pointe | pied | manche réf. / nous | lame cachée |")
	print("|---|---|---|---|---|---|---|---|")
	for i, inf in report:
		if "off" in inf:
			print(f"| {i} | hors champ ({inf['off']}) | | | | | | |")
			continue
		f = lambda k: f"{inf[k]:.0f}" if k in inf else "—"  # noqa: E731
		print(f"| {i} | {inf['mean']:.1f} / {inf['max']:.0f} | {inf['inside']:.0%} | {f('R')} | {f('T')} | {f('B')} | {inf['arm_ref'] if inf['arm_ref'] is not None else '—'}° / {inf['arm']:.0f}° | {inf['hidden']:.0%} |")


ARROWS = (("pointe", (255, 60, 60)), ("tranchant", (255, 200, 0)), ("anneau", (60, 220, 255)))


def directions(knife, kp, grip_local):
	"""Cette méthode permet de donner les flèches de direction du couteau en pixels : pointe (prise → pointe), tranchant
	(dos → tranchant au milieu de la lame, allongé), axe de l'anneau (normale à la lame, depuis l'anneau)."""
	g = bp.point(knife, grip_local)
	mid_s = bp.point(knife, kp.spine_mid)
	mid_e = bp.point(knife, kp.edge[len(kp.edge) // 2])
	ring = bp.point(knife, kp.ring)
	normal = knife[:3, :3] @ np.array([0.4, 0.0, 0.0])
	return {
		"pointe": (px(g), px(bp.point(knife, kp.tip))),
		"tranchant": (px(mid_s), px(mid_s + (mid_e - mid_s) * 3.0)),
		"anneau": (px(ring), px(ring + normal)),
	}


def draw_overlay(img, knife, kp, grip_local, contour=True):
	"""Cette méthode permet de dessiner sur une image 1280×720 le contour du couteau ajusté et ses flèches de direction."""
	d = ImageDraw.Draw(img)
	if contour:
		blade, ring = outline(kp)
		pts = [tuple(px(bp.point(knife, p))) for p in blade]
		d.line(pts + [pts[0]], fill=(0, 255, 120), width=2)
		rp = [tuple(px(bp.point(knife, p))) for p in ring]
		d.line(rp + [rp[0]], fill=(0, 255, 120), width=2)
	for name, col in ARROWS:
		a, b = directions(knife, kp, grip_local)[name]
		d.line([tuple(a), tuple(b)], fill=col, width=4)
		v = b - a
		n = np.linalg.norm(v)
		if n > 1:
			u = v / n
			p = np.array([-u[1], u[0]])
			d.polygon([tuple(b), tuple(b - u * 14 + p * 7), tuple(b - u * 14 - p * 7)], fill=col)
	return img


def render_frame(path):
	"""Cette méthode permet de lire une capture redressée (viewport) et de la recadrer au centre en 16:9, 1280×720."""
	im = Image.open(path).convert("RGB")
	w = round(im.height * 16 / 9)
	cx = im.width // 2
	return im.crop((cx - w // 2, 0, cx - w // 2 + w, im.height)).resize((W, H))


def compose(out_json, ref_dir, cap_dir, deliv):
	"""Cette méthode permet de produire la vidéo côte à côte avec surcouches, l'image des trajectoires et le tableau."""
	import imageio_ffmpeg

	data = json.load(open(out_json.replace(".json", "_poses.json"), encoding="utf-8"))
	kp_path = data.get("kp", None)
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	rig = json.load(open(os.environ["RIG"], encoding="utf-8"))
	rest = bp.cf_matrix(rig["parts"]["Handle"]["cf"])
	lower = bp.cf_matrix(rig["parts"]["RightLowerArm"]["cf"])
	grip_local = (np.linalg.inv(rest) @ np.append(pf.fist_end(lower), 1.0))[:3]
	rel_all = json.load(open(os.path.join(HERE, "shoot_relev.json"), encoding="utf-8"))
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 24)
	os.makedirs(deliv, exist_ok=True)
	pairs = []
	for i in range(N_FRAMES):
		knife = bp.cf_matrix(data["knives"][str(i)])
		ref = draw_overlay(Image.open(os.path.join(ref_dir, f"ref_{i:04d}.png")).convert("RGB"), knife, kp, grip_local)
		ren = draw_overlay(render_frame(os.path.join(cap_dir, f"Shoot_{i:04d}.png")), knife, kp, grip_local, contour=False)
		board = Image.new("RGB", (W * 2, H + 40), (20, 20, 22))
		board.paste(ref, (0, 40))
		board.paste(ren, (W, 40))
		d = ImageDraw.Draw(board)
		d.text((10, 6), f"réf. image {i}  ({333.03 + i / 30:.3f} s)  contour vert = notre couteau posé sur la réf.", fill=(255, 220, 60), font=font)
		d.text((W + 10, 6), f"rendu (FOV 90, 16:9, sans skin)  image {i}", fill=(120, 220, 255), font=font)
		board.save(os.path.join(deliv, f"cote_a_cote_{i:02d}.jpg"), quality=82)
		pairs.append(board.resize((1280, 380)))
	ff = imageio_ffmpeg.get_ffmpeg_exe()
	video = os.path.join(deliv, "Shoot_cote_a_cote.mp4")
	proc = subprocess.Popen([ff, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1280x380", "-r", "30", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", video], stdin=subprocess.PIPE)
	seq = list(range(N_FRAMES)) * 3 + [i for i in range(N_FRAMES) for _ in range(4)]
	for k, i in enumerate(seq):
		frame = pairs[i].copy()
		ImageDraw.Draw(frame).text((560, 350), "×1" if k < 3 * N_FRAMES else "ralenti ×4", fill=(255, 255, 255), font=font)
		proc.stdin.write(frame.tobytes())
	proc.stdin.close()
	proc.wait()
	plate = Image.open(os.path.join(ref_dir, "plate.png")).convert("RGB")
	d = ImageDraw.Draw(plate)
	for key, pt, col_ref, col_us in (("T", kp.tip, (255, 40, 40), (255, 170, 170)), ("R", kp.ring, (0, 160, 0), (140, 255, 140))):
		ref_pts = [(i, np.array(rel_all[str(i)][key]) * [W, H]) for i in range(N_FRAMES) if key in rel_all[str(i)]]
		us_pts = [(i, px(bp.point(bp.cf_matrix(data["knives"][str(i)]), pt))) for i in range(N_FRAMES)]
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
					if 0 <= p[0] <= W and 0 <= p[1] <= H:
						d.ellipse([p[0] - 5, p[1] - 5, p[0] + 5, p[1] + 5], outline=col, width=2)
						d.text((p[0] + 6, p[1] - 18), str(i), fill=col, font=ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 14))
	d.text((10, 10), "pointe : rouge épais = réf., rose fin = nous ; anneau : vert épais = réf., vert clair fin = nous ; numéros = images", fill=(0, 0, 0), font=font)
	plate.save(os.path.join(deliv, "trajectoires_Shoot.png"))
	print("ok", video)


if __name__ == "__main__":
	if sys.argv[1] == "fit":
		fit(*sys.argv[2:6])
	else:
		compose(*sys.argv[2:6])
