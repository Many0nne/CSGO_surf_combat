# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow"]
# ///
"""Main gantée du karambit (#695, M1) : pièces de la main dans le repère caméra, et aperçu au FOV du jeu.

  uv run assets/karambit_viewmodel/hand_rig.py preview <hand.json> <variante> <poses.json> <image> <sortie.png> [mcp pip spin]
    (poses.json : `<Piste>_poses.json` de chain_fit.py ; image : numéro d'image ; RIG et KNIFE_POINTS en variables
    d'environnement, comme chain_fit.py)
  uv run assets/karambit_viewmodel/hand_rig.py shots <hand.json> <variante> <sortie.json> nom=<poses.json>@<image>[@mcp@pip@spin] ...
  uv run assets/karambit_viewmodel/hand_rig.py studio <frames.json> <shots.json> ...   (pour hand_render.luau)

Chaîne : avant-bras → poignet → main → couteau. La main tient le couteau dans la prise du repos (son repère est celui du
couteau, poing fermé) ; l'index a deux flexions (base, milieu), autour de l'axe du manche (Z du couteau) : 0 = doigt
tendu vers l'avant (-Y), 90° à la base = doigt replié vers le bas (+X), qui traverse l'anneau. Le couteau suit la
première phalange (l'anneau est enfilé dessus) et peut tourner autour d'elle (`spin`, axe de l'anneau).
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("poses_fist", os.path.join(HERE, "poses_fist.py"))
pf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pf)
bp = pf.bp

W, H = 1280, 720
SKIN = (204, 142, 105)  # couleur des bras fins (CharacterConfig.SKIN_COLOR)
KNIFE_RGB = (40, 40, 46)


def rot_z(deg):
	"""Cette méthode permet de donner la matrice 4×4 d'une rotation de `deg` degrés autour de Z (axe du manche)."""
	m = np.eye(4)
	m[:3, :3] = Rotation.from_euler("z", deg, degrees=True).as_matrix()
	return m


def trans(v):
	"""Cette méthode permet de donner la matrice 4×4 d'une translation."""
	m = np.eye(4)
	m[:3, 3] = v
	return m


class Hand:
	"""Cette classe permet de placer les pièces de la main (repère caméra) depuis le repère de la main et les flexions."""

	def __init__(self, hand_json, variant, kp):
		"""Cette méthode permet de lire les triangles d'une variante et les articulations de l'index."""
		data = json.load(open(hand_json, encoding="utf-8"))
		self.tris = {k: np.array(v, dtype=float) for k, v in data["variants"][variant].items()}
		j = data["joints"]
		self.mcp = np.array(j["index_mcp"])
		self.base_len = j["index_base_len"]
		self.fist_mcp, self.fist_pip = j["fist_mcp"], j["fist_pip"]
		self.kp = kp

	def pieces(self, hand, mcp=None, pip=None):
		"""Cette méthode permet de donner le repère de chaque pièce : `Main` = repère de la main, phalanges de l'index
		depuis leurs articulations (poing fermé par défaut)."""
		mcp = self.fist_mcp if mcp is None else mcp
		pip = self.fist_pip if pip is None else pip
		base = hand @ trans(self.mcp) @ rot_z(mcp)
		tip = base @ trans([0.0, -self.base_len, 0.0]) @ rot_z(pip)
		return {"Main": hand, "IndexBase": base, "IndexBout": tip}

	def knife(self, hand, mcp=None, spin=0.0):
		"""Cette méthode permet de donner le couteau porté par la première phalange : prise du repos quand l'index est
		replié (90°), entraîné par sa flexion, et tourné de `spin` degrés autour de l'axe de l'anneau."""
		mcp = self.fist_mcp if mcp is None else mcp
		carry = trans(self.mcp) @ rot_z(mcp - self.fist_mcp) @ trans(-self.mcp)
		return hand @ carry @ pf.spin_about_ring(self.kp, spin)


def shade(n, rgb):
	"""Cette méthode permet d'éclairer une face (normale repère caméra) : ambiance plus lumière venant d'en haut à gauche."""
	light = np.array([-0.4, 0.7, 0.6])
	light /= np.linalg.norm(light)
	k = 0.45 + 0.55 * max(0.0, float(n @ light))
	return tuple(int(min(255, c * k)) for c in rgb)


