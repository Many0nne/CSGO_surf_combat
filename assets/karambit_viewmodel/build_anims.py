# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Pistes du karambit (#695, étape 5) : interpole les poses clés de build_poses.py à 30 i/s et écrit
  - <sortie>/frames_anim.json : CFrames des pièces (repère caméra) par image, ids <Piste>_0000, pour le rendu Studio
    (studio_render, RECENTER_HANDLE = false) et tools/anim/side_by_side.py ;
  - <sortie>/anim_<Piste>.json : Transform de chaque Motor6D par image, pour make_rbxm.luau (KeyframeSequence) ;
  - <sortie>/rig_karambit.json : rig cible du viewmodel (C0/C1, pose de repos, échelle du couteau, avant-bras).

Usage : uv run assets/karambit_viewmodel/build_anims.py <rig.json> <sortie> KaBar=<rig_KaBar.json>

Interpolation : couteau = anneau en Catmull-Rom (3D) + rotation en slerp par segment ; bras = coude et épaule en
Catmull-Rom, recalés sur les longueurs des bras fins, poignet accroché à la poignée du couteau interpolé.
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("build_poses", os.path.join(HERE, "build_poses.py"))
bp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bp)

FPS = 30
# Durées mesurées sur la référence (s) : la piste finit au repos.
DURATIONS = {"Equip": 0.70, "Shoot": 0.87, "Shoot2": 0.77, "Stab": 0.97, "Inspect": 7.69}
# Marqueurs : son de sortie (comme le Ka-Bar) et coup (« Stab Sound » = instant où le coup part, cf. WeaponConfig).
MARKERS = {
	"Equip": [("Equip Sound", 0.05)],
	"Shoot": [("Stab Sound", 0.10)],  # taille 1 : balayage au centre (S3), sortie à 0,14
	"Shoot2": [("Stab Sound", 0.10)],  # taille 2 : balayage au centre (T3)
	"Stab": [("Stab Sound", 0.07)],  # crochet : le poing jaillit vers le haut (K3)
	"Inspect": [("Equip Sound", 0.1)],
}
LOWER_PIECE = bp.LOWER_LEN + bp.ARM_WIDTH / 2  # pièce d'avant-bras (déborde d'une demi-section au coude)
UPPER_PIECE = bp.UPPER_LEN + bp.ARM_WIDTH / 2


def quat_of(r):
	"""Cette méthode permet de convertir une rotation 3x3 en quaternion (w, x, y, z)."""
	t = np.trace(r)
	if t > 0:
		s = math.sqrt(t + 1) * 2
		q = [0.25 * s, (r[2, 1] - r[1, 2]) / s, (r[0, 2] - r[2, 0]) / s, (r[1, 0] - r[0, 1]) / s]
	elif r[0, 0] > r[1, 1] and r[0, 0] > r[2, 2]:
		s = math.sqrt(1 + r[0, 0] - r[1, 1] - r[2, 2]) * 2
		q = [(r[2, 1] - r[1, 2]) / s, 0.25 * s, (r[0, 1] + r[1, 0]) / s, (r[0, 2] + r[2, 0]) / s]
	elif r[1, 1] > r[2, 2]:
		s = math.sqrt(1 + r[1, 1] - r[0, 0] - r[2, 2]) * 2
		q = [(r[0, 2] - r[2, 0]) / s, (r[0, 1] + r[1, 0]) / s, 0.25 * s, (r[1, 2] + r[2, 1]) / s]
	else:
		s = math.sqrt(1 + r[2, 2] - r[0, 0] - r[1, 1]) * 2
		q = [(r[1, 0] - r[0, 1]) / s, (r[0, 2] + r[2, 0]) / s, (r[1, 2] + r[2, 1]) / s, 0.25 * s]
	q = np.array(q)
	return q / np.linalg.norm(q)


