# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Intégration de la main gantée dans le viewmodel du Karambit (#695, S4) : rig au repos (pièces de la main et Motor6D)
et pistes au format de make_rbxm.luau, puis contrôle des pistes telles que Roblox les joue (interpolation des joints).

  uv run assets/karambit_viewmodel/hand_export.py rig <hand.json> <sortie_rig_main.json>
  uv run assets/karambit_viewmodel/hand_export.py anim <rig_main.json> <hand.json> <Piste> <poses.json> <dossier_sortie>
  uv run assets/karambit_viewmodel/hand_export.py check <rig_main.json> <hand.json> <Piste> <poses.json> <anim.json> <vues.json>
  (RIG et KNIFE_POINTS en variables d'environnement, comme chain_fit.py ; RIG = rig du viewmodel au repos, sans la main)

Rig : les pièces de la main (MeshParts centrées sur leur boîte, comme Studio les crée) vont dans le modèle `RightArm`
(exclu du modèle 3P par WeaponThirdPerson). Chaque Motor6D a son repère d'articulation au repos J (repère de la pièce
enfant) : C0 = Part0⁻¹·J, C1 = Part1⁻¹·J, si bien qu'une charnière de doigt est une rotation pure autour de Z. Le
couteau est porté par la première phalange de l'index (`Handle`, Part0 = IndexBase), repère à l'anneau, Z sur l'axe de
l'anneau : entre deux clés, Roblox fait tourner le couteau autour du doigt, l'anneau reste enfilé. L'avant-bras visible
est raccourci de la coupe de la manchette (`forearm_cut`), ses Motor6D gardent leurs repères (pistes inchangées).

Pistes : une clé par image (30 i/s) plus les clés intermédiaires des relevés (`keys_extra`), Transform = C0⁻¹·Part0⁻¹·
Part1·C1. Attaques depuis chain_fit.py (poing fermé, pouce replié), Equip et Inspect depuis hand_fit.py.
"""

import importlib.util
import json
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 30
HAND_TRACKS = ("Equip", "Inspect")  # pistes ajustées avec la main (hand_fit.py) ; les autres viennent de chain_fit.py
# Marqueurs (s depuis le début de la piste), repris des pistes précédentes (build_anims.py) : son de sortie, instant du
# coup (« Stab Sound », WeaponSystem résout l'impact à ce marqueur).
MARKERS = {
	"Equip": [("Equip Sound", 0.05)],
	"Shoot": [("Stab Sound", 0.10)],
	"Shoot2": [("Stab Sound", 0.10)],
	"Stab": [("Stab Sound", 0.07)],
	"Inspect": [("Equip Sound", 0.10)],
}
GLOVE = ("Main", "Doigts", "DoigtsBout", "IndexBase", "IndexBout", "Pouce")
# Motor6D ajoutés : nom, Part0, Part1 (repère d'articulation = pièce enfant, sauf Handle : anneau)
NEW_MOTORS = (
	("ManchetteJoint", "RightLowerArm", "Manchette"),
	("MainJoint", "RightHand", "Main"),
	("IndexBaseJoint", "Main", "IndexBase"),
	("IndexBoutJoint", "IndexBase", "IndexBout"),
	("DoigtsJoint", "Main", "Doigts"),
	("DoigtsBoutJoint", "Doigts", "DoigtsBout"),
	("PouceJoint", "Main", "Pouce"),
	("Handle", "IndexBase", "Handle"),
)
# Poses de la piste (nom de la pièce animée → pièce parente) ; Manchette reste fixe sur l'avant-bras
PARENTS = {
	"FakeCamera": "HumanoidRootPart",
	"RightUpperArm": "FakeCamera",
	"RightLowerArm": "RightUpperArm",
	"RightHand": "RightLowerArm",
	"Main": "RightHand",
	"IndexBase": "Main",
	"IndexBout": "IndexBase",
	"Doigts": "Main",
	"DoigtsBout": "Doigts",
	"Pouce": "Main",
	"Handle": "IndexBase",
}
JOINT_OF = {"RightUpperArm": "RightShoulder", "RightLowerArm": "RightElbow", "RightHand": "RightWrist", "FakeCamera": "FakeCamera"}
JOINT_OF.update({p1: name for name, _, p1 in NEW_MOTORS})


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


hr = _load("hand_rig")
pf, bp = hr.pf, hr.bp
inv = np.linalg.inv


def trans(v):
	"""Cette méthode permet de donner la matrice 4×4 d'une translation."""
	return hr.trans(np.asarray(v, dtype=float))


