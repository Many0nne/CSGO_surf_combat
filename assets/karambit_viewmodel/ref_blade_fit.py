# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Orientation 3D du couteau de la réf. par ajustement de la silhouette de la lame (#695, reprise R1b).

  uv run assets/karambit_viewmodel/ref_blade_fit.py fit <knife_tris.npz> <dossier sortie> <image:boîte> ...
     image = numéro d'image de l'Inspect (début 321,8633 s), boîte = x0,y0,x1,y1 de la zone de la lame (1280×720)
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)

La lame claire de la réf. se détoure sur l'eau (acier neutre ou chaud, peu saturé ; l'eau reste bleutée) et sur le gant
sombre. On cherche la pose du couteau (3 rotations, 3 positions, repère caméra, FOV 90°) qui projette les sommets de notre
lame (maillage `Blade`) dans la lame relevée ou derrière le gant, et dont la projection couvre toute la lame relevée.
Plusieurs départs : la pose actuelle et ses retournements de 180° autour des trois axes du couteau (plat vu de l'autre
côté, pointe vers l'arrière), plus des rotations autour de l'axe de visée. Les solutions distinctes sont toutes gardées.
"""

import importlib.util
import io
import json
import math
import os
import subprocess
import sys

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.optimize import least_squares
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
VIDEO = os.path.join(HERE, "..", "..", "..", "..", "references", "anim", "csgo-couteaux-toutes-animations.mp4")
INSPECT_START = 321.8633
STARTS = {"Inspect": INSPECT_START, "Shoot": 333.03, "Shoot2": 334.23, "Stab": 335.4967, "Equip": 331.8667}  # image 0 de chaque piste
W, H = 1280, 720
HANDLE_AXIS = np.array([[0.0, 0.0, z] for z in np.linspace(-0.55, 0.5, 9)])  # axe du manche (repère de la Handle), garde → anneau


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


gv = _load("grip_variants")
ea, pf, bp = gv.ea, gv.pf, gv.bp


def ref_image(frame, track="Inspect"):
	"""Cette méthode permet d'extraire l'image `frame` d'une piste de la réf. (début dans STARTS), en 1280×720."""
	video = os.environ.get("REF_VIDEO", os.path.abspath(VIDEO))
	cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-v", "error", "-ss", f"{STARTS[track] + frame / 30:.4f}", "-i", video, "-frames:v", "1"]
	cmd += ["-vf", f"scale={W}:{H}:flags=lanczos", "-f", "image2pipe", "-c:v", "png", "-"]
	return Image.open(io.BytesIO(subprocess.run(cmd, capture_output=True, check=True).stdout)).convert("RGB")


def segment(img, box, mode="claire"):
	"""Cette méthode permet de détourer la lame (masque) et le gant sombre dans la boîte donnée ; renvoie aussi la zone
	ignorée (rivage peu saturé au-dessus de la lame, impossible à séparer d'elle). `mode` : « claire » (acier éclairé
	sur l'eau, Inspect) ou « sombre » (lame à contre-jour sur le ciel et le sable, attaques : la boîte ne doit contenir
	que la lame, le gant voisin étant aussi sombre)."""
	a = np.asarray(img).astype(int)
	mx, mn = a.max(axis=2), a.min(axis=2)
	sat = mx - mn
	yy, xx = np.mgrid[0:H, 0:W]
	roi = (xx >= box[0]) & (xx < box[2]) & (yy >= box[1]) & (yy < box[3])
	if mode == "sombre":
		dark = (mx < 120) & (sat < 60)
		blade = ndi.binary_opening(roi & dark, iterations=1)
		lab, n = ndi.label(blade)
		if n:
			sizes = ndi.sum(blade, lab, range(1, n + 1))
			blade = lab == (1 + int(np.argmax(sizes)))
		blade = ndi.binary_fill_holes(ndi.binary_closing(blade, iterations=3)) & roi  # reflets clairs de l'arête
		return blade, dark, np.zeros_like(blade)
	band = roi & (yy < 474) & (xx < 785)
	roi &= ~band
	warm = (a[:, :, 2] - a[:, :, 0]) < 12  # acier neutre ou chaud ; l'eau près de l'horizon, pâle, reste bleutée
	blade = roi & (sat < 45) & (mx > 78) & warm
	blade = ndi.binary_opening(blade, iterations=1)
	lab, n = ndi.label(blade)
	if n:
		sizes = ndi.sum(blade, lab, range(1, n + 1))
		blade = lab == (1 + int(np.argmax(sizes)))
	grey = roi & (sat < 40) & (mx > 40) & warm  # stries sombres de l'acier, enfermées par la lame claire
	blade = (ndi.binary_closing(blade, iterations=5) & grey) | blade
	blade = ndi.binary_fill_holes(blade)
	dark = (mx < 75) & (sat < 40)
	return blade, dark, band


class Fitter:
	"""Cette classe permet d'ajuster la pose du couteau sur la lame détourée d'une image de la réf."""

	def __init__(self, tris, kp_path, blade, dark, band, ring=None):
		"""Cette méthode permet de préparer les points du modèle et les cartes de distance de l'image ; `ring` : centre de
		l'anneau relevé (px), visible en haut du poing."""
		self.tris = tris
		self.ring_ref = None if ring is None else np.array(ring, dtype=float)
		self.dt_glove = ndi.distance_transform_edt(~ndi.binary_dilation(dark, iterations=3))
		v = tris["Blade"].reshape(-1, 3)
		self.pts = np.unique(np.round(v, 4), axis=0)
		self.kp = pf.Knife(kp_path)
		self.g = gv.Grip(kp_path)
		self.blade = blade
		allowed = ndi.binary_dilation(blade | dark | band, iterations=2)
		self.dt_out = ndi.distance_transform_edt(~allowed)
		ys, xs = np.nonzero(blade)
		rng = np.random.default_rng(0)
		pick = rng.choice(len(xs), size=min(900, len(xs)), replace=False)
		self.ref_px = np.c_[xs[pick], ys[pick]].astype(float)
		self.centroid = np.array([xs.mean(), ys.mean()])

	@staticmethod
	def pose(x):
		"""Cette méthode permet de construire la matrice du couteau (repère caméra) depuis rotation (vecteur) et position."""
		return bp.frame(Rotation.from_rotvec(x[:3]).as_matrix(), x[3:])

	def projected(self, m, pts=None):
		"""Cette méthode permet de projeter des points du couteau en pixels (profondeur bornée devant la caméra)."""
		p = (m[:3, :3] @ (self.pts if pts is None else pts).T).T + m[:3, 3]
		d = np.maximum(-p[:, 2], 0.2)
		return np.c_[(0.5 + p[:, 0] / d / (2 * 16 / 9)) * W, (0.5 - p[:, 1] / d / 2) * H]

	def residuals(self, x):
		"""Cette méthode permet de calculer les écarts : sommets de la lame hors de la lame relevée (ou du gant), puis
		pixels de la lame relevée loin de tout sommet projeté."""
		m = self.pose(x)
		q = self.projected(m)
		inside = ndi.map_coordinates(self.dt_out, [np.clip(q[:, 1], 0, H - 1), np.clip(q[:, 0], 0, W - 1)], order=1)
		cover, _ = cKDTree(q).query(self.ref_px)
		extra = []
		if self.ring_ref is not None:
			# anneau à sa place en haut du poing (≈ 0,2 par px : 20 px d'écart pèsent comme 4 px de silhouette en moyenne)
			extra.extend((self.projected(m, self.kp.ring[None])[0] - self.ring_ref) * 0.2)
			# tout l'axe du manche dans le gant (le poing le cache entièrement), pas seulement son centre : sur les attaques,
			# des silhouettes de lame justes faisaient sortir le manche du poing
			c = self.projected(m, HANDLE_AXIS)
			d = ndi.map_coordinates(self.dt_glove, [np.clip(c[:, 1], 0, H - 1), np.clip(c[:, 0], 0, W - 1)], order=1)
			extra.extend(d * 0.3 / math.sqrt(len(d)) * 3)
		depth = -m[2, 3]
		extra.append(max(0.0, 1.2 - depth) * 20 + max(0.0, depth - 5.0) * 20)  # manche devant la caméra, à portée de bras
		return np.r_[inside / math.sqrt(len(q)), cover / math.sqrt(len(self.ref_px)), extra]

	def fit(self, m0):
		"""Cette méthode permet d'ajuster depuis une pose de départ (recalée d'abord sur le centre de la lame relevée)."""
		x0 = np.r_[Rotation.from_matrix(m0[:3, :3]).as_rotvec(), m0[:3, 3]]
		c = self.projected(m0, ((self.kp.tip + self.g.blade_root) / 2)[None])[0]
		depth = -m0[2, 3]
		shift = bp.ray(self.centroid / [W, H]) * depth - bp.ray(c / [W, H]) * depth
		x0[3:] += shift
		sol = least_squares(self.residuals, x0, loss="soft_l1", f_scale=2.0, x_scale=np.r_[0.3, 0.3, 0.3, 0.1, 0.1, 0.1], max_nfev=400)
		return self.pose(sol.x), float(sol.cost)

	def silhouette(self, m, part="Blade"):
		"""Cette méthode permet de rasteriser la silhouette d'une pièce du couteau (masque 1280×720)."""
		im = Image.new("L", (W, H), 0)
		dr = ImageDraw.Draw(im)
		t = self.tris[part]
		q = self.projected(m, t.reshape(-1, 3)).reshape(-1, 3, 2)
		for tri in q:
			dr.polygon([tuple(p) for p in tri], fill=255)
		return np.asarray(im) > 0

	def contour_error(self, m, dark):
		"""Cette méthode permet de mesurer l'écart de contour (px) entre notre lame visible (moins ce que cache le gant) et
		la lame relevée : moyenne et 90e centile des distances, dans les deux sens, hors bords touchant le gant."""
		near_glove = ndi.binary_dilation(dark & ~self.blade, iterations=4)  # le gant seul (la lame sombre est aussi « dark »)
		ours = self.silhouette(m) & ~ndi.binary_erosion(dark & ~self.blade, iterations=1)
		ce = ours & ~ndi.binary_erosion(ours) & ~near_glove
		re = self.blade & ~ndi.binary_erosion(self.blade) & ~near_glove
		d1 = ndi.distance_transform_edt(~re)[ce]
		d2 = ndi.distance_transform_edt(~ce)[re]
		both = np.r_[d1, d2]
		return round(float(both.mean()), 1), round(float(np.percentile(both, 90)), 1)


def describe(m, g):
	"""Cette méthode permet de décrire une pose : plat, inclinaison de la lame vers la caméra, direction de la pointe
	(angle à l'écran, 0 = droite, 90 = bas) et du tranchant (vecteur caméra : x droite, y haut, z vers la caméra)."""
	root, tip = bp.point(m, g.blade_root), bp.point(m, g.kp.tip)
	pr, pt = bp.project(root) * [W, H], bp.project(tip) * [W, H]
	spine, edge = bp.point(m, g.kp.spine_mid), bp.point(m, g.kp.edge[len(g.kp.edge) // 2])
	ev = bp.unit(edge - spine)
	return {
		"plat": round(gv.face(m, g), 3),
		"inclinaison_deg": round(gv.blade_toward_camera(m, g), 1),
		"pointe_angle_ecran_deg": round(math.degrees(math.atan2(pt[1] - pr[1], pt[0] - pr[0])), 1),
		"tranchant_dir": [round(float(v), 2) for v in ev],
		"normale_plat": [round(float(v), 2) for v in m[:3, :3] @ g.kp.axis],
		"lame_ecran": round(float(np.linalg.norm(pt - pr) / W), 4),
		"profondeur_manche": round(float(-m[2, 3]), 3),
		"anneau_px": [round(float(v), 1) for v in bp.project(bp.point(m, g.kp.ring)) * [W, H]],
		"pointe_px": [round(float(v), 1) for v in pt],
	}


def starts(m):
	"""Cette méthode permet de donner les poses de départ : la pose donnée, ses retournements de 180° autour des axes du
	couteau, et des rotations de ±35° autour de l'axe de visée."""
	out = []
	for ax in (None, [1, 0, 0], [0, 1, 0], [0, 0, 1]):
		r = np.eye(3) if ax is None else Rotation.from_rotvec(np.array(ax) * math.pi).as_matrix()
		for roll in (0, 35, -35):
			v = Rotation.from_rotvec(np.array([0, 0, 1.0]) * math.radians(roll)).as_matrix()
			mm = m.copy()
			mm[:3, :3] = v @ m[:3, :3] @ r
			out.append((("base" if ax is None else "retourné " + "XYZ"[int(np.argmax(ax))]) + (f" {roll:+d}°" if roll else ""), mm))
	return out


def fit_frames(tris_path, out_dir, specs):
	"""Cette méthode permet d'ajuster chaque image demandée depuis tous les départs, de garder les solutions distinctes et
	d'écrire poses, mesures et masques."""
	os.makedirs(out_dir, exist_ok=True)
	tris = {k: v for k, v in np.load(tris_path).items()}
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	result = {}
	for spec in specs:
		head, box, ring, mode = (spec.split(":") + [None, None])[:4]
		track, frame = head.split("@") if "@" in head else ("Inspect", head)
		frame, box = int(frame), [int(v) for v in box.split(",")]
		ring = None if not ring else [float(v) for v in ring.split(",")]
		img = ref_image(frame, track)
		img.save(os.path.join(out_dir, f"ref_{frame}.png"))
		blade, dark, band = segment(img, box, mode or "claire")
		np.save(os.path.join(out_dir, f"ref_{frame}_lame.npy"), blade)
		np.save(os.path.join(out_dir, f"ref_{frame}_gant.npy"), dark)
		f = Fitter(tris, os.environ["KNIFE_POINTS"], blade, dark, band, ring)
		cur, _ = gv.played(rig, track, frame)
		sols = []
		for name, m0 in starts(cur):
			m, cost = f.fit(m0)
			sols.append((cost, name, m))
		sols.sort(key=lambda s: s[0])
		kept = []
		for cost, name, m in sols:
			if all(Rotation.from_matrix(m[:3, :3] @ k[2][:3, :3].T).magnitude() > math.radians(10) for k in kept):
				kept.append((cost, name, m))
		entry = {"anneau_ref": ring, "actuel": dict(describe(cur, f.g), contour_px=f.contour_error(cur, dark), cf=bp.cf_list(cur)), "solutions": []}
		for cost, name, m in kept[:4]:
			entry["solutions"].append(dict(describe(m, f.g), cout=round(cost, 3), depart=name, contour_px=f.contour_error(m, dark), cf=bp.cf_list(m)))
		result[str(frame)] = entry
		print(frame, json.dumps({k: v for k, v in entry["actuel"].items() if k != "cf"}, ensure_ascii=False))
		for s in entry["solutions"]:
			print("   ", json.dumps({k: v for k, v in s.items() if k != "cf"}, ensure_ascii=False))
	json.dump(result, open(os.path.join(out_dir, "ref_fit.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)


CROP = (520, 190, 1010, 670)  # zone du couteau dans l'image 1280×720, agrandie ×2 sur la planche
FONT = None


def overlay(img, f, m, color, title, crop=CROP):
	"""Cette méthode permet de tracer sur la réf. agrandie le contour de notre couteau dans une pose : lame en trait
	plein, manche et anneau en trait fin, et le contour de la lame relevée en vert."""
	global FONT
	FONT = FONT or ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
	z = 2
	x0, y0, x1, y1 = crop
	base = img.crop(crop).resize(((x1 - x0) * z, (y1 - y0) * z), Image.LANCZOS).convert("RGB")
	base = Image.blend(base, Image.new("RGB", base.size, (255, 255, 255)), 0.25)
	px = np.asarray(base).copy()

	def paint(mask, rgb, width):
		"""Cette méthode permet de peindre le contour d'un masque 1280×720 sur la vignette agrandie."""
		edge = mask & ~ndi.binary_erosion(mask)
		edge = edge[y0:y1, x0:x1].repeat(z, 0).repeat(z, 1)
		if width:  # iterations=0 dilaterait jusqu'à remplir l'image
			edge = ndi.binary_dilation(edge, iterations=width)
		px[edge] = rgb

	paint(f.blade, (0, 200, 0), 1)
	paint(f.silhouette(m, "Handle") | f.silhouette(m, "Frame"), tuple(int(c * 0.6) for c in color), 0)
	paint(f.silhouette(m, "Blade"), color, 1)
	out = Image.fromarray(px)
	dr = ImageDraw.Draw(out)
	if f.ring_ref is not None:
		rx, ry = (f.ring_ref - [x0, y0]) * z
		dr.ellipse((rx - 7, ry - 7, rx + 7, ry + 7), outline=(0, 200, 0), width=3)
	q = (f.projected(m, f.kp.ring[None])[0] - [x0, y0]) * z
	dr.ellipse((q[0] - 7, q[1] - 7, q[0] + 7, q[1] + 7), outline=color, width=3)
	tw = dr.textlength(title, font=FONT)
	dr.rectangle((0, 0, tw + 12, 30), fill=(30, 30, 30))
	dr.text((6, 3), title, fill="white", font=FONT)
	return out


def board(tris_path, out_dir, fit_json, out_path, picks):
	"""Cette méthode permet de composer ref_analyse.jpg : par image, la réf. avec le contour de la lame ajustée, puis avec
	celui de la pose actuelle (et d'une seconde solution si elle est demandée, `image/numéro`)."""
	tris = {k: v for k, v in np.load(tris_path).items()}
	res = json.load(open(fit_json, encoding="utf-8"))
	rows = []
	for pick in picks:
		frame, *sol_ids = pick.split("/")
		e = res[frame]
		img = Image.open(os.path.join(out_dir, f"ref_{frame}.png")).convert("RGB")
		blade = np.load(os.path.join(out_dir, f"ref_{frame}_lame.npy"))
		dark = np.load(os.path.join(out_dir, f"ref_{frame}_gant.npy"))
		f = Fitter(tris, os.environ["KNIFE_POINTS"], blade, dark, np.zeros_like(blade), e.get("anneau_ref"))
		ys, xs = np.nonzero(blade)
		cx = int(min(max(xs.mean(), 245), W - 245))
		cy = int(min(max(ys.mean() + 60, 240), H - 240))
		crop = (cx - 245, cy - 240, cx + 245, cy + 240)  # vignette centrée sur la lame relevée
		tiles = []
		fitted = [j for j, s in enumerate(e["solutions"]) if not str(s.get("depart", "")).startswith("A retenue")]
		for i in [int(s) for s in sol_ids] or [0]:
			s = e["solutions"][i]
			if str(s.get("depart", "")).startswith("A retenue"):
				label, color = "tenue A retenue", (230, 120, 0)
			elif fitted and i == fitted[0]:
				label, color = "ajustement optimal", (220, 30, 30)
			else:
				label, color = "seconde solution (miroir)", (160, 0, 160)
			tiles.append(overlay(img, f, bp.cf_matrix(s["cf"]), color, f"{frame} sol. {i + 1} : plat {s['plat']:.2f}, incl. {s['inclinaison_deg']:+.0f}°, contour {s['contour_px'][0]:.0f} px", crop))
		a = e["actuel"]
		tiles.append(overlay(img, f, bp.cf_matrix(a["cf"]), (40, 60, 230), f"{frame} publiée : plat {a['plat']:.2f}, incl. {a['inclinaison_deg']:+.0f}°, contour {a['contour_px'][0]:.0f} px", crop))
		rows.append(tiles)
	tw, th = rows[0][0].size
	cols = max(len(r) for r in rows)
	sheet = Image.new("RGB", (cols * (tw + 8), len(rows) * (th + 8)), (20, 20, 20))
	for r, tiles in enumerate(rows):
		for c, t in enumerate(tiles):
			sheet.paste(t, (c * (tw + 8), r * (th + 8)))
	sheet.save(out_path, quality=90)
	print(out_path, sheet.size)


def fit_sequence(tris_path, fit_dir, track, frames):
	"""Cette méthode permet d'ajuster ensemble plusieurs images consécutives d'une piste (déjà détourées par `fit`) :
	une orientation qui tourne à vitesse angulaire constante (rotation au milieu + vitesse) et une position par image,
	pour écarter les solutions qui se retournent d'une image à l'autre. Départs : chaque solution de l'image du milieu.
	Écrit seq_fit.json (poses par image, mesures) dans `fit_dir`."""
	tris = {k: v for k, v in np.load(tris_path).items()}
	res = json.load(open(os.path.join(fit_dir, "ref_fit.json"), encoding="utf-8"))
	frames = [int(f) for f in frames]
	mid = frames[len(frames) // 2]
	fitters = {}
	for f in frames:
		e = res[str(f)]
		blade = np.load(os.path.join(fit_dir, f"ref_{f}_lame.npy"))
		dark = np.load(os.path.join(fit_dir, f"ref_{f}_gant.npy"))
		fitters[f] = (Fitter(tris, os.environ["KNIFE_POINTS"], blade, dark, np.zeros_like(blade), e.get("anneau_ref")), dark)

	def poses(x):
		"""Cette méthode permet de construire les poses des images depuis les paramètres de la séquence."""
		r0, w = Rotation.from_rotvec(x[:3]), x[3:6]
		out = {}
		for i, f in enumerate(frames):
			r = Rotation.from_rotvec(w * (f - mid)) * r0
			out[f] = bp.frame(r.as_matrix(), x[6 + 3 * i : 9 + 3 * i])
		return out

	def residuals(x):
		"""Cette méthode permet de cumuler les écarts de toutes les images de la séquence."""
		ps = poses(x)
		return np.concatenate([fitters[f][0].residuals(np.r_[Rotation.from_matrix(ps[f][:3, :3]).as_rotvec(), ps[f][:3, 3]]) for f in frames])

	results = []
	for s0 in res[str(mid)]["solutions"]:
		m0 = bp.cf_matrix(s0["cf"])
		x0 = [*Rotation.from_matrix(m0[:3, :3]).as_rotvec(), 0.0, 0.0, 0.0]
		for f in frames:
			best = min(res[str(f)]["solutions"], key=lambda s: Rotation.from_matrix(bp.cf_matrix(s["cf"])[:3, :3] @ m0[:3, :3].T).magnitude())
			x0.extend(bp.cf_matrix(best["cf"])[:3, 3])
		sol = least_squares(residuals, np.array(x0), loss="soft_l1", f_scale=2.0, max_nfev=300)
		ps = poses(sol.x)
		per = {}
		for f in frames:
			fit, dark = fitters[f]
			per[str(f)] = dict(describe(ps[f], fit.g), contour_px=fit.contour_error(ps[f], dark), cf=bp.cf_list(ps[f]))
		speed = round(math.degrees(np.linalg.norm(sol.x[3:6])), 1)
		results.append({"depart": s0.get("depart"), "cout": round(float(sol.cost), 3), "rotation_deg_par_image": speed, "images": per})
	results.sort(key=lambda r: r["cout"])
	json.dump(results, open(os.path.join(fit_dir, "seq_fit.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
	for r in results:
		print(r["cout"], r["depart"], r["rotation_deg_par_image"], "°/image", [(f, v["plat"], v["inclinaison_deg"], v["contour_px"][0], v["tranchant_dir"]) for f, v in r["images"].items()])


if __name__ == "__main__":
	if sys.argv[1] == "fit":
		fit_frames(sys.argv[2], sys.argv[3], sys.argv[4:])
	elif sys.argv[1] == "seq":
		fit_sequence(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
	elif sys.argv[1] == "board":
		board(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6:])
