# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow"]
# ///
"""Main gantée du karambit (#695, M1b) : pièces de la main dans le repère caméra, vues à rendre et JSON pour Studio.

  uv run assets/karambit_viewmodel/hand_rig.py shots <hand.json> <couleur> <sortie.json> <vue> ...
    vue : `nom=<poses.json>@<image>[@clé=valeur...]` (pose d'une piste de chain_fit.py, main fermée sur le couteau) ou
    `nom=pose:<pose.json>` (pose ajustée à part : hand, lower et les articulations) ; clés : mcp, pip (index), spin,
    thumb (0 replié, 1 levé), curl (1 doigts fermés, 0 tendus) ; couleur : C1 (bras fins) ou C2 (gant sombre)
  uv run assets/karambit_viewmodel/hand_rig.py studio <frames.json> <shots.json> ...   (pour hand_render.luau)
  (KNIFE_POINTS en variable d'environnement, comme chain_fit.py)

Chaîne : avant-bras → poignet → main → couteau. La main tient le couteau dans la prise du repos (son repère est celui du
couteau, poing fermé). Index : deux flexions autour de l'axe du manche (Z du couteau), 0 = tendu vers l'avant (-Y),
90° à la base = replié vers le bas (+X), à travers l'anneau ; le couteau suit sa première phalange et tourne autour
d'elle (`spin`, axe de l'anneau). Trois autres doigts : une charnière commune (`curl`) qui plie ensemble leurs bases et
leurs milieux. Pouce : une charnière (`thumb`) qui le fait passer de replié sous les doigts à levé.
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

COLORS = {"C1": (204, 142, 105), "C2": (62, 64, 70)}  # C1 : bras fins (CharacterConfig.SKIN_COLOR) ; C2 : gant anthracite
FINGER_SPLAY = float(os.environ.get("FINGER_SPLAY", "0"))  # écart des trois doigts tendus (degrés), nul poing fermé
HAND_PIECES = ("Main", "Doigts", "DoigtsBout", "IndexBase", "IndexBout", "Pouce", "Manchette")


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


def arc(a, b):
	"""Cette méthode permet de donner la rotation 3×3 du plus court chemin qui amène la direction a sur la direction b."""
	a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
	axis = np.cross(a, b)
	s = np.linalg.norm(axis)
	if s < 1e-9:
		return np.eye(3)
	return Rotation.from_rotvec(axis / s * math.atan2(s, float(a @ b))).as_matrix()


class Hand:
	"""Cette classe permet de placer les pièces de la main (repère caméra) depuis le repère de la main et les articulations."""

	def __init__(self, hand_json, kp, variant="B"):
		"""Cette méthode permet de lire les triangles et les articulations de la main."""
		data = json.load(open(hand_json, encoding="utf-8"))
		self.tris = {k: np.array(v, dtype=float) for k, v in data["variants"][variant].items()}
		j = data["joints"]
		self.mcp = np.array(j["index_mcp"])
		self.base_len = j["index_base_len"]
		self.fist_mcp, self.fist_pip = j["fist_mcp"], j["fist_pip"]
		self.ring_slide = j.get("ring_slide", 0.0)
		self.fingers_mcp = np.array(j["fingers_mcp"])
		self.fingers_len = j["fingers_base_len"]
		self.fingers_closed = j["fingers_closed"]
		self.thumb_base = np.array(j["thumb_base"])
		self.thumb_folded, self.thumb_raised = np.array(j["thumb_folded"]), np.array(j["thumb_raised"])
		self.kp = kp

	def pieces(self, hand, mcp=None, pip=None, thumb=0.0, curl=1.0):
		"""Cette méthode permet de donner le repère de chaque pièce : `Main` = repère de la main ; index, doigts et pouce
		depuis leurs articulations (poing fermé, pouce replié par défaut)."""
		mcp = self.fist_mcp if mcp is None else mcp
		pip = self.fist_pip if pip is None else pip
		base = hand @ trans(self.mcp) @ rot_z(mcp)
		tip = base @ trans([0.0, -self.base_len, 0.0]) @ rot_z(pip)
		# doigts ouverts : écartés de l'index (vers l'auriculaire) pour laisser tourner le couteau autour de lui
		splay = np.eye(4)
		splay[:3, :3] = Rotation.from_euler("x", FINGER_SPLAY * (1.0 - curl), degrees=True).as_matrix()
		fingers = hand @ trans(self.fingers_mcp) @ splay @ rot_z(self.fingers_closed[0] * curl)
		fingers_tip = fingers @ trans([0.0, -self.fingers_len, 0.0]) @ rot_z(self.fingers_closed[1] * curl)
		down = np.array([0.0, -1.0, 0.0])  # le pouce est modélisé le long de -Y
		r0 = arc(down, self.thumb_folded)
		rt = Rotation.from_rotvec(Rotation.from_matrix(arc(self.thumb_folded, self.thumb_raised)).as_rotvec() * thumb).as_matrix()
		thumb_m = hand @ bp.frame(rt @ r0, self.thumb_base)
		return {"Main": hand, "Doigts": fingers, "DoigtsBout": fingers_tip, "IndexBase": base, "IndexBout": tip, "Pouce": thumb_m}

	def knife(self, hand, mcp=None, spin=0.0):
		"""Cette méthode permet de donner le couteau porté par l'index : prise du repos quand l'index est replié (90°),
		entraîné par sa flexion, l'anneau glissant vers le bout du doigt à mesure qu'il se tend, et tourné de `spin`
		degrés autour de l'axe de l'anneau (qui est l'axe du doigt)."""
		mcp = self.fist_mcp if mcp is None else mcp
		carry = trans(self.mcp) @ rot_z(mcp - self.fist_mcp) @ trans(-self.mcp)
		slide = self.ring_slide * min(1.0, max(0.0, 1.0 - mcp / self.fist_mcp))
		return hand @ carry @ trans([slide, 0.0, 0.0]) @ pf.spin_about_ring(self.kp, spin)

	def ring_on_finger(self, hand, mcp=None, pip=None, spin=0.0):
		"""Cette méthode permet de mesurer l'écart (studs) entre le centre de l'anneau et l'axe de l'index (première ou
		deuxième phalange, la plus proche) : l'anneau reste enfilé si cet écart reste sous le jeu du trou."""
		pieces = self.pieces(hand, mcp, pip)
		c = bp.point(self.knife(hand, mcp, spin), self.kp.ring)
		best = 1e9
		for name, length in (("IndexBase", self.base_len), ("IndexBout", 0.23)):
			m = pieces[name]
			a, d = m[:3, 3], -m[:3, 1]
			s = min(max(float((c - a) @ d), 0.0), length)
			best = min(best, float(np.linalg.norm(c - (a + d * s))))
		return best


def shot_parts(hand, hand_m, lower, mcp=None, pip=None, spin=0.0, thumb=0.0, curl=1.0):
	"""Cette méthode permet de donner les pièces d'une vue (12 composantes, repère caméra) : couteau, avant-bras, bras et
	main, la main ayant le repère `hand_m` (celui du couteau quand il est tenu dans la prise du repos)."""
	parts = {k: bp.cf_list(v) for k, v in hand.pieces(hand_m, mcp, pip, thumb, curl).items()}
	parts["Knife"] = bp.cf_list(hand.knife(hand_m, mcp, spin))
	parts["RightLowerArm"] = parts["Manchette"] = bp.cf_list(lower)
	end, d = pf.fist_end(lower), lower[:3, 1]  # bras dans l'axe de l'avant-bras, comme chain_fit.Chain.parts
	upper = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)["RightUpperArm"].copy()
	upper[:3, :3] = lower[:3, :3]
	parts["RightUpperArm"] = bp.cf_list(upper)
	return parts


