# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Pistes du karambit avec la main gantée (#695, S3) : chaîne rigide, tours du couteau autour de l'index, courbes
continues, ajustement global.

  uv run assets/karambit_viewmodel/hand_fit.py fit <Piste> <hand.json> <sortie_poses.json> [signe du tour : 1|-1]
  uv run assets/karambit_viewmodel/hand_fit.py refresh <Piste> <hand.json> <poses ajustées> <sortie_poses.json>
    (poses et mesures recalculées avec les relevés actuels, sans réajuster : articulations de la main changées)
  uv run assets/karambit_viewmodel/hand_fit.py shots <Piste> <hand.json> <poses.json> <couleur> <shots.json>
  uv run assets/karambit_viewmodel/hand_fit.py report <Piste> <poses.json> <livrables>
  uv run assets/karambit_viewmodel/hand_fit.py compose <Piste> <poses.json> <dossier_ref> <captures_redressées> <livrables>
  (RIG et KNIFE_POINTS en variables d'environnement, comme chain_fit.py)

Relevés : chain/<Piste>.json (images de la réf. à 30 i/s ; `entry` images inventées avant la première). Une pose =
les 8 scalaires de chain_fit.Chain (le repère de la main est celui du couteau tenu dans la prise du repos), plus les
articulations de la main (`joints` : flexions de l'index, pouce, doigts, sur un calendrier fixé par les relevés, en
courbes continues) et le tour du couteau autour de l'index (`spin` : 360° × tours, monotone entre les bornes du tour,
plus un petit écart libre ramené à 0 quand la main se referme). Cibles : bout de l'index, anneau, pointe, pouce, centre
du poing (G), angle de la manche, face visible de la lame ; régularité (accélérations), limites du poignet, repos à la
fin. L'anneau est sur l'axe de l'index par construction (hand_rig.Hand.knife) : l'écart est mesuré, pas ajusté.
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin (chain_fit, hand_rig) sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, f"{name}.py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


cf = _load("chain_fit")
hr = _load("hand_rig")
bp, pf = cf.bp, cf.pf
W, H, FPS = 1280, 720, 30
SCALE = np.array([1, 1, 1, 1, 1, 60, 60, 60], dtype=float)
W_PT = {"idx": 4.0, "R": 4.0, "T": 3.0, "B": 2.0, "thumb": 2.0, "G": 3.0, "F": 3.0, "H": 3.0}
W_ARM, W_FACE = 3.0, 3.0
W_ACC_POS, W_ACC_DEPTH, W_ACC_ROT, W_ACC_PARAM = 1.2, 4.0, 2.0, np.array([5.0, 5.0, 2.0, 2.0, 2.0])
W_SPIN_ACC = 4.0
W_DZ = 40.0  # respiration de la tenue (rapport de profondeurs)
W_LEN = 8.0  # longueur apparente du couteau (rapport)


def load_track(name):
	"""Cette méthode permet de lire les relevés d'une piste avec des numéros d'image entiers."""
	data = json.load(open(os.path.join(HERE, "chain", f"{name}.json"), encoding="utf-8"))
	data["frames"] = {int(k): v for k, v in data["frames"].items()}
	return data


def sleeve_far(end, d):
	"""Cette méthode permet de lire l'angle à l'écran de la manche sur 3 studs depuis le poignet (coupée au plan proche) :
	chain_fit.sleeve_angle ne regarde que 1,6 stud, et un avant-bras qui vient vers la caméra en montant y paraît juste
	alors qu'il se retourne vers le haut plus loin dans l'image."""
	length = 3.0
	if d[2] > 1e-6:
		length = min(length, max(0.2, (-end[2] - 0.35) / d[2]))
	return pf.screen_angle(end, end + d * length)


def curve(keys, ts):
	"""Cette méthode permet d'échantillonner une articulation donnée par des clés [[image, valeur]...] (courbe monotone
	par morceaux, constante avant la première clé et après la dernière)."""
	k = np.array(keys, dtype=float)
	if len(k) == 1:
		return np.full(len(ts), k[0, 1])
	return PchipInterpolator(k[:, 0], k[:, 1], extrapolate=False)(np.clip(ts, k[0, 0], k[-1, 0]))


