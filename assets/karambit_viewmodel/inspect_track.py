# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Inspect et Equip du Karambit en prise E centrée (#695, reprise S2).

Inspect : les deux tours du couteau autour de l'index (images 5 à 20 et 207 à 224) sont joués plus près de la place de
la tenue (la position du couteau est rapprochée de celle de la tenue, de la part COMPRESS, le geste du tour lui-même
gardé), puis la montée validée en R1b (orientation de la réf. à la fermeture, un seul tour de poignet jusqu'à la
tenue A), la tenue A (prise E centrée, bras tourné de −5° autour du manche), la sortie et le retour au repos E centrée.
Equip : mouvement publié inchangé ; le bras garde sa trajectoire publiée pendant le tour, puis passe à la prise E
centrée (poignet qui garde la direction publiée et la coupe hors du cadre) et finit au repos E centrée.

  uv run assets/karambit_viewmodel/inspect_track.py inspect <frames_poses.json> <tenue_A_ref.json> <fit_montee_debut/ref_fit.json> <sortie>
  uv run assets/karambit_viewmodel/inspect_track.py equip <sortie>
  uv run assets/karambit_viewmodel/inspect_track.py idle <sortie>   (Idle : repos E centrée tenu, en boucle, 1 s)
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


ae = _load("attack_exit")
gv, gc_mod, at, jf = ae.gv, ae.gc_mod, ae.at, ae.jf
ea, af, pf, bp = gv.ea, gv.af, gv.pf, gv.bp
smooth = ae.smooth
COMPRESS = float(os.environ.get("INSPECT_COMPRESS", "0.35"))  # part de l'écart à la tenue gardée pendant les tours
# fenêtres (images de la piste) : rampe d'entrée de la compression, plein, rampe de sortie
TOUR1 = (3.0, 8.0, 27.0, 36.0)
TOUR2 = (199.0, 205.0, 224.0, 230.0)
HOLD_ROT = -5.0  # bras tourné autour du manche à la tenue A (R2)
SLEEVE = [(20, 45.0), (24, 45.0), (27, 43.0), (60, 43.0)]  # angle de la manche de la réf. pendant la montée


def window(t, w):
	"""Cette méthode permet de donner le poids (0 à 1) d'une fenêtre (entrée, plein, fin du plein, sortie) à l'instant t."""
	a, b, c, d = w
	if t <= a or t >= d:
		return 0.0
	if t < b:
		return smooth((t - a) / (b - a))
	if t <= c:
		return 1.0
	return 1.0 - smooth((t - c) / (d - c))


def follow_wrist(rig, grip, track, ts, init=(0.0, 0.0)):
	"""Cette méthode permet de trouver, quart d'image après quart d'image, le pli et la déviation du poignet (prise E
	centrée) qui gardent l'avant-bras dans la direction publiée, avec coude et coupe hors du cadre."""
	x = np.array(init, float)
	out = []
	for t in ts:
		k, lo_pub = gv.played(rig, track, t)
		want = lo_pub[:3, 1]

		def res(v, k=k, want=want, prev=x.copy()):
			"""Cette méthode permet de mesurer l'écart à la direction publiée, la coupe dans le cadre et le saut de poignet."""
			lo = ae.wrist_lower(k, grip, (v[0], v[1], ae.REST_WRIST[2], ae.REST_WRIST[3]))
			return np.r_[(lo[:3, 1] - want) * 10.0, jf.frame_penalty(lo) * ae.CUT_WEIGHT, (v - prev) * 0.05, v * 0.002]

		x = least_squares(res, x, bounds=([-ae.PLI_LIMIT, -ae.DEV_LIMIT], [ae.PLI_LIMIT, ae.DEV_LIMIT]), diff_step=1e-3).x
		out.append(x.copy())
	return np.array(out)