def box_faces(m, half):
	"""Cette méthode permet de donner les six faces (quads, repère caméra) d'une boîte."""
	c = [bp.point(m, np.array([sx * half[0], sy * half[1], sz * half[2]])) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
	quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
	return [[c[i] for i in q] for q in quads]


def preview(hand, pieces, knife, lower, path, mcp_seen=True):
	"""Cette méthode permet de dessiner une pose au FOV du jeu (1280×720) : avant-bras (boîte), main (triangles),
	couteau (contour plein), triés du plus loin au plus proche ; faces coupées au plan proche ignorées."""
	from PIL import Image, ImageDraw

	faces = []
	n_cut = 24  # avant-bras découpé en tranches : le tri par profondeur des grandes faces était faux
	step = pf.LOWER_PIECE / n_cut
	for k in range(n_cut):
		m = lower @ trans([0.0, -pf.LOWER_PIECE / 2 + step * (k + 0.5), 0.0])
		quads = box_faces(m, (bp.ARM_WIDTH / 2, step / 2, bp.ARM_WIDTH / 2))
		for q in [quads[i] for i in (0, 1, 4, 5)] + ([quads[2]] if k == 0 else []):  # côtés, et le bout (-Y) de la première tranche
			faces.append((q, (170, 120, 92)))
	for name, m in pieces.items():
		for t in hand.tris[name]:
			faces.append(([bp.point(m, v) for v in t], SKIN))
	kp = hand.kp
	blade = [bp.point(knife, p) for p in list(kp.spine) + list(reversed(kp.edge))]
	faces.append((blade, KNIFE_RGB))
	r = 0.136 * pf.SCALE * 1.45
	ring = [bp.point(knife, kp.ring + np.array([0.0, math.sin(a) * r, math.cos(a) * r])) for a in np.linspace(0, 2 * math.pi, 20, endpoint=False)]
	handle = [bp.point(knife, p) for p in (kp.ring + [0, 0.08, -0.1], kp.ring + [0, -0.12, -0.1], kp.base + [0, -0.06, 0], kp.base + [0, 0.1, 0])]
	faces.append((handle, (60, 60, 66)))
	faces.append((ring, (70, 70, 78)))
	img = Image.new("RGB", (W, H), (205, 205, 208))
	d = ImageDraw.Draw(img)
	drawn = []
	for pts, rgb in faces:
		arr = np.array(pts)
		if (arr[:, 2] > -0.3).any():
			continue
		n = np.cross(arr[1] - arr[0], arr[2] - arr[0])
		if np.linalg.norm(n) < 1e-12:
			n = np.array([0.0, 0.0, 1.0])
		n = n / np.linalg.norm(n)
		if rgb in (SKIN, (170, 120, 92)) and n @ (-arr.mean(axis=0)) < 0:  # face tournée vers l'arrière
			continue
		col = shade(n if n @ (-arr.mean(axis=0)) > 0 else -n, rgb)
		drawn.append((float(np.linalg.norm(arr.mean(axis=0))), [tuple(bp.project(p) * [W, H]) for p in arr], col))
	for _, poly, col in sorted(drawn, key=lambda f: -f[0]):
		d.polygon(poly, fill=col)
	img.save(path)
	return img


def shot_parts(hand, knife0, lower, mcp=None, pip=None, spin=0.0):
	"""Cette méthode permet de donner les pièces d'une vue (12 composantes, repère caméra) : couteau, avant-bras et main,
	la main tenant le couteau de la pose `knife0` (prise du repos, poing fermé)."""
	parts = {k: bp.cf_list(v) for k, v in hand.pieces(knife0, mcp, pip).items()}
	parts["Knife"] = bp.cf_list(hand.knife(knife0, mcp, spin))
	parts["RightLowerArm"] = parts["Manchette"] = bp.cf_list(lower)
	end, d = pf.fist_end(lower), lower[:3, 1]  # bras dans l'axe de l'avant-bras, comme chain_fit.Chain.parts
	upper = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)["RightUpperArm"].copy()
	upper[:3, :3] = lower[:3, :3]
	parts["RightUpperArm"] = bp.cf_list(upper)
	return parts