class HandTrack:
	"""Cette classe permet d'ajuster toutes les clés d'une piste avec la main contre les relevés de la réf."""

	def __init__(self, name, hand_json, sign=None):
		"""Cette méthode permet de préparer la chaîne, la main, les relevés recalés sur le repos, les tours et les clés
		libres. `sign` (nombre ou liste, un par tour) remplace le sens des tours écrit dans les relevés."""
		self.name = name
		self.chain = cf.Chain(os.environ["RIG"], os.environ["KNIFE_POINTS"])
		self.hand = hr.Hand(hand_json, self.chain.kp)
		self.track = load_track(name)
		self.entry = self.track.get("entry", 0)
		self.n = self.track["count"] + self.entry
		self.t = np.arange(self.n, dtype=float) - self.entry  # numéros d'image de la réf.
		self.knots = np.array(self.track["knots"], dtype=float)
		self.rest_start = bool(self.track.get("rest_start", False))
		self.joints = {k: curve(v, self.t) for k, v in self.track["joints"].items()}
		self.tours = self.read_tours(sign)
		self.targets = self.calibrate()
		hand_data = json.load(open(hand_json, encoding="utf-8"))
		self.cuff_setup(hand_data)
		main = np.array(hand_data["variants"]["B"]["Main"], dtype=float).reshape(-1, 3)
		self.glove_centre = (main.min(axis=0) + main.max(axis=0)) / 2  # centre visible du gant (repère de la main)

	def read_tours(self, sign):
		"""Cette méthode permet de lire les tours : bornes, nombre de tours, sens, et fenêtre où le couteau pend à l'index
		(l'écart de suspension y monte puis redescend à 0 quand la main se referme). Ancienne forme : `spin` (un tour)."""
		if "spin_tours" in self.track:
			tours = [dict(t) for t in self.track["spin_tours"]]
		else:
			sp = self.track["spin"]
			tours = [{"frames": sp["tour"], "turns": sp.get("turns", 1), "sign": 1.0, "hang": [-1e9, -1e9, *sp["close"]]}]
		signs = sign if isinstance(sign, (list, tuple)) else ([sign] * len(tours) if sign is not None else None)
		for i, t in enumerate(tours):
			if signs is not None:
				t["sign"] = float(signs[i])
			t.setdefault("turns", 1)
		return tours

	def cuff_setup(self, data):
		"""Cette méthode permet de préparer le contrôle du poignet dans la manchette : coins de la section du poignet de la
		main (repère de la main, tiré de l'avant-bras au repos) et profil de la manchette (demi-section le long du bras)."""
		c = self.chain
		inv = np.linalg.inv(c.rest_knife)
		end = bp.point(inv, c.rest_end)
		d, ax, az = (inv[:3, :3] @ c.rest_lower[:3, k] for k in (1, 0, 2))
		w = data["wrist"]
		mid = end + d * w["t"]
		self.wrist_pts = np.array([np.append(mid + ax * sa * w["half"] + az * sz * w["half"], 1.0) for sa in (-1, 1) for sz in (-1, 1)])
		cuff = data["cuff"]
		self.cuff = (cuff["range"][0], cuff.get("front_half", cuff["half"]), cuff["range"][1], cuff["half"])

	def cuff_out(self, q):
		"""Cette méthode permet de mesurer de combien la section du poignet de la main sort de la manchette (studs)."""
		loc = (np.linalg.inv(q["lower"]) @ q["hand"] @ self.wrist_pts.T).T[:, :3]
		t0, h0, t1, h1 = self.cuff
		t = loc[:, 1] + pf.LOWER_PIECE / 2
		half = h0 + (h1 - h0) * np.clip((t - t0) / (t1 - t0), 0, 1)
		return float(max(0.0, np.max(np.maximum(np.abs(loc[:, 0]), np.abs(loc[:, 2])) - half)))

	def calibrate(self):
		"""Cette méthode permet de recaler les relevés sur le repos du rig, comme chain_fit : points décalés de l'écart
		entre notre anneau au repos et celui de la réf. (image `calib`, par défaut la dernière), vecteurs vers la pointe et
		le pied de lame mis à notre échelle."""
		c = self.chain
		ref = self.track["frames"][self.track.get("calib", self.track["count"] - 1)]
		ours = {k: pf.safe_project(bp.point(c.rest_knife, p)) for k, p in (("R", c.kp.ring), ("T", c.kp.tip))}
		asp = np.array([16.0, 9.0])
		shift = ours["R"] - np.array(ref["R"])
		ratio = np.linalg.norm((ours["T"] - ours["R"]) * asp) / np.linalg.norm((np.array(ref["T"]) - np.array(ref["R"])) * asp)
		out = {}
		for i, rel in self.track["frames"].items():
			t = dict(rel)
			for key in ("R", "idx", "thumb", "G", "F", "H"):
				if key in rel:
					t[key] = (np.array(rel[key]) + shift).tolist()
			for key in ("T", "B"):
				if key in rel:
					base = np.array(rel["R"]) if "R" in rel else np.array(rel[key])
					t[key] = (base + shift + (np.array(rel[key]) - base) * ratio).tolist()
			for key in ("len", "len_min"):  # longueur relevée sur la réf. (px), mise à l'échelle de notre couteau
				if key in rel:
					t[key] = rel[key] * ratio
			out[i] = t
		self.shift, self.ratio = shift, ratio
		return out

	def free_knots(self):
		"""Cette méthode permet de donner les indices des clés libres (la dernière est le repos, et la première aussi si la
		piste part du repos)."""
		return list(range(1 if self.rest_start else 0, len(self.knots) - 1))

	def layout(self):
		"""Cette méthode permet de donner la place de chaque groupe dans le vecteur optimisé : clés de la chaîne, puis
		par tour les parts du tour par image et l'écart de suspension."""
		nc = len(self.free_knots()) * 8
		spans, pos = [], nc
		for t in self.tours:
			steps = t["frames"][1] - t["frames"][0]
			spans.append((pos, pos + steps, pos + steps))
			pos += steps + 1
		return nc, spans, pos

	def unpack(self, x):
		"""Cette méthode permet de séparer le vecteur optimisé : valeurs de toutes les clés de la chaîne, et par tour les
		logits et l'écart de suspension."""
		nc, spans, _ = self.layout()
		keys = np.clip(np.nan_to_num(x[:nc].reshape(-1, 8)), -cf.BOUND, cf.BOUND) * SCALE
		vals = np.tile(self.chain.rest, (len(self.knots), 1))
		vals[self.free_knots()] = keys
		tours = [(x[a:b], float(np.clip(x[o], -1.5, 1.5)) * 60) for a, b, o in spans]
		return vals, tours

	def spin(self, tours, ts):
		"""Cette méthode permet de donner l'angle du couteau autour de l'index : pour chaque tour, 360° × tours, monotone
		(incréments positifs, part de chaque image = softmax des logits), plus un écart de suspension qui monte quand la
		main s'ouvre et redescend à 0 quand elle se referme."""
		total = np.zeros(len(ts))
		for t, (logits, off) in zip(self.tours, tours):
			a, b = t["frames"]
			w = np.exp(logits - logits.max())
			cum = np.concatenate([[0.0], np.cumsum(w / w.sum())])
			g = PchipInterpolator(np.arange(a, b + 1, dtype=float), cum)(np.clip(ts, a, b))
			h0, h1, c0, c1 = t["hang"]
			up = np.clip((ts - h0) / (h1 - h0), 0, 1) if h1 > h0 else np.ones(len(ts))
			down = np.clip((ts - c0) / (c1 - c0), 0, 1)
			win = (3 * up**2 - 2 * up**3) * (1 - (3 * down**2 - 2 * down**3))
			total += t["sign"] * 360.0 * t["turns"] * g + off * win
		return total

	def poses(self, x, ts=None):
		"""Cette méthode permet d'échantillonner les courbes et de construire main, avant-bras, couteau et pièces."""
		ts = self.t if ts is None else np.asarray(ts, dtype=float)
		vals, tours = self.unpack(x)
		ps = cf.sample(self.knots, vals, ts)
		spins = self.spin(tours, ts)
		joints = self.joints if ts is self.t else {k: curve(v, ts) for k, v in self.track["joints"].items()}
		out = []
		for i, p in enumerate(ps):
			h, lower = self.chain.pose(p)
			j = {k: float(joints[k][i]) for k in ("mcp", "pip", "thumb", "curl")}
			knife = self.hand.knife(h, j["mcp"], float(spins[i]))
			pieces = self.hand.pieces(h, j["mcp"], j["pip"], j["thumb"], j["curl"])
			out.append({"p": p, "hand": h, "lower": lower, "knife": knife, "pieces": pieces, "spin": float(spins[i]), **j})
		return out

	def points(self, q):
		"""Cette méthode permet de donner les points suivis d'une pose (repère caméra)."""
		kp = self.chain.kp
		return {
			"idx": bp.point(q["pieces"]["IndexBout"], np.array([0.0, -0.23, 0.0])),
			"R": bp.point(q["knife"], kp.ring),
			"T": bp.point(q["knife"], kp.tip),
			"B": bp.point(q["knife"], kp.base),
			"thumb": bp.point(q["pieces"]["Pouce"], np.array([0.0, -0.5, 0.0])),
			"G": bp.point(q["hand"], self.chain.grip),
			"F": bp.point(q["pieces"]["DoigtsBout"], np.array([0.0, -0.30, 0.35])),
			"H": bp.point(q["hand"], self.glove_centre),
		}

	def residuals(self, x, frames=None):
		"""Cette méthode permet de calculer les écarts sur les images `frames` (indices de piste contigus, toutes par
		défaut) : relevés, manche, face, lame cachée, respiration, hors-champ de l'entrée, limites du poignet, manchette,
		régularité de la chaîne, du couteau et des tours."""
		idx = np.arange(self.n) if frames is None else np.arange(frames[0], frames[1] + 1)
		qs = self.poses(x) if frames is None else self.poses(x, self.t[idx])
		out = []
		ends, rots = [], []
		ref_depth = {}
		for k, q in zip(idx, qs):
			i = int(self.t[k])
			ref_depth[i] = -self.points(q)["R"][2]
		for k, q in zip(idx, qs):
			i = int(self.t[k])
			rel = self.targets.get(i, {})
			pts = self.points(q)
			end, d = pf.fist_end(q["lower"]), q["lower"][:3, 1]
			ends.append(end)
			rots.append(q["knife"][:3, :3])
			for key, w0 in W_PT.items():
				if key in rel:
					s = pf.safe_project(pts[key])
					w = w0 * rel.get("w_" + key, 1.0)
					out += [(s[0] - rel[key][0]) * 16 * w, (s[1] - rel[key][1]) * 9 * w]
				else:
					out += [0.0, 0.0]
			if "arm" in rel:
				da = (cf.sleeve_angle(end, d) - rel["arm"] + 180) % 360 - 180
				out.append(math.radians(da) * W_ARM * rel.get("w_arm", 1.0))
			else:
				out.append(0.0)
			if "arm" in rel and self.track.get("arm_far"):  # la manche sur 3 studs : vue de loin, elle ne doit pas se retourner
				da = (sleeve_far(end, d) - rel["arm"] + 180) % 360 - 180
				out.append(math.radians(da) * W_ARM * rel.get("w_arm", 1.0))
			else:
				out.append(0.0)
			face = cf.face_of(q["knife"], pts["R"])
			out.append((face - rel["face"]) * W_FACE if "face" in rel else 0.0)
			out.append(max(0.0, rel["face_abs"] - abs(face)) * W_FACE if "face_abs" in rel else 0.0)
			out.append(max(0.0, rel["tip_far"] - (pts["R"][2] - pts["T"][2])) * 3.0 if "tip_far" in rel else 0.0)
			if "rt" in rel:
				r, t = pf.safe_project(pts["R"]), pf.safe_project(pts["T"])
				a = math.degrees(math.atan2((t[1] - r[1]) * 9, (t[0] - r[0]) * 16))
				out.append(math.radians((a - rel["rt"] + 180) % 360 - 180) * 2.0)
			else:
				out.append(0.0)
			if "len" in rel or "len_min" in rel:  # longueur apparente anneau → pointe (px, relevé recalé à notre échelle)
				r, t = cf.px(pts["R"]), cf.px(pts["T"])
				ln = float(np.linalg.norm(t - r))
				if "len" in rel:
					out.append(max(0.0, abs(ln / rel["len"] - 1.0) - 0.1) * W_LEN)
				else:
					out.append(max(0.0, 1.0 - ln / rel["len_min"]) * W_LEN)
			else:
				out.append(0.0)
			if "dz" in rel and rel["dz_ref"] in ref_depth:  # respiration de la tenue : profondeur relative à une image
				out.append((ref_depth[i] / ref_depth[rel["dz_ref"]] - rel["dz"]) * W_DZ)
			else:
				out.append(0.0)
			if i in self.track.get("entry_off", []):  # entrée inventée : main et couteau sous le bord bas, à droite
				g = self.chain.off_groups(q["knife"], q["lower"])
				out += [cf.group_inside(g[0], 0.02) * cf.W_OFF, cf.group_inside(g[1], 0.01) * cf.W_OFF]
			else:
				out += [0.0, 0.0]
			p = q["p"]
			out.append(max(0.0, abs(p[6]) - cf.FLEX_MAX) * 0.5)
			out.append(max(0.0, abs(p[7]) - cf.DEV_MAX) * 0.5)
			out += [p[6] * 0.03, p[7] * 0.03]
			if "roll_range" in self.track:  # pronation-supination plausible (sinon l'avant-bras passe par le long chemin)
				lo, hi = self.track["roll_range"]
				out.append((max(0.0, p[5] - hi) + max(0.0, lo - p[5])) * 0.5)
			shoulder = end + d * (bp.LOWER_LEN + bp.UPPER_LEN)
			out.append(cf.inside(bp.project(shoulder), 0.1) * 8 if -shoulder[2] > bp.NEAR else 0.0)
			out.append(max(0.0, 0.8 + pts["R"][2]) * 20)
			out.append(max(0.0, 0.8 + end[2]) * 20)
			out.append(max(0.0, cf.forearm_width(end, d) - cf.WIDTH_CAP) * 60)
			out.append(max(0.0, d[1] - self.chain.rest_lower[1, 1] - cf.ELBOW_RISE) * cf.W_ELBOW)
			out.append(max(0.0, self.cuff_out(q) - 0.04) * 30)  # le poignet reste dans la manchette (jeu toléré 0,04)
		m = len(qs)
		ends = np.array(ends)
		ps = np.array([q["p"] for q in qs])
		hand_rot = [Rotation.from_matrix(qs[i]["hand"][:3, :3].T @ qs[i + 1]["hand"][:3, :3]).as_rotvec() for i in range(m - 1)]
		spins = np.array([q["spin"] for q in qs])
		for i in range(1, m - 1):
			acc = ends[i + 1] - 2 * ends[i] + ends[i - 1]
			out += [acc[0] * W_ACC_POS, acc[1] * W_ACC_POS, acc[2] * W_ACC_DEPTH]
			out += list((hand_rot[i] - hand_rot[i - 1]) * W_ACC_ROT)
			out += list((ps[i + 1, 3:] - 2 * ps[i, 3:] + ps[i - 1, 3:]) / SCALE[3:] * W_ACC_PARAM)
			out.append(math.radians(spins[i + 1] - 2 * spins[i] + spins[i - 1]) * W_SPIN_ACC)
		_, tours = self.unpack(x)
		for (logits, _), t in zip(tours, self.tours):
			if frames is None or (t["frames"][0] + self.entry <= frames[1] and t["frames"][1] + self.entry >= frames[0]):
				out += list(logits * 0.05)  # sans relevé, une vitesse de tour égale
		return np.nan_to_num(np.array(out), nan=1e3, posinf=1e3, neginf=-1e3)

	def start(self, init_pose=None):
		"""Cette méthode permet de proposer un départ. Avec `init` dans les relevés ([image début, image fin, 8 scalaires]
		par tronçon) : ces poses sur leurs tronçons, interpolées ailleurs entre elles et le repos. Sinon (Equip) : la pose
		de démonstration sur le tour, le repos ensuite, une entrée décalée vers le bas à droite."""
		c = self.chain
		vals = []
		if "init" in self.track:
			anchors = [(self.knots[0], c.rest)] if self.rest_start else []
			for a, b, p in self.track["init"]:
				anchors += [(float(a), np.array(p)), (float(b), np.array(p))]
			anchors.append((self.knots[-1], c.rest))
			anchors.sort(key=lambda v: v[0])
			at = np.array([v[0] for v in anchors])
			av = np.array([v[1] for v in anchors])
			for j in self.free_knots():
				kt = self.knots[j]
				vals.append(np.array([np.interp(kt, at, av[:, c_]) for c_ in range(8)]) / SCALE)
		else:
			t0 = self.tours[0]["frames"][1]
			p0 = np.array(init_pose) if init_pose is not None else c.rest.copy()
			for j in self.free_knots():
				kt = self.knots[j]
				if kt < t0 + 1:
					p = p0.copy()
					if kt < 0:
						p[0] += 0.6 * (-kt)
						p[1] -= 0.7 * (-kt)
				else:
					u = (kt - (t0 + 1)) / (self.knots[-1] - (t0 + 1))
					p = p0 + (c.rest - p0) * u
				vals.append(p / SCALE)
		parts = [np.array(vals).ravel()]
		for t in self.tours:
			parts += [np.zeros(t["frames"][1] - t["frames"][0]), [0.0]]
		return np.concatenate(parts)

	def solve(self, x0):
		"""Cette méthode permet d'ajuster les clés : d'un bloc, ou par tronçons (`stages` des relevés : images de la réf.
		[début, fin] ; seules les clés de la chaîne et les tours qui touchent le tronçon varient, et seules ses images
		sont calculées). Région de confiance, itérations bornées."""
		budget = int(os.environ.get("MAX_NFEV", "200"))
		x = x0.copy()
		stages = self.track.get("stages")
		if not stages:
			sol = least_squares(self.residuals, x, max_nfev=budget, diff_step=1e-6)
			print(f"coût {sol.cost:.3f}, {sol.nfev} évaluations, arrêt {sol.status}", flush=True)
			return sol.x, sol.cost
		nc, spans, _ = self.layout()
		free = self.free_knots()
		cost = 0.0
		for a, b in stages:
			ka, kb = a + self.entry, b + self.entry
			sel = []
			for j, kn in enumerate(free):
				if a <= self.knots[kn] <= b:
					sel += list(range(j * 8, j * 8 + 8))
			for (s0, s1, o), t in zip(spans, self.tours):
				if t["frames"][0] <= b and t["frames"][1] >= a:
					sel += list(range(s0, s1)) + [o]
			sel = np.array(sel)
			lo = max(0, int(np.searchsorted(self.knots, a)) - 2)
			hi = min(len(self.knots) - 1, int(np.searchsorted(self.knots, b)) + 2)
			frames = (max(0, int(self.knots[lo]) + self.entry), min(self.n - 1, int(self.knots[hi]) + self.entry))

			def part(xa, sel=sel, frames=frames, base=x.copy()):
				"""Cette méthode permet de calculer les écarts du tronçon quand seules ses clés varient."""
				full = base.copy()
				full[sel] = xa
				return self.residuals(full, frames)

			sol = least_squares(part, x[sel], max_nfev=budget, diff_step=1e-6)
			x[sel] = sol.x
			cost = sol.cost
			print(f"tronçon {a}-{b} (images {frames[0]}-{frames[1]}, {len(sel)} inconnues) : coût {sol.cost:.3f}, {sol.nfev} évaluations, arrêt {sol.status}", flush=True)
		full = 0.5 * float(np.sum(self.residuals(x) ** 2))
		print(f"coût total {full:.3f}", flush=True)
		return x, full