def mat_of(q):
	"""Cette méthode permet de convertir un quaternion (w, x, y, z) en rotation 3x3."""
	w, x, y, z = q
	return np.array(
		[
			[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
			[2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
			[2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
		]
	)


def slerp(a, b, u):
	"""Cette méthode permet d'interpoler deux quaternions par le plus court chemin."""
	d = float(a @ b)
	if d < 0:
		b, d = -b, -d
	if d > 0.9995:
		q = a + (b - a) * u
		return q / np.linalg.norm(q)
	th = math.acos(d)
	return (math.sin((1 - u) * th) * a + math.sin(u * th) * b) / math.sin(th)


def catmull(points, times, t):
	"""Cette méthode permet de lire une courbe Catmull-Rom (temps non uniformes, tangentes par différences) à l'instant t."""
	n = len(points)
	i = max(0, min(n - 2, int(np.searchsorted(times, t, side="right")) - 1))
	t0, t1 = times[i], times[i + 1]
	h = t1 - t0
	u = (t - t0) / h if h > 0 else 0.0

	def tangent(j):
		a, b = max(j - 1, 0), min(j + 1, n - 1)
		return (points[b] - points[a]) / max(times[b] - times[a], 1e-6)

	m0, m1 = tangent(i) * h, tangent(i + 1) * h
	return (
		(2 * u**3 - 3 * u**2 + 1) * points[i]
		+ (u**3 - 2 * u**2 + u) * m0
		+ (-2 * u**3 + 3 * u**2) * points[i + 1]
		+ (u**3 - u**2) * m1
	), i, u


def keys_of(track, solved, rest_arm, rest_knife):
	"""Cette méthode permet de lister les clés d'une piste (instant, couteau, épaule, coude), repos ajouté en fin de piste."""
	keys = []
	for pid, t, _ in bp.TRACKS[track]["poses"]:
		knife, arm, _ = solved[f"{track}_{pid}"]
		keys.append((t, knife, arm["shoulder"], arm["elbow"]))
	if keys[-1][0] < DURATIONS[track] - 1e-6:
		keys.append((DURATIONS[track], rest_knife, rest_arm["shoulder"], rest_arm["elbow"]))
	return keys


def sample(keys, t):
	"""Cette méthode permet de calculer la pose (pièces en repère caméra) à l'instant t d'une piste."""
	times = np.array([k[0] for k in keys])
	rings = [bp.point(k[1], bp.RING) for k in keys]
	ring, i, u = catmull(rings, times, t)
	q = slerp(quat_of(keys[i][1][:3, :3]), quat_of(keys[i + 1][1][:3, :3]), min(max(u, 0.0), 1.0))
	rot = mat_of(q)
	knife = bp.frame(rot, ring - rot @ bp.RING)
	elbow, _, _ = catmull([k[3] for k in keys], times, t)
	shoulder, _, _ = catmull([k[2] for k in keys], times, t)
	grip = bp.point(knife, bp.GRIP_POINT)
	wrist = grip + bp.unit(elbow - grip) * bp.HAND_SIZE / 2
	elbow = wrist + bp.unit(elbow - wrist) * bp.LOWER_LEN
	shoulder = elbow + bp.unit(shoulder - elbow) * bp.UPPER_LEN
	arm = bp.arm_from_joints(shoulder, elbow, wrist)
	parts = {k: arm[k] for k in ("RightUpperArm", "RightLowerArm", "RightHand")}
	parts["Handle"] = knife
	return parts


def build_rig(rig_path, rest_parts):
	"""Cette méthode permet de calculer le rig cible : C0 du viewmodel (poignet et coude recalés sur l'avant-bras
	allongé), C1 tels que la pose sans animation soit le repos (C1 = Part1⁻¹ · Part0 · C0)."""
	data = json.load(open(rig_path, encoding="utf-8"))
	parts = {k: bp.cf_matrix(v["cf"]) for k, v in data["parts"].items()}
	parts.update(rest_parts)
	motors = []
	for m in data["motors"]:
		c0 = bp.cf_matrix(m["c0"])
		if m["name"] == "RightWrist":
			c0 = np.eye(4)
			c0[1, 3] = -LOWER_PIECE / 2
		if m["name"] == "Handle":
			c0 = np.eye(4)
		c1 = np.linalg.inv(parts[m["p1"]]) @ parts[m["p0"]] @ c0
		motors.append({"name": m["name"], "p0": m["p0"], "p1": m["p1"], "c0": c0, "c1": c1})
	return parts, motors


def main():
	"""Cette méthode permet de construire les cinq pistes et d'écrire les JSON de rendu, d'animation et de rig."""
	rig_path, out = sys.argv[1], sys.argv[2]
	refs = {name: bp.rig_arm_metrics(path) for name, path in (a.split("=", 1) for a in sys.argv[3:])}
	rig = bp.Rig(rig_path)
	solved, _, _, _ = bp.solve_all(rig, refs)
	rest_knife, rest_arm, _ = solved["Equip_E6"]
	rest_parts = {k: rest_arm[k] for k in ("RightUpperArm", "RightLowerArm", "RightHand")}
	rest_parts["Handle"] = rest_knife
	world_rest, motors = build_rig(rig_path, rest_parts)
	animated = [m for m in motors if m["p1"] in ("FakeCamera", "RightUpperArm", "RightLowerArm", "RightHand", "Handle")]
	render = {}
	for track in DURATIONS:
		keys = keys_of(track, solved, rest_arm, rest_knife)
		n = int(round(DURATIONS[track] * FPS))
		frames = []
		for f in range(n + 1):
			t = f / FPS
			parts = sample(keys, t)
			render[f"{track}_{f:04d}"] = {k: bp.cf_list(v) for k, v in parts.items()}
			world = dict(world_rest)
			world.update(parts)
			entry = {}
			for m in animated:
				tr = np.linalg.inv(m["c0"]) @ np.linalg.inv(world[m["p0"]]) @ world[m["p1"]] @ m["c1"]
				entry[m["p1"]] = [round(v, 5) for v in bp.cf_list(tr)]
			frames.append({"t": round(t, 4), "poses": entry})
		data = {
			"name": track,
			"loop": False,
			"frames": frames,
			"markers": [{"name": a, "t": b} for a, b in MARKERS[track]],
			"parents": {m["p1"]: m["p0"] for m in animated},
		}
		json.dump(data, open(os.path.join(out, f"anim_{track}.json"), "w", encoding="utf-8"))
		print(f"{track} : {n + 1} images, {DURATIONS[track]} s, marqueurs {MARKERS[track]}")
	json.dump(render, open(os.path.join(out, "frames_anim.json"), "w", encoding="utf-8"))
	rig_out = {
		"knife_scale": bp.KNIFE_SCALE,
		"lower_piece": LOWER_PIECE,
		"upper_piece": UPPER_PIECE,
		"rest": {k: bp.cf_list(v) for k, v in rest_parts.items()},
		"motors": [{"name": m["name"], "c0": bp.cf_list(m["c0"]), "c1": bp.cf_list(m["c1"])} for m in motors if m["p1"] in rest_parts or m["name"] == "RightShoulder"],
	}
	json.dump(rig_out, open(os.path.join(out, "rig_karambit.json"), "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
	main()