def mesh_boxes(hand_json):
	"""Cette méthode permet de lire le centre et la taille de la boîte de chaque maillage de la main (repère de sa pièce)."""
	data = json.load(open(hand_json, encoding="utf-8"))
	out = {}
	for name, tris in data["variants"]["B"].items():
		pts = np.array(tris, dtype=float).reshape(-1, 3)
		lo, hi = pts.min(0), pts.max(0)
		out[name] = ((lo + hi) / 2, hi - lo)
	return out, float(data["forearm_cut"])


def ring_frame(kp):
	"""Cette méthode permet de donner le repère de l'anneau dans celui de la Handle : origine au centre, Z sur l'axe."""
	return bp.frame(hr.arc(np.array([0.0, 0.0, 1.0]), kp.axis), kp.ring)


class HandRig:
	"""Cette classe permet de porter le rig du viewmodel avec la main : pièces au repos (centrées) et Motor6D."""

	def __init__(self, rig_main_path):
		"""Cette méthode permet de relire le rig écrit par la commande `rig`."""
		d = json.load(open(rig_main_path, encoding="utf-8"))
		self.parts = {k: bp.cf_matrix(v["cf"]) for k, v in d["parts"].items()}
		self.motors = {m["name"]: (m["p0"], m["p1"], bp.cf_matrix(m["c0"]), bp.cf_matrix(m["c1"])) for m in d["motors"]}
		self.centres = {k: np.array(v) for k, v in d["centres"].items()}
		self.cut = d["cut"]

	def placed(self, pieces, knife, lower):
		"""Cette méthode permet de donner les CFrames des pièces du viewmodel (centrées comme dans Studio) pour une pose :
		pièces de la main (repères de hand_rig), couteau, avant-bras complet (repère de chain_fit)."""
		end, d = pf.fist_end(lower), lower[:3, 1]
		upper = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)["RightUpperArm"].copy()
		upper[:3, :3] = lower[:3, :3]
		hand = lower.copy()
		hand[:3, 3] = end + d * bp.HAND_SIZE / 2
		out = {"FakeCamera": self.parts["FakeCamera"], "RightUpperArm": upper, "RightHand": hand, "Handle": knife}
		out["RightLowerArm"] = lower @ trans([0.0, self.cut / 2, 0.0])
		out["Manchette"] = lower @ trans(self.centres["Manchette"])
		for name in GLOVE:
			out[name] = pieces[name] @ trans(self.centres[name])
		return out

	def transforms(self, placed):
		"""Cette méthode permet de donner le Transform de chaque Motor6D animé pour des pièces placées."""
		out = {}
		for p1, joint in JOINT_OF.items():
			if p1 not in PARENTS:
				continue
			p0, _, c0, c1 = self.motors[joint]
			base = self.parts["HumanoidRootPart"] if p0 == "HumanoidRootPart" else placed[p0]
			out[p1] = inv(c0) @ inv(base) @ placed[p1] @ c1
		return out

	def forward(self, tf):
		"""Cette méthode permet de recomposer les pièces depuis les Transform, le long des Motor6D (comme Roblox)."""
		out = {"HumanoidRootPart": self.parts["HumanoidRootPart"]}
		todo = list(PARENTS)
		while todo:
			for p1 in list(todo):
				p0 = PARENTS[p1]
				if p0 in out:
					_, _, c0, c1 = self.motors[JOINT_OF[p1]]
					out[p1] = out[p0] @ c0 @ tf.get(p1, np.eye(4)) @ inv(c1)
					todo.remove(p1)
		_, _, c0, c1 = self.motors["ManchetteJoint"]
		out["Manchette"] = out["RightLowerArm"] @ c0 @ inv(c1)
		return out

	def pieces_of(self, placed):
		"""Cette méthode permet de revenir aux repères de hand_rig (pièces non centrées, couteau, avant-bras complet)."""
		parts = {name: placed[name] @ trans(-self.centres[name]) for name in GLOVE}
		lower = placed["RightLowerArm"] @ trans([0.0, -self.cut / 2, 0.0])
		parts["Knife"] = placed["Handle"]
		parts["RightLowerArm"] = parts["Manchette"] = lower
		parts["RightUpperArm"] = placed["RightUpperArm"]
		return {k: bp.cf_list(v) for k, v in parts.items()}