def metrics(ht, qs):
	"""Cette méthode permet de mesurer la piste image par image : rotation 3D du couteau et sa variation, inversion,
	profondeur et son saut, écarts aux relevés (bruts), angle anneau → pointe à l'écran, manche, poignet, tour, anneau
	sur l'index."""
	rows = []
	prev_w, prev = None, None
	for k, q in enumerate(qs):
		i = int(ht.t[k])
		rel = ht.track["frames"].get(i, {})
		tg = ht.targets.get(i, {})
		pts = ht.points(q)
		px = {key: cf.px(v) for key, v in pts.items()}
		end, d = pf.fist_end(q["lower"]), q["lower"][:3, 1]
		row = {"k": k, "i": i, "depth": float(-pts["R"][2]), "flex": float(q["p"][6]), "dev": float(q["p"][7]), "roll": float(q["p"][5])}
		row.update({"spin": q["spin"], "mcp": q["mcp"], "thumb": q["thumb"], "arm": cf.sleeve_angle(end, d), "arm_far": sleeve_far(end, d), "face": cf.face_of(q["knife"], pts["R"])})
		row["ring_finger"] = ht.hand.ring_on_finger(q["hand"], q["mcp"], q["pip"], q["spin"])
		row["cuff_out"] = ht.cuff_out(q)
		row["rt"] = math.degrees(math.atan2(px["T"][1] - px["R"][1], px["T"][0] - px["R"][0]))
		row["R3"], row["T3"], row["G3"] = pts["R"].tolist(), pts["T"].tolist(), pts["G"].tolist()
		if "arm" in rel:
			row["arm_ref"] = rel["arm"]
		if "R" in rel and "T" in rel:
			a, b = np.array(rel["R"]) * [W, H], np.array(rel["T"]) * [W, H]
			row["rt_ref"] = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
		for key in ("idx", "R", "T", "thumb", "G", "H"):
			if key in tg:
				row["err_" + key] = float(np.linalg.norm(px[key] - np.array(tg[key]) * [W, H]))
		if prev is not None:
			w = Rotation.from_matrix(prev[0][:3, :3].T @ q["knife"][:3, :3]).as_rotvec()
			row["rot"] = math.degrees(np.linalg.norm(w))
			row["ddepth"] = row["depth"] - prev[1]
			if prev_w is not None:
				row["jerk"] = math.degrees(np.linalg.norm(w - prev_w))
				both = np.linalg.norm(w) > math.radians(3) and np.linalg.norm(prev_w) > math.radians(3)
				row["reverse"] = bool(both and (w @ prev_w) < 0)
			prev_w = w
		prev = (q["knife"], row["depth"])
		rows.append(row)
	return rows