def studio_frames(shots_paths, out):
	"""Cette méthode permet d'écrire le JSON servi à hand_render.luau : maillages de la main par variante (triangles
	recentrés sur leur boîte, Studio centre une MeshPart sur la sienne) et, par vue, les CFrames des pièces (avant-bras
	raccourci de la coupe, pièces de la main décalées du centre de leur boîte)."""
	res = {}
	for path in shots_paths:
		spec = json.load(open(path, encoding="utf-8"))
		data = json.load(open(spec["hand"], encoding="utf-8"))
		v = spec["variant"]
		cut = data.get("forearm_cut", 0.0)
		centers = {}
		if f"__mesh_{v}" not in res:
			meshes = {}
			for name, tris in data["variants"][v].items():
				t = np.array(tris, dtype=float)
				lo, hi = t.reshape(-1, 3).min(0), t.reshape(-1, 3).max(0)
				c = (lo + hi) / 2
				meshes[name] = {"v": (t - c).round(5).reshape(-1).tolist(), "c": c.tolist()}
			res[f"__mesh_{v}"] = meshes
		centers = {k: np.array(m["c"]) for k, m in res[f"__mesh_{v}"].items()}
		for shot in spec["shots"]:
			frame = {"__v": v}
			for name, cf in shot["parts"].items():
				m = bp.cf_matrix(cf)
				if name == "Knife":
					frame["Handle"] = cf
				elif name in ("RightLowerArm", "RightLowerArmFull"):
					c = cut if name == "RightLowerArm" else 0.0
					frame["RightLowerArm"] = bp.cf_list(m @ trans([0.0, c / 2, 0.0]))
					frame["__cut"] = c
				elif name in centers:
					frame[name] = bp.cf_list(m @ trans(centers[name]))
				else:
					frame[name] = cf
			if "view" in shot:
				frame["__view"] = shot["view"]
			res[shot["name"]] = frame
	json.dump(res, open(out, "w", encoding="utf-8"))
	print(out, len([k for k in res if not k.startswith("__")]))


def shots(hand_json, variant, out, specs):
	"""Cette méthode permet d'écrire les vues à rendre (hand_preview.py ou Studio) : chaque spec vaut
	`nom=<poses.json>@<image>[@mcp@pip@spin]`."""
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	hand = Hand(hand_json, variant, kp)
	res = []
	for spec in specs:
		name, rest = spec.split("=", 1)
		bits = rest.split("@")
		data = json.load(open(bits[0], encoding="utf-8"))
		extra = [float(v) for v in bits[2:]]
		mcp, pip, spin = (extra + [None, None, 0.0][len(extra) :]) if extra else (None, None, 0.0)
		parts = shot_parts(hand, bp.cf_matrix(data["knives"][bits[1]]), bp.cf_matrix(data["lowers"][bits[1]]), mcp, pip, spin)
		if name.endswith("_sansmain"):  # état livré en S2 : avant-bras entier, sans main
			parts = {"Knife": parts["Knife"], "RightLowerArmFull": parts["RightLowerArm"]}
		res.append({"name": name, "parts": parts})
	json.dump({"hand": hand_json, "variant": variant, "shots": res}, open(out, "w", encoding="utf-8"))
	print(out, len(res))


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "shots":
		shots(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
	elif cmd == "studio":
		studio_frames(sys.argv[3:], sys.argv[2])
	elif cmd == "preview":
		hand_json, variant, poses_json, idx, out = sys.argv[2:7]
		extra = [float(v) for v in sys.argv[7:10]]
		kp = pf.Knife(os.environ["KNIFE_POINTS"])
		hand = Hand(hand_json, variant, kp)
		data = json.load(open(poses_json, encoding="utf-8"))
		knife0 = bp.cf_matrix(data["knives"][idx])
		lower = bp.cf_matrix(data["lowers"][idx])
		mcp, pip, spin = (extra + [None, None, 0.0][len(extra) :]) if extra else (None, None, 0.0)
		pieces = hand.pieces(knife0, mcp, pip)
		preview(hand, pieces, hand.knife(knife0, mcp, spin), lower, out)
		print(out)