def inspect_model(poses_json, a_ref_json, fit26_json):
	"""Cette méthode permet de donner la fonction t → (couteau, avant-bras) de l'Inspect (voir l'en-tête)."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	poses = json.load(open(poses_json, encoding="utf-8"))
	k_a, lo_a = bp.cf_matrix(poses["tenue_A_Ec_rot"]["Handle"]), bp.cf_matrix(poses["tenue_A_Ec_rot"]["RightLowerArm"])
	arm_rel = np.linalg.inv(k_a) @ lo_a  # avant-bras dans le repère du couteau à la tenue (E centrée tournée de −5°)
	ref = json.load(open(a_ref_json, encoding="utf-8"))
	corr = np.linalg.inv(bp.cf_matrix(ref["optimum_cf"])) @ bp.cf_matrix(ref["cf"])
	fit = json.load(open(fit26_json, encoding="utf-8"))
	r_start = (bp.cf_matrix(fit["26"]["solutions"][0]["cf"]) @ corr)[:3, :3]
	k100 = gv.played(rig, "Inspect", gv.INSPECT_FRAME)[0]
	hold = np.linalg.inv(k100) @ k_a
	h_pos = k_a[:3, 3]
	k_rest = gv.played(rig, "Inspect", 235)[0]
	lo_rest = ae.wrist_lower(k_rest, grip, ae.REST_WRIST)
	catch, turn, arm_blend, montee_end = 20.0, (22.0, 46.0), (16.0, 24.0), 52.0

	def offset(t):
		"""Cette méthode permet de donner la translation qui rapproche le couteau de la tenue pendant les tours."""
		k = gv.played(rig, "Inspect", t)[0]
		w = max(window(t, TOUR1), window(t, TOUR2))
		return (h_pos - k[:3, 3]) * (1 - COMPRESS) * w

	def toured(t):
		"""Cette méthode permet de donner couteau et avant-bras publiés, rapprochés de la tenue (même translation)."""
		k, lo = gv.played(rig, "Inspect", t)
		d = offset(t)
		k, lo = k.copy(), lo.copy()
		k[:3, 3] += d
		lo[:3, 3] += d
		return k, lo

	def knife_montee(t):
		"""Cette méthode permet de donner le couteau de la montée (R1b) : orientation de la réf. à la fermeture, un seul
		tour de poignet jusqu'à la tenue, position qui glisse de la piste rapprochée vers la tenue."""
		tt = max(t, catch)
		k_cur = toured(tt)[0]
		target = gv.played(rig, "Inspect", tt)[0] @ hold
		w_turn = smooth((tt - turn[0]) / (turn[1] - turn[0]))
		r = gv.blend_pose(bp.frame(r_start, np.zeros(3)), bp.frame(target[:3, :3], np.zeros(3)), w_turn)[:3, :3]
		w_pos = smooth((tt - catch) / (turn[1] - catch))
		return bp.frame(r, k_cur[:3, 3] + (target[:3, 3] - k_cur[:3, 3]) * w_pos)

	# pli du poignet sur la montée : manche à l'angle de la réf. (45°, puis 43°), coupe hors du cadre, sans saut, rendu
	# à la tenue (−5°) à la fin du tour de poignet
	ts = np.arange(catch, turn[1] + 1e-9, 1.0)
	cands = [(float(pl), float(dv)) for pl in range(-60, 16, 5) for dv in (-15.0, -7.5, 0.0)]
	cand = np.array(cands)
	cost = []
	for t in ts:
		k = knife_montee(t)
		want = float(np.interp(t, *zip(*SLEEVE)))
		row = []
		for pl, dv in cands:
			lo = ae.wrist_lower(k, grip, (pl, dv, ae.REST_WRIST[2], ae.REST_WRIST[3]))
			row.append(abs(gv.arm_dir(lo) - want) + 400 * gc_mod.cut_in_frame(lo))
		cost.append(row)
	cost = np.array(cost)
	jump = (np.abs(cand[:, None, 0] - cand[None, :, 0]) + np.abs(cand[:, None, 1] - cand[None, :, 1])) * 6.0
	acc, back = cost[0].copy(), []
	for i in range(1, len(ts)):
		tot = acc[:, None] + jump
		back.append(np.argmin(tot, axis=0))
		acc = tot.min(axis=0) + cost[i]
	acc += (np.abs(cand[:, 0] - HOLD_ROT) + np.abs(cand[:, 1])) * 10
	j = int(np.argmin(acc))
	path = [j]
	for b in reversed(back):
		j = int(b[j])
		path.append(j)
	raw = cand[np.array(path[::-1])]
	ramp = np.array([smooth((t - (turn[1] - 8)) / 8) for t in ts])[:, None]
	raw = raw + (np.array([HOLD_ROT, 0.0]) - raw) * ramp
	from scipy.ndimage import gaussian_filter1d

	plan = np.stack([gaussian_filter1d(raw[:, i], 1.5, mode="nearest") for i in range(2)], 1)
	plan[-1] = (HOLD_ROT, 0.0)
	print("poignet sur la montée (pli, déviation) :", [(int(t), round(float(a), 1), round(float(b), 1)) for t, (a, b) in zip(ts, plan)])

	def montee_arm(t, k):
		"""Cette méthode permet de donner l'avant-bras de la montée (prise E centrée, pli et déviation du plan)."""
		tt = min(max(t, ts[0]), ts[-1])
		pl, dv = (float(np.interp(tt, ts, plan[:, i])) for i in range(2))
		if t > turn[1]:
			pl, dv = HOLD_ROT, 0.0
		return ae.wrist_lower(k, grip, (pl, dv, ae.REST_WRIST[2], ae.REST_WRIST[3]))

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) de l'Inspect à l'instant t (images)."""
		if t < catch:
			k, lo_t = toured(t)
			# entrée : du repos E centrée vers le bras publié (rapproché) pendant la montée de la main (0 → 4)
			lo_e = ae.wrist_lower(k, grip, ae.REST_WRIST)
			lo = gv.blend_pose(lo_e, lo_t, smooth(t / 4.0))
			if t >= arm_blend[0]:  # fin du tour : l'avant-bras rejoint la prise de la montée
				lo = gv.blend_pose(lo, montee_arm(t, knife_montee(t)), smooth((t - arm_blend[0]) / (arm_blend[1] - arm_blend[0])))
			return k, lo
		if t <= montee_end:
			k = knife_montee(t)
			lo = montee_arm(t, k)
			if t < arm_blend[1]:
				lo = gv.blend_pose(toured(t)[1], lo, smooth((t - arm_blend[0]) / (arm_blend[1] - arm_blend[0])))
			return k, lo
		k_cur = gv.played(rig, "Inspect", t)[0]
		k_hold = k_cur @ hold
		lo_hold = k_hold @ arm_rel
		if t <= TOUR2[0]:
			return k_hold, lo_hold
		# second tour et sortie : la piste publiée rapprochée de la tenue, raccordée à la tenue à l'entrée, puis au repos
		k_t, lo_t = toured(t)
		w_in = smooth((t - TOUR2[0]) / (TOUR2[1] - TOUR2[0]))
		k = gv.blend_pose(k_hold, k_t, w_in)
		lo = gv.blend_pose(lo_hold, lo_t, w_in)
		w_out = smooth((t - 226.0) / (235.0 - 226.0))
		lo = gv.blend_pose(lo, ae.wrist_lower(k, grip, ae.REST_WRIST), w_out)
		return k, lo

	return pose, rig


def equip_model():
	"""Cette méthode permet de donner la fonction t → (couteau, avant-bras) de l'Equip (voir l'en-tête)."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	ts = np.arange(10.0, 24.0 + 1e-9, 0.25)
	wts = follow_wrist(rig, grip, "Equip", ts)
	blend = (10.0, 15.0)  # après le tour (images 0 à 12 de la piste), l'avant-bras passe à la prise

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) de l'Equip à l'instant t (images)."""
		k, lo_pub = gv.played(rig, "Equip", t)
		w = np.array([np.interp(max(t, ts[0]), ts, wts[:, i]) for i in range(2)]) * (1 - smooth((t - 20.0) / 4.0))
		lo_g = ae.wrist_lower(k, grip, (w[0], w[1], ae.REST_WRIST[2], ae.REST_WRIST[3]))
		return k, gv.blend_pose(lo_pub, lo_g, smooth((t - blend[0]) / (blend[1] - blend[0])))

	return pose, rig


def idle_model():
	"""Cette méthode permet de donner la pose de l'Idle : le repos E centrée tenu (le rig du viewmodel garde l'ancien repos,
	que le jeu montrerait sinon hors animation)."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	grip, _ = gc_mod.grip_ec(rig)
	k0, _ = gv.rest(rig)

	def pose(t):
		"""Cette méthode permet de donner (couteau, avant-bras) du repos E centrée, quel que soit t."""
		return k0, ae.wrist_lower(k0, grip, ae.REST_WRIST)

	return pose, rig