def fit(name, hand_json, out, sign=None, refresh=None):
	"""Cette méthode permet d'ajuster une piste et d'écrire les poses, les courbes et les mesures. Avec `refresh` (une
	piste déjà ajustée), rien n'est réajusté : poses, coût et mesures sont recalculés avec les relevés actuels (par
	exemple après un changement d'articulation de la main qui ne touche pas le couteau)."""
	ht = HandTrack(name, hand_json, sign)
	if refresh:
		x = np.array(json.load(open(refresh, encoding="utf-8"))["x"])
		cost = 0.5 * float(np.sum(ht.residuals(x) ** 2))
	else:
		init = None
		if os.environ.get("INIT_POSE"):
			init = json.load(open(os.environ["INIT_POSE"], encoding="utf-8"))["p"]
		x0 = ht.start(init)
		warm = os.environ.get("WARM")
		if warm and os.path.exists(warm):
			old = json.load(open(warm, encoding="utf-8"))
			if len(old["x"]) == len(x0):
				x0 = np.array(old["x"])
		x, cost = ht.solve(x0)
	qs = ht.poses(x)
	rows = metrics(ht, qs)
	data = {
		"name": name,
		"sign": [t["sign"] for t in ht.tours],
		"start": ht.track["start"] - ht.entry / FPS,
		"entry": ht.entry,
		"count": ht.n,
		"cost": cost,
		"x": x.tolist(),
		"knots": ht.knots.tolist(),
		"frames": [{"p": q["p"].tolist(), "hand": bp.cf_list(q["hand"]), "lower": bp.cf_list(q["lower"]), "spin": q["spin"], "mcp": q["mcp"], "pip": q["pip"], "thumb": q["thumb"], "curl": q["curl"]} for q in qs],
		"rows": rows,
	}
	json.dump(data, open(out, "w", encoding="utf-8"), indent=1)
	sys.stdout.reconfigure(encoding="utf-8")
	print(table(name, ht, rows))


