# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy"]
# ///
"""Dernière étape des pistes du Karambit (#695, #849) : reporte chaque geste sur l'Idle recalée sur CS:GO.

  uv run assets/karambit_viewmodel/retarget/retarget.py           # source/ -> ../export/anim_<Piste>.json
  uv run assets/karambit_viewmodel/retarget/retarget.py --check   # compare à ../export sans écrire, code 1 si écart

Entrées : source/anim_<Piste>.json (pistes sur l'ancienne Idle, où écrivent les anciens générateurs), idle.json (nouvelle
Idle : variante C et ses trois curseurs), fenetres.json. Rien n'est publié.

Couteau : manche éloigné de l'œil d'un facteur S constant (échelle de la nouvelle Idle, même place à l'écran), plus un
petit écart latéral D et une rotation G, ceux qui mènent l'ancienne Idle à la nouvelle.
Bras : sa relation au couteau à chaque instant est gardée, puis corrigée dans son repère de H (nouvelle prise).
Fenêtres (fenetres.json, images [début, effacé, reprise, fin]) : `k` efface D et G, `h` la correction de prise. S n'est jamais
effacé : le couteau garde la même échelle du départ au retour.
"""

import json
import os
import sys

import numpy as np
from scipy.spatial.transform import Rotation as R

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, "source")
EXPORT = os.path.join(HERE, "..", "export")
TRACKS = ["Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect"]
FPS = 30
LEN = 4.625  # longueur de l'avant-bras
EXT = 0.62  # pièce RightUpperArm glissée dans l'axe : coupe plus loin ; au-delà de 0,65, un sillon se voit au raccord
PIVOT = np.array([0.0, 0.03, 0.0])  # milieu du manche, repère du couteau
END = np.array([0, -LEN / 2, 0])
TOLERANCE = 1e-6  # stud et termes de rotation
inv = np.linalg.inv


def read(*path):
	"""Cette méthode permet de lire un fichier JSON."""
	with open(os.path.join(*path), encoding="utf-8") as fh:
		return json.load(fh)


def mat(rot, pos):
	"""Cette méthode permet d'assembler une matrice 4x4."""
	m = np.eye(4)
	m[:3, :3], m[:3, 3] = rot, pos
	return m


def cf_matrix(c):
	"""Cette méthode permet de convertir 12 composantes de CFrame en matrice 4x4."""
	return mat(np.reshape(c[3:], (3, 3)), c[:3])


def at(m, p):
	"""Cette méthode permet d'appliquer une matrice à un point."""
	return np.asarray(p) @ m[:3, :3].T + m[:3, 3]


def ortho(m):
	"""Cette méthode permet de rendre une rotation exactement orthonormée."""
	u, _, vt = np.linalg.svd(m[:3, :3])
	return mat(u @ vt, m[:3, 3])


def angle(a, b):
	"""Cette méthode permet de donner l'angle entre deux matrices (degrés)."""
	return float(np.degrees((R.from_matrix(ortho(a)[:3, :3]) * R.from_matrix(ortho(b)[:3, :3]).inv()).magnitude()))


RIG = read(HERE, "..", "rig_knife.json")
MOTOR = {m["p1"]: (cf_matrix(m["c0"]), inv(cf_matrix(m["c1"]))) for m in RIG["motors"]}


def played(anim, t):
	"""Cette méthode permet de donner (couteau, avant-bras, bras) joués par Roblox à l'instant t (s) : chaque Transform est
	interpolé entre deux clés, position en ligne droite et rotation par le plus court chemin."""
	fr = anim["frames"]
	times = [f["t"] for f in fr]
	j = max(0, min(len(times) - 2, int(np.searchsorted(times, t, side="right")) - 1))
	u = min(max((t - times[j]) / (times[j + 1] - times[j]), 0.0), 1.0)
	out = {"HumanoidRootPart": np.eye(4)}
	for p1, p0 in anim["parents"].items():
		a, b = cf_matrix(fr[j]["poses"][p1]), cf_matrix(fr[j + 1]["poses"][p1])
		ra, rb = R.from_matrix(a[:3, :3]), R.from_matrix(b[:3, :3])
		rot = (R.from_rotvec((rb * ra.inv()).as_rotvec() * u) * ra).as_matrix()
		c0, c1i = MOTOR[p1]
		out[p1] = out[p0] @ c0 @ mat(rot, a[:3, 3] * (1 - u) + b[:3, 3] * u) @ c1i
	return out["Handle"], out["RightLowerArm"], out["RightUpperArm"]


def chosen_idle():
	"""Cette méthode permet de recomposer (couteau, avant-bras) de la nouvelle Idle : variante C tournée par ses curseurs
	autour du milieu du manche."""
	v = read(HERE, "idle.json")
	k0, a0 = np.array(v["handle"]), np.array(v["bras"])
	p = at(k0, PIVOT)
	turn = R.identity()
	for key, axis in (("d", k0[:3, 2] / np.linalg.norm(k0[:3, 2])), ("b", [1, 0, 0]), ("c", [0, 1, 0])):
		turn = R.from_rotvec(np.radians(v["sliders"][key]) * np.asarray(axis, float)) * turn
	return mat(turn.as_matrix() @ k0[:3, :3], p + turn.apply(k0[:3, 3] - p)), a0


