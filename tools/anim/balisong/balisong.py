# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy"]
# ///
"""Pistes du balisong d'après le Butterfly de CS:GO (#725, T2) : Equip, Inspect, tailles 1 et 2. Écrit les .rbxm finaux.

Usage (racine du worktree) : uv run tools/anim/balisong/balisong.py <dossier source> <dossier de sortie> [Equip Inspect Shoot Shoot2]
Dossier source : Balisong_BalB.rbxm, M9_Idle/Shoot/Shoot2.rbxm, Bal_Equip.rbxm et poses.json (viewer/poses.mjs, 240 i/s).
"""

import json
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import attacks  # noqa: E402
import equip  # noqa: E402
import inspect_fit  # noqa: E402
import rig  # noqa: E402

NAMES = {"Equip": "Bal_Equip", "Inspect": "Bal_Inspect", "Shoot": "Bal_Shoot", "Shoot2": "Bal_Shoot2"}
ANGLE, CENTRE, AHEAD = 55.0, (0.42, 0.0, 1.65), 0.75  # prise en travers : cf. docs/animations.md


def main():
	source, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
	wanted = sys.argv[3:] or list(NAMES)
	os.makedirs(out, exist_ok=True)
	old = json.load(open(os.path.join(source, "poses.json")))["tracks"]
	f = old["Idle"]["frames"][0]
	home = rig.mat(f["Handle"])
	idle = rig.inv(home) @ rig.mat(f["RightLowerArm"])
	bent = rig.inv(rig.mat(f["RightLowerArm"])) @ rig.mat(f["RightUpperArm"])
	across = rig.weld(ANGLE, CENTRE, AHEAD, idle)
	hand = rig.inv(rig.mat(f["RightHand"])) @ home
	ctx = {"home": home, "idle": idle, "across": across, "bent": bent, "hand": rig.inv(hand), "old": old}
	makers = {"Equip": equip.keys, "Inspect": inspect_fit.keys, "Shoot": attacks.first, "Shoot2": attacks.second}
	poses = {}
	for name in wanted:
		keys = makers[name](ctx)
		bad = {}
		for k in keys:
			for d in rig.arm_defects(rig.mat(k["parts"]["RightLowerArm"]), rig.mat(k["parts"]["RightUpperArm"])):
				bad.setdefault(d, []).append(round(k["t"], 3))
		print(name, "défauts de cadrage :", {d: (len(v), v[0], v[-1]) for d, v in bad.items()} or "aucun")
		poses[name] = {"name": NAMES[name], "keys": keys}
	path = os.path.join(out, "keys.json")
	json.dump(poses, open(path, "w"))
	run = ["lune", "run", os.path.join(HERE, "write_track.luau"), os.path.join(source, "Balisong_BalB.rbxm"), os.path.join(source, "Bal_Equip.rbxm"), path, out]
	r = subprocess.run([a.replace("\\", "/") for a in run], capture_output=True, text=True, encoding="utf-8")
	print(r.stdout, r.stderr)
	if r.returncode:
		raise SystemExit(r.returncode)


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	main()