def table(name, ht, rows):
	"""Cette méthode permet d'écrire le tableau image par image d'une piste (Markdown)."""
	g = lambda r, k, f="{:.0f}": f.format(r[k]) if k in r else "—"  # noqa: E731
	lines = [
		f"### {name} ({len(rows)} images dont {ht.entry} d'entrée inventée)",
		"",
		"| image piste | image réf. | rotation 3D (°/image) | variation (°) | inversion | profondeur anneau | saut de profondeur | tour (°) | index (base) | pouce | anneau → axe de l'index (stud) | poignet hors manchette (stud) | écart index / anneau / pointe / pouce / poing (px) | anneau → pointe réf. / nous (°) | manche réf. / nous (°) | roulis / flexion / déviation (°) |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
	]
	for r in rows:
		ref = str(r["i"]) if r["i"] >= 0 else f"entrée {r['i']}"
		errs = " / ".join(g(r, "err_" + k) for k in ("idx", "R", "T", "thumb", "G"))
		lines.append(
			f"| {r['k']} | {ref} | {g(r, 'rot', '{:.1f}')} | {g(r, 'jerk', '{:.1f}')} | {'OUI' if r.get('reverse') else ''} | {r['depth']:.2f} | {g(r, 'ddepth', '{:+.2f}')} | {r['spin']:.0f} | {r['mcp']:.0f} | {r['thumb']:.2f} | {r['ring_finger']:.3f} | {r['cuff_out']:.3f} | {errs} | {g(r, 'rt_ref')} / {r['rt']:.0f} | {g(r, 'arm_ref')} / {r['arm']:.0f} | {r['roll']:.0f} / {r['flex']:.0f} / {r['dev']:.0f} |"
		)
	return "\n".join(lines)