K0, L0, U0 = played(read(SOURCE, "anim_Idle.json"), 0.0)
K1, L1 = chosen_idle()
# section carrée : parmi les quatre roulis équivalents à l'œil, celui qui est le plus proche de l'ancien bras
L1 = min((ortho(L1) @ mat(R.from_euler("y", q * 90, degrees=True).as_matrix(), np.zeros(3)) for q in range(4)), key=lambda m: angle(m, L0))
G = R.from_matrix(K1[:3, :3] @ K0[:3, :3].T)
S = at(K1, PIVOT)[2] / at(K0, PIVOT)[2]
D = at(K1, PIVOT) - S * at(K0, PIVOT)  # sans composante de profondeur
H = inv(L0) @ K0 @ inv(K1) @ L1
UP = inv(L0) @ U0 @ mat(np.eye(3), np.array([0, EXT, 0]))
WINDOWS = read(HERE, "fenetres.json")


def smooth(u):
	"""Cette méthode permet de passer de 0 à 1 sans à-coup (dérivées première et seconde nulles aux bouts)."""
	u = min(max(u, 0.0), 1.0)
	return u * u * u * (u * (6 * u - 15) + 10)


def weight(name, key, f):
	"""Cette méthode permet de donner le poids (0 à 1) d'une correction à l'image f : `k` décalage d'ensemble, `h` prise."""
	w = 1.0
	for a, b, c, d in WINDOWS.get(name, {}).get(key, []):
		w = min(w, 1 - (smooth((f - a) / (b - a)) if f < b else 1 - smooth((f - c) / (d - c)) if f > c else 1.0))
	return w


def moved(name, f, k, l):
	"""Cette méthode permet de reporter une pose (couteau, avant-bras) à l'image f."""
	wk, wh = weight(name, "k", f), weight(name, "h", f)
	pivot = at(k, PIVOT) * S + D * wk
	rot = R.from_rotvec(G.as_rotvec() * wk).as_matrix() @ k[:3, :3]
	kn = mat(rot, pivot - rot @ PIVOT)
	# H appliquée au bout du bras : rotation, puis déplacement du bout
	r = R.from_rotvec(R.from_matrix(ortho(H)[:3, :3]).as_rotvec() * wh).as_matrix()
	h = mat(r, END + (at(H, END) - END) * wh - r @ END)
	ln = kn @ inv(k) @ l @ h
	# inclinaison (`bras`) : petite rotation du bras autour du manche, dans son propre repère, pour garder sa coupe hors champ
	tilt = WINDOWS.get(name, {}).get("bras")
	if tilt:
		m = 1 - weight(name, "bras_win", f)
		c = inv(ln) @ np.r_[pivot, 1.0]
		r = R.from_euler("xz", np.array(tilt) * m, degrees=True).as_matrix()
		ln = ln @ mat(r, c[:3] - r @ c[:3])
	return kn, ln


def frame(t, k, l, source):
	"""Cette méthode permet d'écrire les Transform d'une clé pour des pièces placées (caméra de la piste gardée)."""
	hand = mat(l[:3, :3], at(l, END + [0, 0.1, 0]))
	placed = {"HumanoidRootPart": np.eye(4), "RightUpperArm": l @ UP, "RightLowerArm": l, "RightHand": hand, "Handle": k}
	poses = {"FakeCamera": source["poses"]["FakeCamera"]}
	c0, c1i = MOTOR["FakeCamera"]
	placed["FakeCamera"] = c0 @ cf_matrix(poses["FakeCamera"]) @ c1i
	for p1, p0 in (("RightUpperArm", "FakeCamera"), ("RightLowerArm", "RightUpperArm"), ("RightHand", "RightLowerArm"), ("Handle", "RightHand")):
		c0, c1i = MOTOR[p1]
		m = ortho(inv(c0) @ inv(placed[p0]) @ placed[p1] @ inv(c1i))
		poses[p1] = [float(v) for v in (*m[:3, 3], *m[:3, :3].reshape(-1))]
	return {"t": t, "poses": poses}


def build(name):
	"""Cette méthode permet de reporter une piste entière, clé par clé."""
	a = read(SOURCE, f"anim_{name}.json")
	frames = []
	for fr in a["frames"]:
		k, l, _ = played(a, fr["t"])
		k, l = (K1, L1) if name == "Idle" else moved(name, fr["t"] * FPS, k, l)
		frames.append(frame(fr["t"], k, l, fr))
	return {**a, "frames": frames}


def gap(new, old):
	"""Cette méthode permet de donner le plus grand écart entre deux pistes, infini si leurs clés ou marqueurs diffèrent."""
	shape = lambda a: (a["name"], a["loop"], a["markers"], a["parents"], [f["t"] for f in a["frames"]], [sorted(f["poses"]) for f in a["frames"]])
	if shape(new) != shape(old):
		return float("inf")
	return max(float(np.abs(np.subtract(f["poses"][p], g["poses"][p])).max()) for f, g in zip(new["frames"], old["frames"]) for p in f["poses"])


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	sys.stderr.reconfigure(encoding="utf-8")
	check = "--check" in sys.argv[1:]
	worst = 0.0
	for n in TRACKS:
		anim = build(n)
		if check:
			d = gap(anim, read(EXPORT, f"anim_{n}.json"))
			worst = max(worst, d)
			print(f"{n:8s} {len(anim['frames']):4d} clés, écart maxi avec export/ : {d:.1e}")
		else:
			with open(os.path.join(EXPORT, f"anim_{n}.json"), "w", encoding="utf-8") as fh:
				json.dump(anim, fh)
			print(f"{n:8s} {len(anim['frames']):4d} clés écrites dans export/")
	if worst > TOLERANCE:
		sys.exit(f"ECHEC : export/ ne vient pas de source/ (écart {worst:.1e})")