def build_rig(hand_json, out):
	"""Cette méthode permet d'écrire le rig avec la main : pièces au repos (repère caméra, centrées), tailles, Motor6D
	(nouveaux et ceux de l'avant-bras recalés sur sa pièce raccourcie), centres des maillages."""
	rig = json.load(open(os.environ["RIG"], encoding="utf-8"))
	old = {k: bp.cf_matrix(v["cf"]) for k, v in rig["parts"].items()}
	motors = {m["name"]: m for m in rig["motors"]}
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	hand = hr.Hand(hand_json, kp)
	boxes, cut = mesh_boxes(hand_json)
	knife, lower = old["Handle"], old["RightLowerArm"]
	pieces = hand.pieces(knife)
	centres = {k: c for k, (c, _) in boxes.items()}
	tmp = HandRig.__new__(HandRig)
	tmp.parts, tmp.centres, tmp.cut = old, centres, cut
	placed = tmp.placed(pieces, knife, lower)
	# le repos du rig doit être celui des pistes : main invisible au même endroit ; le bras (hors champ) est reposé dans
	# l'axe de l'avant-bras comme chain_fit.Chain.parts, sinon il sauterait au retour au repos en fin de piste
	err = float(np.abs(placed["RightHand"] - old["RightHand"]).max())
	assert err < 2e-3, f"RightHand : repos du rig ≠ repos des pistes ({err:.4f})"
	print(f"bras au repos reposé dans l'axe de l'avant-bras : {float(np.linalg.norm(placed['RightUpperArm'][:3, 3] - old['RightUpperArm'][:3, 3])):.3f} stud")
	sizes = {name: boxes[name][1] for name in GLOVE + ("Manchette",)}
	la_size = list(rig["parts"]["RightLowerArm"]["size"])
	la_size[1] -= cut
	sizes["RightLowerArm"] = np.array(la_size)
	new_parts = {name: placed[name] for name in GLOVE + ("Manchette", "RightLowerArm", "RightUpperArm")}
	parts = dict(old)
	parts.update(new_parts)
	out_motors = []
	for name in ("RightShoulder", "RightElbow", "RightWrist"):  # mêmes repères d'articulation, pièces déplacées
		m = dict(motors[name])
		for key, part in (("c0", m["p0"]), ("c1", m["p1"])):
			if part in ("RightUpperArm", "RightLowerArm"):
				m[key] = bp.cf_list(inv(new_parts[part]) @ old[part] @ bp.cf_matrix(m[key]))
		out_motors.append(m)
	joint_frames = {p1: (pieces[p1] if p1 in GLOVE else lower) for _, _, p1 in NEW_MOTORS if p1 != "Handle"}
	joint_frames["Handle"] = knife @ ring_frame(kp)
	for name, p0, p1 in NEW_MOTORS:
		j = joint_frames[p1]
		out_motors.append({"name": name, "p0": p0, "p1": p1, "c0": bp.cf_list(inv(parts[p0]) @ j), "c1": bp.cf_list(inv(parts[p1]) @ j)})
	kept = [m for m in rig["motors"] if m["name"] not in {x["name"] for x in out_motors}]
	res = {
		"cut": cut,
		"centres": {k: v.tolist() for k, v in centres.items()},
		"parts": {k: {"cf": bp.cf_list(v), **({"size": sizes[k].tolist()} if k in sizes else {"size": rig["parts"][k]["size"]})} for k, v in parts.items()},
		"new_parts": sorted(new_parts),
		"motors": kept + out_motors,
		"changed_motors": [m["name"] for m in out_motors],
	}
	json.dump(res, open(out, "w", encoding="utf-8"), indent=1)
	hr_ = HandRig(out)
	tf = hr_.transforms(hr_.placed(pieces, knife, lower))
	worst = max(float(np.abs(t - np.eye(4)).max()) for t in tf.values())
	print(out, f"Transform au repos : écart max à l'identité {worst:.1e}")