def shots(name, hand_json, poses_json, color, out, sub=1):
	"""Cette méthode permet d'écrire les vues à rendre (une par image de la piste, `sub` sous-images par image)."""
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	hand = hr.Hand(hand_json, kp)
	data = json.load(open(poses_json, encoding="utf-8"))
	res = []
	for k, f in enumerate(data["frames"]):
		parts = hr.shot_parts(hand, bp.cf_matrix(f["hand"]), bp.cf_matrix(f["lower"]), f["mcp"], f["pip"], f["spin"], f["thumb"], f["curl"])
		res.append({"name": f"{name}_{k:04d}", "parts": parts})
	json.dump({"hand": hand_json, "variant": "B", "color": color, "shots": res}, open(out, "w", encoding="utf-8"))
	print(out, len(res))


def report(name, poses_json, deliv):
	"""Cette méthode permet d'écrire le rapport, le graphe des vitesses (angle à l'écran anneau → pointe réf. et nous,
	vitesse 3D, angle du tour) et les vues de dessus et de côté de la trajectoire du poing et de la pointe."""
	import matplotlib

	matplotlib.use("Agg")
	import matplotlib.pyplot as plt

	data = json.load(open(poses_json, encoding="utf-8"))
	ht = HandTrack(name, os.environ["HAND_JSON"], data["sign"])
	rows = data["rows"]
	os.makedirs(deliv, exist_ok=True)
	open(os.path.join(deliv, f"{name}_rapport.md"), "w", encoding="utf-8").write(table(name, ht, rows) + "\n")
	ks = [r["k"] for r in rows]

	def speed(key):
		"""Cette méthode permet de donner la vitesse de l'angle anneau → pointe à l'écran entre deux images qui l'ont."""
		ys = [float("nan")]
		for a, b in zip(rows[:-1], rows[1:]):
			ys.append(abs((b[key] - a[key] + 180) % 360 - 180) if key in a and key in b else float("nan"))
		return ys

	fig, ax = plt.subplots(3, 1, figsize=(12, 9), sharex=True)
	ax[0].plot(ks, speed("rt_ref"), "o-", color="#d62728", lw=2.5, label="réf. : angle à l'écran anneau → pointe")
	ax[0].plot(ks, speed("rt"), "s--", color="#1f77b4", lw=1.5, label="nous : même angle")
	ax[0].set_ylabel("°/image (écran)")
	ax[0].legend()
	ax[1].plot(ks[1:], [r["rot"] for r in rows[1:]], "s-", color="#1f77b4", label="nous : vitesse angulaire 3D du couteau")
	ax[1].plot(ks[2:], [r["jerk"] for r in rows[2:]], "x:", color="#7f7f7f", label="variation d'une image à la suivante")
	ax[1].axhline(25, color="#d62728", lw=0.8, ls="--")
	ax[1].set_ylabel("°/image (3D)")
	ax[1].legend()
	ax[2].plot(ks, [r["spin"] for r in rows], "o-", color="#2ca02c", label="angle du tour autour de l'index (°)")
	ax[2].plot(ks, [r["mcp"] for r in rows], "--", color="#9467bd", label="flexion de la base de l'index (°)")
	ax[2].plot(ks, [r["thumb"] * 90 for r in rows], ":", color="#8c564b", label="pouce (0 replié, 90 levé)")
	ax[2].set_ylabel("°")
	ax[2].legend()
	for a in ax:
		a.grid(alpha=0.3)
		a.axvspan(-0.5, data["entry"] - 0.5, color="#000000", alpha=0.06)
	ax[2].set_xlabel("image de la piste (30 i/s) ; gris = entrée inventée ; tirets rouges = seuil 25°")
	fig.suptitle(f"{name} : vitesses, tour et articulations")
	fig.tight_layout()
	fig.savefig(os.path.join(deliv, f"{name}_vitesses.png"), dpi=110)

	ts = np.linspace(0, data["count"] - 1, (data["count"] - 1) * 4 + 1) - data["entry"]
	qs = ht.poses(np.array(data["x"]), ts)
	fist = np.array([bp.point(q["hand"], ht.chain.grip) for q in qs])
	tip = np.array([bp.point(q["knife"], ht.chain.kp.tip) for q in qs])
	fig, ax = plt.subplots(1, 2, figsize=(14, 7))
	for a, (ix, iy, title) in zip(ax, ((0, 2, "vue de dessus (X, profondeur)"), (2, 1, "vue de côté (profondeur, Y)"))):
		for pts, col, lab in ((fist, "#ff7f0e", "poing"), (tip, "#d62728", "pointe")):
			conv = lambda v, k: -v[:, k] if k == 2 else v[:, k]  # noqa: E731
			a.plot(conv(pts, ix), conv(pts, iy), "-", color=col, lw=1.2, label=lab)
			fr = pts[::4]
			a.scatter(conv(fr, ix), conv(fr, iy), color=col, s=18, zorder=3)
			for k in range(len(fr)):
				a.annotate(str(k), (conv(fr[k : k + 1], ix)[0], conv(fr[k : k + 1], iy)[0]), fontsize=7, xytext=(3, 3), textcoords="offset points")
		a.scatter([0], [0], marker="^", color="k", s=80)
		a.set_title(title)
		a.set_aspect("equal")
		a.grid(alpha=0.3)
		a.legend()
	fig.suptitle(f"{name} : trajectoire 3D du poing et de la pointe (4 points par image)")
	fig.tight_layout()
	fig.savefig(os.path.join(deliv, f"{name}_trajectoire_3d.png"), dpi=110)
	print("ok", deliv)


