"""Prépare les prises de vue avant / après des bras fins pour Studio (#680) : un JSON servi par capture_server.py et lu
par tools/anim/thin_arms_studio_render.luau.

Usage : python tools/anim/thin_arms_shots.py <sortie.json> <Viewmodel> <Animation>[@t,...] ... -- <Variante>=<dossier> ...
  <Viewmodel>  : nom du viewmodel du jeu (ReplicatedStorage.ViewModels), qui fournit l'arme et les anciens bras
  <Animation>  : piste ; « @* » = toutes les images à 30 i/s (une sur deux, pour la vidéo) ; sans « @t », trois poses clés choisies d'après le déplacement de la Handle depuis la
                 première image : début (30 % du déplacement maximal), extrême (maximum), fin (retour sous 30 %)
  <dossier>    : sortie de thin_arms_redraw.luau (frames_<Animation>.json) ; la première variante sert aussi pour
                 l'avant (frame["old"], identique pour toutes)

Chaque prise : { sources = { "jeu:<Viewmodel>" = { pièce = CFrame espace caméra (12 nombres) },
"rig:ArmsTestRig" = { ... } } }, nommée <Viewmodel>_<nn>_<Animation>_<t>_<avant|Variante>. Écrit aussi
<sortie>.index.json (ordre des prises, pour la planche).
"""

import json
import math
import os
import sys

ARMS_OLD = {s + p for s in ("Left", "Right") for p in ("UpperArm", "LowerArm", "Hand")}


def on_screen(p):
	"""Cette méthode permet de dire si un point de l'espace caméra est dans l'image 16:9 au FOV du jeu (90° vertical)."""
	depth = -p[2]
	return depth > 0.1 and abs(p[0] / (depth * 16 / 9)) <= 0.95 and abs(p[1] / depth) <= 0.95


def key_times(frames):
	"""Cette méthode permet de choisir début, extrême et fin d'un geste lorsqu'aucun instant n'est donné : extrême =
	plus grand déplacement de la Handle parmi les images où elle reste à l'écran."""
	p0 = frames[0]["old"]["Handle"][:3]
	disp = [math.dist(fr["old"]["Handle"][:3], p0) if on_screen(fr["old"]["Handle"][:3]) else 0 for fr in frames]
	peak = max(range(len(frames)), key=lambda i: disp[i])
	if disp[peak] < 1e-3:
		return [frames[len(frames) // 2]["t"]]
	thr = 0.3 * disp[peak]
	start = next(i for i in range(peak + 1) if disp[i] >= thr)
	end = next((i for i in range(peak, len(frames)) if disp[i] < thr), len(frames) - 1)
	return [frames[i]["t"] for i in (start, peak, end)]


args = sys.argv[1:]
out = args[0]
sep = args.index("--")
vm = args[1]
anims = args[2:sep]
variants = [a.split("=", 1) for a in args[sep + 1 :]]

shots, order = {}, []
index = 0
for spec in anims:
	anim, _, times = spec.partition("@")
	loaded = {
		name: json.load(open(os.path.join(folder, f"frames_{anim}.json"), encoding="utf-8"))["frames"]
		for name, folder in variants
	}
	first = loaded[variants[0][0]]
	if times == "*":
		ts = [fr["t"] for fr in first[::2]]
	else:
		ts = [float(x) for x in times.split(",")] if times else key_times(first)
	for t in ts:
		i = min(range(len(first)), key=lambda k: abs(first[k]["t"] - t))
		index += 1
		base = f"{vm}_{index:04d}_{anim}_{first[i]['t']:.3f}"
		old = first[i]["old"]
		weapon = {k: v for k, v in old.items() if k not in ARMS_OLD}
		row = {"anim": anim, "t": first[i]["t"], "shots": []}
		shots[base + "_avant"] = {"sources": {"jeu:" + vm: old}}
		row["shots"].append(base + "_avant")
		for name, _ in variants:
			fr = loaded[name][i]
			shots[f"{base}_{name}"] = {"sources": {"jeu:" + vm: weapon, "rig:ArmsTestRig": fr["new"]}}
			row["shots"].append(f"{base}_{name}")
		order.append(row)
json.dump(shots, open(out, "w", encoding="utf-8"))
json.dump({"viewmodel": vm, "columns": ["avant"] + [n for n, _ in variants], "rows": order},
		  open(out + ".index.json", "w", encoding="utf-8"), indent=1)
print(len(shots), "prises ->", out)
