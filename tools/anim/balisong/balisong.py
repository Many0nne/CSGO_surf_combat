# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy"]
# ///
"""Pistes du balisong d'après le Butterfly de CS:GO (#725, T2) : Equip, Inspect, tailles. L'estoc et le repos sont ceux
d'origine, copiés tels quels. Écrit les .rbxm finaux.

Usage (racine du worktree) : uv run tools/anim/balisong/balisong.py <dossier source> <dossier de sortie> [Equip Inspect Shoot Shoot2 Stab Idle]
Dossier source : Balisong_BalB.rbxm, M9_Idle.rbxm, M9_Stab.rbxm, Bal_Equip.rbxm et poses.json (viewer/poses.mjs, 240 i/s).
"""

import json
import os
import shutil
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import attacks  # noqa: E402
import equip  # noqa: E402
import inspect_fit  # noqa: E402
import rig  # noqa: E402

NAMES = {"Equip": "Bal_Equip", "EquipB": "Bal_Equip", "Inspect": "Bal_Inspect", "Shoot": "Bal_Shoot", "Shoot2": "Bal_Shoot2"}
KEPT = {"Stab": "M9_Stab.rbxm", "Idle": "M9_Idle.rbxm"}  # couteau au milieu de la main : la position voulue par l'utilisateur


def main():
	source, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
	wanted = sys.argv[3:] or [n for n in NAMES if n != "EquipB"] + list(KEPT)  # EquipB : variante, sur demande
	os.makedirs(out, exist_ok=True)
	old = json.load(open(os.path.join(source, "poses.json")))["tracks"]
	f = old["Idle"]["frames"][0]
	home = rig.mat(f["Handle"])
	hand = rig.inv(rig.mat(f["RightHand"])) @ home
	idle = rig.inv(home) @ rig.mat(f["RightLowerArm"])
	bent = rig.inv(rig.mat(f["RightLowerArm"])) @ rig.mat(f["RightUpperArm"])
	ctx = {"home": home, "idle": idle, "bent": bent, "grip": rig.weld(*rig.GRIP), "hand": rig.inv(hand), "old": old}
	makers = {"Equip": equip.keys, "EquipB": lambda c: equip.keys(c, equip.CENTRE_B), "Inspect": inspect_fit.keys, "Shoot": attacks.first, "Shoot2": attacks.second}
	poses = {}
	for name in [n for n in wanted if n in KEPT]:
		shutil.copyfile(os.path.join(source, KEPT[name]), os.path.join(out, name + ".rbxm"))
	wanted = [n for n in wanted if n in NAMES]
	if not wanted:
		return
	for name in wanted:
		keys = makers[name](ctx)
		bad = {}
		for k in keys:
			for d in rig.arm_defects(rig.mat(k["parts"]["RightLowerArm"]), rig.mat(k["parts"]["RightUpperArm"])):
				bad.setdefault(d, []).append(round(k["t"], 3))
		print(name, "défauts de cadrage :", {d: (len(v), v[0], v[-1]) for d, v in bad.items()} or "aucun")
		marks = [{"t": attacks.MARKERS[name], "name": "Stab Sound"}] if name in attacks.MARKERS else []
		if name.startswith("Equip"):
			marks = [{"t": equip.SOUND, "name": "Equip Sound"}]
		poses[name] = {"name": NAMES[name], "keys": keys, "markers": marks}
	path = os.path.join(out, "keys_%s.json" % "_".join(wanted))  # un fichier par lot : les lots peuvent tourner en parallèle
	json.dump(poses, open(path, "w"))
	run = ["lune", "run", os.path.join(HERE, "write_track.luau"), os.path.join(source, "Balisong_BalB.rbxm"), os.path.join(source, "Bal_Equip.rbxm"), path, out]
	r = subprocess.run([a.replace("\\", "/") for a in run], capture_output=True, text=True, encoding="utf-8")
	print(r.stdout, r.stderr)
	if r.returncode:
		raise SystemExit(r.returncode)


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	main()