def track_poses(name, hand_json, poses_path):
	"""Cette méthode permet de donner les clés d'une piste : temps (s), puis par clé les pièces de la main, le couteau et
	l'avant-bras, et un échantillonneur des mêmes courbes à un temps quelconque (contrôle entre deux clés)."""
	d = json.load(open(poses_path, encoding="utf-8"))
	if name in HAND_TRACKS:
		hf = _load("hand_fit")
		ht = hf.HandTrack(name, hand_json, d["sign"])
		x = np.array(d["x"])
		t0 = float(ht.t[0])

		def sample(ts):
			"""Cette méthode permet d'échantillonner la piste de hand_fit aux images `ts` (numéros de la réf.)."""
			return [(q["pieces"], q["knife"], q["lower"]) for q in ht.poses(x, np.asarray(ts, dtype=float))]

		frames = ht.t.tolist()
		extra = []
	else:
		cf = _load("chain_fit")
		chain = cf.Chain(os.environ["RIG"], os.environ["KNIFE_POINTS"])
		f = cf.Fit(chain, cf.load_track(name))
		assert f.knots.tolist() == d["knots"], f"{name} : relevés changés depuis l'ajustement livré"
		x = np.array(d["x"])
		hand = hr.Hand(hand_json, pf.Knife(os.environ["KNIFE_POINTS"]))
		t0 = 0.0

		def sample(ts):
			"""Cette méthode permet d'échantillonner la piste de chain_fit (poing fermé, pouce replié) aux images `ts`."""
			_, poses = f.poses(x, np.asarray(ts, dtype=float))
			return [(hand.pieces(k), k, lo) for k, lo in poses]

		frames = list(range(f.n))
		extra = [float(k) for k in f.track.get("keys_extra", [])]
	keys = sorted(set(float(v) for v in frames) | set(extra))
	return keys, t0, sample


