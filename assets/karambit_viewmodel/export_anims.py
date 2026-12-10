# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Pistes livrées du Karambit (#695, S4b) : le couteau et le bras fin de base, SANS main. La main gantée (hand_*.py)
n'est qu'une aide à l'animation : elle a servi à ajuster les poses, elle n'est jamais livrée ni publiée.

  uv run assets/karambit_viewmodel/export_anims.py rig <sortie_rig.json>
  uv run assets/karambit_viewmodel/export_anims.py anim <rig.json> <hand.json> <Piste> <poses.json> <dossier_sortie>
  uv run assets/karambit_viewmodel/export_anims.py check <rig.json> <hand.json> <Piste> <poses.json> <anim.json> [poses S2]
  (RIG et KNIFE_POINTS en variables d'environnement, comme chain_fit.py ; RIG = rig du viewmodel tel qu'il est publié)

Rig : celui du viewmodel, inchangé (aucune pièce ajoutée, avant-bras à sa longueur), sauf le repère du Motor6D `Handle`
(RightHand → Handle) : placé à l'anneau, Z sur son axe. Entre deux clés, Roblox interpole la position du repère
(l'anneau) et fait tourner le couteau autour de lui par le plus court chemin : pendant les tours (≤ 51° par image),
le couteau tourne autour de l'anneau dans le bon sens. Bras (hors champ) dans l'axe de l'avant-bras, comme chain_fit.

Pistes : une clé par image (30 i/s) plus les clés intermédiaires des relevés (`keys_extra`), Transform = C0⁻¹·Part0⁻¹·
Part1·C1. Attaques depuis chain_fit.py, Equip et Inspect depuis hand_fit.py (couteau seul, la main est ignorée).
"""

import importlib.util
import json
import os
import sys

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation, Slerp

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 30
HAND_TRACKS = ("Equip", "Inspect")  # pistes ajustées avec la main (hand_fit.py) ; les autres viennent de chain_fit.py
REFINE = 0.02  # écart toléré (stud, anneau et pointe) entre ce que joue Roblox entre deux clés et nos courbes
# Marqueurs (s depuis le début de la piste), repris des pistes précédentes (build_anims.py) : son de sortie, instant du
# coup (« Stab Sound », WeaponSystem résout l'impact à ce marqueur).
MARKERS = {
	"Equip": [("Equip Sound", 0.05)],
	"Shoot": [("Stab Sound", 0.10)],
	"Shoot2": [("Stab Sound", 0.10)],
	"Stab": [("Stab Sound", 0.07)],
	"Inspect": [("Equip Sound", 0.10)],
}
# Poses de la piste : pièce animée → pièce parente (Part0 de son Motor6D), et nom du Motor6D
PARENTS = {
	"FakeCamera": "HumanoidRootPart",
	"RightUpperArm": "FakeCamera",
	"RightLowerArm": "RightUpperArm",
	"RightHand": "RightLowerArm",
	"Handle": "RightHand",
}
JOINT_OF = {"FakeCamera": "FakeCamera", "RightUpperArm": "RightShoulder", "RightLowerArm": "RightElbow", "RightHand": "RightWrist", "Handle": "Handle"}


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


hr = _load("hand_rig")
pf, bp = hr.pf, hr.bp
inv = np.linalg.inv


def ring_frame(kp):
	"""Cette méthode permet de donner le repère de l'anneau dans celui de la Handle : origine au centre, Z sur l'axe."""
	return bp.frame(hr.arc(np.array([0.0, 0.0, 1.0]), kp.axis), kp.ring)


class KnifeRig:
	"""Cette classe permet de porter le rig livré : pièces au repos (repère caméra) et Motor6D."""

	def __init__(self, path):
		"""Cette méthode permet de relire le rig écrit par la commande `rig`."""
		d = json.load(open(path, encoding="utf-8"))
		self.parts = {k: bp.cf_matrix(v["cf"]) for k, v in d["parts"].items()}
		self.motors = {m["name"]: (m["p0"], m["p1"], bp.cf_matrix(m["c0"]), bp.cf_matrix(m["c1"])) for m in d["motors"]}

	def placed(self, knife, lower):
		"""Cette méthode permet de donner les pièces du viewmodel pour une pose (couteau, avant-bras de chain_fit) : main
		invisible au bout de l'avant-bras, bras dans l'axe de l'avant-bras (hors champ), comme chain_fit.Chain.parts."""
		end, d = pf.fist_end(lower), lower[:3, 1]
		upper = bp.arm_from_joints(end + d * (bp.LOWER_LEN + bp.UPPER_LEN), end + d * bp.LOWER_LEN, end)["RightUpperArm"].copy()
		upper[:3, :3] = lower[:3, :3]
		hand = lower.copy()
		hand[:3, 3] = end + d * bp.HAND_SIZE / 2
		return {"FakeCamera": self.parts["FakeCamera"], "RightUpperArm": upper, "RightLowerArm": lower, "RightHand": hand, "Handle": knife}

	def transforms(self, placed):
		"""Cette méthode permet de donner le Transform de chaque Motor6D animé pour des pièces placées."""
		out = {}
		for p1, p0 in PARENTS.items():
			_, _, c0, c1 = self.motors[JOINT_OF[p1]]
			base = self.parts["HumanoidRootPart"] if p0 == "HumanoidRootPart" else placed[p0]
			out[p1] = inv(c0) @ inv(base) @ placed[p1] @ c1
		return out

	def forward(self, tf):
		"""Cette méthode permet de recomposer les pièces depuis les Transform, le long des Motor6D (comme Roblox)."""
		out = {"HumanoidRootPart": self.parts["HumanoidRootPart"]}
		for p1, p0 in PARENTS.items():  # ordre du dictionnaire = de la racine vers le couteau
			_, _, c0, c1 = self.motors[JOINT_OF[p1]]
			out[p1] = out[p0] @ c0 @ tf.get(p1, np.eye(4)) @ inv(c1)
		return out


def build_rig(out):
	"""Cette méthode permet d'écrire le rig livré : pièces et Motor6D du viewmodel, repère du Motor6D Handle à l'anneau."""
	rig = json.load(open(os.environ["RIG"], encoding="utf-8"))
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	parts = {k: bp.cf_matrix(v["cf"]) for k, v in rig["parts"].items()}
	motors = []
	for m in rig["motors"]:
		m = dict(m)
		if m["name"] == "Handle":
			assert m["p0"] == "RightHand" and m["p1"] == "Handle", "Motor6D Handle inattendu"
			j = parts["Handle"] @ ring_frame(kp)
			m["c0"], m["c1"] = bp.cf_list(inv(parts["RightHand"]) @ j), bp.cf_list(inv(parts["Handle"]) @ j)
		motors.append(m)
	json.dump({"parts": rig["parts"], "motors": motors, "changed_motors": ["Handle"]}, open(out, "w", encoding="utf-8"), indent=1)
	r = KnifeRig(out)
	worst = float(np.abs(r.forward({})["Handle"] - parts["Handle"]).max())
	print(out, f"repos recomposé : couteau à {worst:.1e} de sa place")


def move_forearm(lower, dp, dr):
	"""Cette méthode permet de déplacer l'avant-bras : bout déplacé de dp, rotation dr (vecteur, rad) autour du bout."""
	end = pf.fist_end(lower)
	rot = Rotation.from_rotvec(dr).as_matrix() @ lower[:3, :3]
	return bp.frame(rot, end + dp + rot[:, 1] * pf.LOWER_PIECE / 2)


def with_arm(name, sample):
	"""Cette méthode permet d'appliquer à un échantillonneur les corrections de l'avant-bras de la piste (arm_fit.py,
	arm/<Piste>.json, interpolées en PCHIP entre les images) ; le couteau n'est pas touché."""
	path = os.path.join(HERE, "arm", f"{name}.json")
	if not os.path.exists(path):
		return sample
	d = json.load(open(path, encoding="utf-8"))
	f = np.array(d["frames"])
	dp, dr = PchipInterpolator(f, np.array(d["dp"])), PchipInterpolator(f, np.array(d["dr"]))

	def corrected(ts):
		"""Cette méthode permet d'échantillonner la piste avec l'avant-bras replacé."""
		return [(k, move_forearm(lo, dp(t), dr(t))) for t, (k, lo) in zip(ts, sample(ts))]

	return corrected


def track_poses(name, hand_json, poses_path, arm=True):
	"""Cette méthode permet de donner les clés d'une piste (numéros d'image), l'image 0 de la piste, et un
	échantillonneur des courbes validées (couteau, avant-bras replacé par arm_fit.py si `arm`) à des images quelconques."""
	keys, t0, sample = _track_poses(name, hand_json, poses_path)
	return keys, t0, (with_arm(name, sample) if arm else sample)


def _track_poses(name, hand_json, poses_path):
	"""Cette méthode permet de donner clés, image 0 et échantillonneur des poses ajustées (couteau, avant-bras de S4b)."""
	d = json.load(open(poses_path, encoding="utf-8"))
	if name in HAND_TRACKS:
		hf = _load("hand_fit")
		ht = hf.HandTrack(name, hand_json, d["sign"])
		x = np.array(d["x"])

		def sample(ts):
			"""Cette méthode permet d'échantillonner la piste de hand_fit (couteau, avant-bras) aux images `ts`."""
			return [(q["knife"], q["lower"]) for q in ht.poses(x, np.asarray(ts, dtype=float))]

		return ht.t.tolist(), float(ht.t[0]), sample
	cf = _load("chain_fit")
	chain = cf.Chain(os.environ["RIG"], os.environ["KNIFE_POINTS"])
	f = cf.Fit(chain, cf.load_track(name))
	assert f.knots.tolist() == d["knots"], f"{name} : relevés changés depuis l'ajustement livré"
	x = np.array(d["x"])

	def sample(ts):
		"""Cette méthode permet d'échantillonner la piste de chain_fit (couteau, avant-bras) aux images `ts`."""
		return list(f.poses(x, np.asarray(ts, dtype=float))[1])

	keys = sorted(set(float(v) for v in range(f.n)) | {float(k) for k in f.track.get("keys_extra", [])})
	return keys, 0.0, sample


def export_anim(rig_path, hand_json, name, poses_path, out_dir):
	"""Cette méthode permet d'écrire anim_<Piste>.json (format de make_rbxm.luau) : une clé par image et par clé
	intermédiaire, Transform de chaque Motor6D animé, marqueurs."""
	rig = KnifeRig(rig_path)
	keys, t0, sample = track_poses(name, hand_json, poses_path)
	kp = pf.Knife(os.environ["KNIFE_POINTS"])

	def make(ks):
		"""Cette méthode permet de construire les clés de la piste aux images `ks`."""
		out = []
		for k, (knife, lower) in zip(ks, sample(ks)):
			tf = rig.transforms(rig.placed(knife, lower))
			out.append({"t": round((k - t0) / FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
		return out

	frames = make(keys)
	if name in HAND_TRACKS:
		# ouvertures, fermetures et tours : le couteau va vite et Roblox interpole en ligne droite entre deux clés ; on
		# ajoute une clé au milieu de chaque intervalle où ce que joue Roblox s'écarte de nos courbes de plus de REFINE,
		# ou bien où le bout de l'avant-bras perd le contact du manche / de l'anneau (sans main, S4c). Les attaques gardent
		# les clés validées en S2 : leur en ajouter les rapproche de nos courbes, mais les éloigne de ce qui a été validé
		# entre les images (0,18 stud sur le Stab).
		af = _load("arm_fit")
		ks = af.KnifeSamples(os.environ["KNIFE_POINTS"])
		for _ in range(4):
			mids = [(a + b) / 2 for a, b in zip(keys, keys[1:])]
			probe = [m + d * (b - a) for a, b, m in zip(keys, keys[1:], mids) for d in (-0.375, -0.25, -0.125, 0.0, 0.125, 0.25, 0.375)]
			bad = set()
			for t, (knife, _) in zip(probe, sample(probe)):
				played = rig.forward(roblox_at(frames, (t - t0) / FPS))
				h = played["Handle"]
				err = max(float(np.linalg.norm(bp.point(h, v) - bp.point(knife, v))) for v in (kp.ring, kp.tip))
				gap = float(af.box_signed(played["RightLowerArm"], np.array([bp.point(h, p) for p in ks.grip])).min())
				if err > REFINE or gap > -0.01:
					bad.add(next(m for a, b, m in zip(keys, keys[1:], mids) if a <= t <= b))
			if not bad:
				break
			keys = sorted(set(keys) | bad)
			frames = make(keys)
	data = {"name": name, "loop": False, "frames": frames, "markers": [{"name": n, "t": t} for n, t in MARKERS[name]], "parents": PARENTS}
	os.makedirs(out_dir, exist_ok=True)
	path = os.path.join(out_dir, f"anim_{name}.json")
	json.dump(data, open(path, "w", encoding="utf-8"))
	print(path, f"{len(frames)} clés, durée {frames[-1]['t']:.3f} s")


def roblox_at(frames, t):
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


def check(rig_path, hand_json, name, poses_path, anim_path, s2_path=None):
	"""Cette méthode permet de contrôler une piste exportée telle que Roblox la joue : aux images, couteau (anneau,
	pointe) et bout de l'avant-bras contre les poses validées ; entre les images (4 sous-images), contre les sous-images
	validées en S2 pour les attaques, contre nos courbes sinon, et sens de rotation du couteau d'une sous-image à l'autre."""
	rig = KnifeRig(rig_path)
	kp = pf.Knife(os.environ["KNIFE_POINTS"])
	anim = json.load(open(anim_path, encoding="utf-8"))
	keys, t0, sample = track_poses(name, hand_json, poses_path)
	n = int(round(anim["frames"][-1]["t"] * FPS))
	subs = np.linspace(0, n, n * 4 + 1)
	truth = sample(subs + t0)
	s2 = json.load(open(s2_path, encoding="utf-8"))["sub"] if s2_path else None
	worst_img, worst_sub, wrong_way, prev = (0.0, 0), (0.0, 0.0, 0.0), [], None
	af = _load("arm_fit")
	ks = af.KnifeSamples(os.environ["KNIFE_POINTS"])
	gaps, blades, off = (-1.0, 0.0), (0.0, 0.0), (0.0, 0.0, 0.0)
	for q, (s, (knife, lower)) in enumerate(zip(subs, truth)):
		played = rig.forward(roblox_at(anim["frames"], s / FPS))
		h = played["Handle"]
		if s2 is not None:
			want = {"ring": np.array(s2["ring"][q]), "tip": np.array(s2["tip"][q])}
		else:
			want = {"ring": bp.point(knife, kp.ring), "tip": bp.point(knife, kp.tip)}
		err = max(float(np.linalg.norm(bp.point(h, kp.ring) - want["ring"])), float(np.linalg.norm(bp.point(h, kp.tip) - want["tip"])))
		arm = float(np.linalg.norm(pf.fist_end(played["RightLowerArm"]) - pf.fist_end(lower)))
		if q % 4 == 0:
			err_k = max(err, arm) if s2 is None else max(float(np.linalg.norm(bp.point(h, kp.ring) - bp.point(knife, kp.ring))), float(np.linalg.norm(bp.point(h, kp.tip) - bp.point(knife, kp.tip))), arm)
			worst_img = max(worst_img, (err_k, int(s)))
		else:
			px = max(float(np.linalg.norm(bp.project(bp.point(h, getattr(kp, k))) - bp.project(want[k]))) * 1280 for k in ("ring", "tip"))
			worst_sub = max(worst_sub, (err, px, float(s)))
		# sans main : le bout de l'avant-bras touche le manche ou l'anneau, la lame reste hors du bras
		g = af.box_signed(played["RightLowerArm"], np.array([bp.point(h, p) for p in ks.grip]))
		b = af.box_signed(played["RightLowerArm"], np.array([bp.point(h, p) for p in ks.blade]))
		gaps = max(gaps, (float(g.min()), float(s)))
		blades = max(blades, (float(max(0.0, -b.min())), float(s)))
		far = af.far_points(played["RightLowerArm"])
		off = max(off, (max(af.inside_frame(p, 16 / 9) for p in far), max(af.inside_frame(p, 21 / 9) for p in far), float(s)))
		# sens du tour : rotation jouée d'une sous-image à l'autre, comparée à celle des courbes validées
		cur = (h[:3, :3], knife[:3, :3])
		if prev is not None:
			played_rv = Rotation.from_matrix(cur[0] @ prev[0].T).as_rotvec()
			want_rv = Rotation.from_matrix(cur[1] @ prev[1].T).as_rotvec()
			if np.linalg.norm(want_rv) > np.radians(3) and float(played_rv @ want_rv) < 0:
				wrong_way.append(float(s))
		prev = cur
	ref = "sous-images validées en S2" if s2 is not None else "nos courbes"
	print(f"{name} : images, couteau / avant-bras {worst_img[0]:.4f} stud (image {worst_img[1]}) ; entre les images, écart aux {ref} {worst_sub[0]:.4f} stud ({worst_sub[1]:.1f} px, image {worst_sub[2]:.2f}) ; rotation à contresens : {wrong_way or 'aucune'}")
	print(f"   sous-images jouées : contact le plus faible {-gaps[0]:+.3f} stud de pénétration (image {gaps[1]:.2f} ; négatif = vide) ; lame dans le bras au plus {blades[0]:.3f} stud (image {blades[1]:.2f}) ; bout du bras dans le cadre 16:9 / 21:9 au plus {off[0]:.3f} / {off[1]:.3f} (image {off[2]:.2f})")


if __name__ == "__main__":
	cmd = sys.argv[1]
	if cmd == "rig":
		build_rig(sys.argv[2])
	elif cmd == "anim":
		export_anim(*sys.argv[2:7])
	elif cmd == "check":
		check(*sys.argv[2:8])