def export(track, pose, rig, keys, out_dir):
	"""Cette méthode permet d'écrire la piste (format de make_rbxm.luau), ses images de rendu et ses mesures d'écran."""
	os.makedirs(out_dir, exist_ok=True)
	frames = []
	for t in keys:
		k, lo = pose(t)
		tf = rig.transforms(rig.placed(k, lo))
		frames.append({"t": round(t / at.FPS, 6), "poses": {p: bp.cf_list(m) for p, m in tf.items()}})
	anim = {"name": track, "loop": track == "Idle", "frames": frames, "markers": [{"name": n, "t": tt} for n, tt in ea.MARKERS.get(track, [])], "parents": ea.PARENTS}
	path = os.path.join(out_dir, f"anim_{track}.json")
	json.dump(anim, open(path, "w", encoding="utf-8"))
	print(track, len(frames), "clés, durée", frames[-1]["t"], "s, marqueurs", anim["markers"])
	last = int(round(frames[-1]["t"] * at.FPS))
	render = {}
	for i in range(last + 1):
		p = at.played_anim(rig, anim, i)
		render[f"{track}S2_{i:04d}"] = {n: bp.cf_list(p[n]) for n in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
	json.dump(render, open(os.path.join(out_dir, f"frames_{track}.json"), "w", encoding="utf-8"))
	pub = os.path.join(HERE, "retarget", "source", f"anim_{track}.json")
	rows = ae.mesure(track, path, pub if os.path.exists(pub) else None, step=0.5)
	json.dump(rows, open(os.path.join(out_dir, f"ecran_{track}.json"), "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
	if sys.argv[1] == "inspect":
		pose, rig = inspect_model(sys.argv[2], sys.argv[3], sys.argv[4])
		pub = json.load(open(os.path.join(HERE, "retarget", "source", "anim_Inspect.json"), encoding="utf-8"))
		keys = sorted({round(f["t"] * at.FPS, 4) for f in pub["frames"]} | {float(v) for v in range(236)})
		export("Inspect", pose, rig, keys, sys.argv[5])
	elif sys.argv[1] == "idle":
		pose, rig = idle_model()
		export("Idle", pose, rig, [0.0, 30.0], sys.argv[2])
	elif sys.argv[1] == "equip":
		pose, rig = equip_model()
		pub = json.load(open(os.path.join(HERE, "retarget", "source", "anim_Equip.json"), encoding="utf-8"))
		keys = sorted({round(f["t"] * at.FPS, 4) for f in pub["frames"]} | {round(10 + 0.5 * i, 2) for i in range(29)})
		export("Equip", pose, rig, keys, sys.argv[2])