def export_anim(rig_main, hand_json, name, poses_path, out_dir):
	"""Cette méthode permet d'écrire anim_<Piste>.json (format de make_rbxm.luau) : une clé par image et par clé
	intermédiaire, Transform de chaque Motor6D animé, marqueurs."""
	rig = HandRig(rig_main)
	keys, t0, sample = track_poses(name, hand_json, poses_path)
	frames = []
	for k, (pieces, knife, lower) in zip(keys, sample(keys)):
		tf = rig.transforms(rig.placed(pieces, knife, lower))
		frames.append({"t": round((k - t0) / FPS, 5), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	data = {"name": name, "loop": False, "frames": frames, "markers": [{"name": n, "t": t} for n, t in MARKERS[name]], "parents": PARENTS}
	os.makedirs(out_dir, exist_ok=True)
	path = os.path.join(out_dir, f"anim_{name}.json")
	json.dump(data, open(path, "w", encoding="utf-8"))
	print(path, f"{len(frames)} clés, durée {frames[-1]['t']:.3f} s")


def roblox_at(rig, frames, t):
	"""Cette méthode permet de donner les Transform joués par Roblox au temps `t` : entre deux clés, position linéaire et
	rotation par le plus court chemin, joint par joint (Pose en Linear)."""
	times = [f["t"] for f in frames]
	j = max(0, min(len(times) - 2, int(np.searchsorted(times, t, side="right")) - 1))
	u = min(max((t - times[j]) / (times[j + 1] - times[j]), 0.0), 1.0)
	out = {}
	for p in frames[j]["poses"]:
		a, b = bp.cf_matrix(frames[j]["poses"][p]), bp.cf_matrix(frames[j + 1]["poses"][p])
		rot = Slerp([0.0, 1.0], Rotation.from_matrix(np.stack([a[:3, :3], b[:3, :3]])))([u]).as_matrix()[0]
		out[p] = bp.frame(rot, a[:3, 3] * (1 - u) + b[:3, 3] * u)
	return out


def check(rig_main, hand_json, name, poses_path, anim_path, shots_out):
	"""Cette méthode permet de contrôler une piste exportée : aux clés, pièces recomposées = pièces ajustées ; entre les
	clés (4 sous-images), écart de ce que joue Roblox à nos courbes (anneau, pointe, bout de l'index), anneau sur l'index ;
	écrit les vues des sous-images pour hand_collide.py (contacts couteau / main)."""
	rig = HandRig(rig_main)
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	hand = hr.Hand(hand_json, kp)
	anim = json.load(open(anim_path, encoding="utf-8"))
	keys, t0, sample = track_poses(name, hand_json, poses_path)
	n = int(round(anim["frames"][-1]["t"] * FPS))
	subs = np.linspace(0, n, n * 4 + 1)
	truth = sample(subs + t0)
	worst_key, worst_sub, worst_ring, shots = 0.0, (0.0, 0.0), 0.0, []
	key_set = {round((k - t0) * 4) for k in keys}
	for q, (s, (pieces, knife, lower)) in enumerate(zip(subs, truth)):
		tf = roblox_at(rig, anim["frames"], s / FPS)
		played = rig.forward(tf)
		want = rig.placed(pieces, knife, lower)
		pts = {"ring": kp.ring, "tip": kp.tip}
		err = max(float(np.linalg.norm(bp.point(played["Handle"], v) - bp.point(want["Handle"], v))) for v in pts.values())
		tip_i = np.array([0.0, -0.23, 0.0]) - rig.centres["IndexBout"]
		err = max(err, float(np.linalg.norm(bp.point(played["IndexBout"], tip_i) - bp.point(want["IndexBout"], tip_i))))
		px = max(float(np.linalg.norm(bp.project(bp.point(played["Handle"], v)) - bp.project(bp.point(want["Handle"], v)))) * 1280 for v in pts.values())
		if q in key_set:
			worst_key = max(worst_key, err)
		elif err > worst_sub[0]:
			worst_sub = (err, px, s)
		ip = played["IndexBase"] @ trans(-rig.centres["IndexBase"])
		ring = bp.point(played["Handle"], kp.ring)
		best = 1e9
		for m, length in ((ip, hand.base_len), (played["IndexBout"] @ trans(-rig.centres["IndexBout"]), 0.23)):
			a, dv = m[:3, 3], -m[:3, 1]
			best = min(best, float(np.linalg.norm(ring - (a + dv * min(max(float((ring - a) @ dv), 0.0), length)))))
		opened = float(np.degrees(Rotation.from_matrix(tf["IndexBase"][:3, :3]).magnitude()))  # 0 poing fermé, 90 tendu
		if opened < 45:  # index replié : l'anneau entoure la première phalange par construction, mesure sans objet
			best = 0.0
		worst_ring = max(worst_ring, best)
		shots.append({"name": f"r_{q:04d}", "t": float(s), "mcp": hand.fist_mcp - opened, "parts": rig.pieces_of(played)})
	json.dump({"hand": hand_json, "variant": "B", "color": "C2", "shots": shots}, open(shots_out, "w"))
	print(f"{name} : clés recomposées, écart max {worst_key:.1e} stud ; entre les clés (Roblox / nos courbes) {worst_sub[0]:.3f} stud, {worst_sub[1]:.1f} px, image {worst_sub[2]:.2f} ; anneau / index {worst_ring:.3f} stud")


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "rig":
		build_rig(sys.argv[2], sys.argv[3])
	elif cmd == "anim":
		export_anim(*sys.argv[2:7])
	elif cmd == "check":
		check(*sys.argv[2:8])