def compose(name, poses_json, ref_dir, cap_dir, deliv):
	"""Cette méthode permet de produire la vidéo côte à côte (vitesse réelle ×3 puis chaque image tenue 0,5 s) et la
	planche de toutes les images, réf. / nous ; les images d'entrée inventée ont une réf. vide, signalée."""
	import subprocess

	import imageio_ffmpeg
	from PIL import Image, ImageDraw, ImageFont

	data = json.load(open(poses_json, encoding="utf-8"))
	n, entry = data["count"], data["entry"]
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
	os.makedirs(deliv, exist_ok=True)
	pairs = []
	for k in range(n):
		i = k - entry
		board = Image.new("RGB", (1280, 400), (20, 20, 22))
		if i >= 0:
			board.paste(Image.open(os.path.join(ref_dir, f"{name}_{i:04d}.png")).convert("RGB").resize((640, 360)), (0, 40))
			lab = f"{name} réf. image {i} ({data['start'] + k / FPS:.3f} s)"
		else:
			ImageDraw.Draw(board).text((180, 210), "entrée inventée (pas dans la réf.)", fill=(255, 120, 120), font=font)
			lab = f"{name} piste image {k} : entrée inventée"
		board.paste(Image.open(os.path.join(cap_dir, f"{name}_{k:04d}.png")).convert("RGB").resize((640, 360)), (640, 40))
		d = ImageDraw.Draw(board)
		d.text((10, 8), lab, fill=(255, 220, 60), font=font)
		d.text((650, 8), f"rendu sans skin, gant C2, piste image {k}", fill=(120, 220, 255), font=font)
		pairs.append(board)
	ff = imageio_ffmpeg.get_ffmpeg_exe()
	video = os.path.join(deliv, f"{name}_cote_a_cote.mp4")
	proc = subprocess.Popen([ff, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1280x400", "-r", "30", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", video], stdin=subprocess.PIPE)
	# COMPOSE_REPEAT : passes à vitesse réelle ; COMPOSE_SLOW : tronçons ralentis (images de la réf. « a-b,c-d ») ;
	# COMPOSE_BOARDS : planches « nom:début:fin:pas,... » (images de la réf.), sinon une planche de toute la piste
	repeat = int(os.environ.get("COMPOSE_REPEAT", "3"))
	slow = [tuple(int(v) + entry for v in r.split("-")) for r in os.environ.get("COMPOSE_SLOW", f"{-entry}-{n - 1 - entry}").split(",")]
	seq = [(k, "vitesse réelle") for _ in range(repeat) for k in list(range(n)) + [n - 1] * 10]
	seq += [(k, "image par image") for a, b in slow for k in range(a, b + 1) for _ in range(15)]
	for k, lab in seq:
		frame = pairs[k].copy()
		ImageDraw.Draw(frame).text((560, 372), lab, fill=(255, 255, 255), font=font)
		proc.stdin.write(frame.tobytes())
	proc.stdin.close()
	proc.wait()
	boards = [(b.split(":")[0], int(b.split(":")[1]), int(b.split(":")[2]), int(b.split(":")[3])) for b in os.environ.get("COMPOSE_BOARDS", "").split(",") if b]
	if not boards:
		boards = [("", -entry, n - 1 - entry, 1)]
	cols = 3
	for label, a, b, step in boards:
		sel = [pairs[i + entry] for i in range(a, b + 1, step)]
		img = Image.new("RGB", (1280 * cols, 400 * ((len(sel) + cols - 1) // cols)), (20, 20, 22))
		for j, t in enumerate(sel):
			img.paste(t, ((j % cols) * 1280, (j // cols) * 400))
		img.save(os.path.join(deliv, f"{name}_planche{'_' + label if label else ''}.jpg"), quality=82)
	print("ok", video)


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "fit":
		fit(sys.argv[2], sys.argv[3], sys.argv[4], [float(v) for v in sys.argv[5].split(",")] if len(sys.argv) > 5 else None)
	elif cmd == "refresh":  # refresh <Piste> <hand.json> <poses ajustées> <sortie> [sens]
		fit(sys.argv[2], sys.argv[3], sys.argv[5], [float(v) for v in sys.argv[6].split(",")] if len(sys.argv) > 6 else None, sys.argv[4])
	elif cmd == "shots":
		shots(*sys.argv[2:7])
	elif cmd == "report":
		report(*sys.argv[2:5])
	else:
		compose(*sys.argv[2:7])