def shots(hand_json, color, out, specs):
	"""Cette méthode permet d'écrire les vues à rendre (hand_preview.py ou Studio), voir l'en-tête pour la syntaxe."""
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	hand = Hand(hand_json, kp)
	res = []
	for spec in specs:
		name, rest = spec.split("=", 1)
		if rest.startswith("pose:"):
			d = json.load(open(rest[5:], encoding="utf-8"))
			hand_m, lower = bp.cf_matrix(d["hand"]), bp.cf_matrix(d["lower"])
			joints = {k: d[k] for k in ("mcp", "pip", "spin", "thumb", "curl") if k in d}
		else:
			bits = rest.split("@")
			data = json.load(open(bits[0], encoding="utf-8"))
			hand_m, lower = bp.cf_matrix(data["knives"][bits[1]]), bp.cf_matrix(data["lowers"][bits[1]])
			joints = {k: float(v) for k, v in (b.split("=") for b in bits[2:])}
		parts = shot_parts(hand, hand_m, lower, **joints)
		if name.endswith("_sansmain"):  # état livré en S2 : avant-bras entier, sans main
			parts = {"Knife": parts["Knife"], "RightLowerArmFull": parts["RightLowerArm"]}
		res.append({"name": name, "parts": parts})
	json.dump({"hand": hand_json, "variant": "B", "color": color, "shots": res}, open(out, "w", encoding="utf-8"))
	print(out, len(res))


def studio_frames(shots_paths, out):
	"""Cette méthode permet d'écrire le JSON servi à hand_render.luau : maillages de la main (triangles recentrés sur leur
	boîte, Studio centre une MeshPart sur la sienne, et normales par coin) et, par vue, les CFrames des pièces (avant-bras
	raccourci de la coupe, pièces de la main décalées du centre de leur boîte) et la couleur du gant."""
	res = {}
	for path in shots_paths:
		spec = json.load(open(path, encoding="utf-8"))
		data = json.load(open(spec["hand"], encoding="utf-8"))
		cut = data.get("forearm_cut", 0.0)
		if "__mesh" not in res:
			meshes = {}
			for name, tris in data["variants"]["B"].items():
				t = np.array(tris, dtype=float)
				lo, hi = t.reshape(-1, 3).min(0), t.reshape(-1, 3).max(0)
				c = (lo + hi) / 2
				n = np.array(data["normals"]["B"][name], dtype=float)
				meshes[name] = {"v": (t - c).round(5).reshape(-1).tolist(), "n": n.round(4).reshape(-1).tolist(), "c": c.tolist()}
			res["__mesh"] = meshes
		centers = {k: np.array(m["c"]) for k, m in res["__mesh"].items()}
		for shot in spec["shots"]:
			frame = {"__color": list(COLORS[spec.get("color", "C1")])}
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


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "shots":
		shots(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
	elif cmd == "studio":
		studio_frames(sys.argv[3:], sys.argv[2])
