"""Prépare les prises de vue avant / après des bras fins pour Studio (#680) : un JSON servi par capture_server.py et lu
par tools/anim/thin_arms_studio_render.luau.

Usage : python tools/anim/thin_arms_shots.py <sortie.json> <Viewmodel> <Animation>[@t,...] ... [--sans-avant]
        -- <Variante>=<dossier>[:<Piste>,...] ...
  <Viewmodel>  : nom du viewmodel du jeu (ReplicatedStorage.ViewModels), qui fournit l'arme et les anciens bras
  <Animation>  : piste ; « @* » = toutes les images à 30 i/s (pour la vidéo) ; sans « @t », trois poses clés choisies d'après le déplacement de la Handle depuis la
                 première image : début (30 % du déplacement maximal), extrême (maximum), fin (retour sous 30 %)
  <dossier>    : sortie de thin_arms_redraw.luau (frames_<Animation>.json) ; la première variante sert aussi pour
                 l'avant (frame["old"], identique pour toutes) ; « :<Piste>,... » limite la variante à ces pistes
  --sans-avant : pas de colonne des anciens bras R15 (comparer deux sorties à bras fins, #712 : « actuel » = la sortie
                 publiée, rendue dans la même séance)
Chaque ligne de l'index porte ses colonnes (`columns`) et le numéro de la clé dans la piste (`i`).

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


def parse_variant(spec):
	"""Cette méthode permet de lire une variante « Nom=dossier » ou « Nom=dossier:Piste,Piste » (variante limitée à
	certaines pistes, colonne en plus seulement pour elles)."""
	name, rest = spec.split("=", 1)
	folder, only = rest, None
	# un chemin Windows contient « C: » suivi d'un séparateur : la liste de pistes est après le dernier « : », sans « / »
	head, sep_, tail = rest.rpartition(":")
	if sep_ and head and "/" not in tail and "\\" not in tail:
		folder, only = head, set(tail.split(","))
	return name, folder, only


args = sys.argv[1:]
with_avant = "--sans-avant" not in args
args = [a for a in args if a != "--sans-avant"]
out = args[0]
sep = args.index("--")
vm = args[1]
anims = args[2:sep]
variants = [parse_variant(a) for a in args[sep + 1 :]]

shots, order = {}, []
index = 0
for spec in anims:
	anim, _, times = spec.partition("@")
	active = [(n, f) for n, f, only in variants if only is None or anim in only]
	if not active:
		sys.exit(f"aucune variante pour la piste {anim} (vérifier les « :Piste » des variantes)")
	loaded = {
		name: json.load(open(os.path.join(folder, f"frames_{anim}.json"), encoding="utf-8"))["frames"]
		for name, folder in active
	}
	first = loaded[active[0][0]]
	if times == "*":
		# toutes les images à 30 i/s, quelle que soit la cadence des clés de la piste (60 i/s, ou 30 pour l'Inspect)
		end = first[-1]["t"]
		ts = [k / 30 for k in range(int(end * 30 + 1e-6) + 1)]
	else:
		ts = [float(x) for x in times.split(",")] if times else key_times(first)
	columns = (["avant"] if with_avant else []) + [n for n, _ in active]
	for t in ts:
		i = min(range(len(first)), key=lambda k: abs(first[k]["t"] - t))
		index += 1
		base = f"{vm}_{index:04d}_{anim}_{first[i]['t']:.3f}"
		old = first[i]["old"]
		weapon = {k: v for k, v in old.items() if k not in ARMS_OLD}
		# i : numéro de la clé dans la piste (celui des rapports et du contrôle)
		row = {"anim": anim, "t": first[i]["t"], "i": i, "columns": columns, "shots": []}
		if with_avant:
			shots[base + "_avant"] = {"sources": {"jeu:" + vm: old}}
			row["shots"].append(base + "_avant")
		for name, _ in active:
			fr = loaded[name][i]
			shots[f"{base}_{name}"] = {"sources": {"jeu:" + vm: weapon, "rig:ArmsTestRig": fr["new"]}}
			row["shots"].append(f"{base}_{name}")
		order.append(row)
json.dump(shots, open(out, "w", encoding="utf-8"))
all_columns = (["avant"] if with_avant else []) + [n for n, _, _ in variants]
json.dump({"viewmodel": vm, "columns": all_columns, "rows": order},
		  open(out + ".index.json", "w", encoding="utf-8"), indent=1)
print(len(shots), "prises ->", out)
