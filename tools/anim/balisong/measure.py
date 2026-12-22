# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "matplotlib"]
# ///
"""Mesures des pistes du balisong (#725) : écart au relevé de CS:GO avant / après (position et orientation du couteau à
l'écran), vitesses de l'Equip, manche libre dans la silhouette du bras à la présentation.

Usage : uv run tools/anim/balisong/measure.py <anciennes poses.json> <nouvelles poses.json> <mesures.md> <vitesses.png> [poses.json d'origine]
(poses.json : tools/anim/viewer/poses.mjs à 240 i/s)
"""

import json
import os
import sys

import numpy as np
from scipy.spatial import ConvexHull

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
from equip import STRIKE  # noqa: E402
from inspect_fit import PLUNGE, START, late  # noqa: E402

# notre piste, geste de CS:GO, décalage du geste dans notre piste (s)
PAIRS = [("Inspect", "inspect1", 0), ("Equip", "draw1", 0), ("Shoot", "revers", 0), ("Shoot2", "taille", 1 / 60)]


def points(f):
	"""Cette méthode permet de rendre pivots, pointe, bout du manche tenu et bout du manche libre (espace caméra)."""
	h, b, m = rig.mat(f["Handle"]), rig.mat(f["Blade"]), rig.mat(f["BiteHandle"])
	return np.array([h[:3, 3], b[:3, 3] - b[:3, 2] * 0.982, h[:3, 3] + h[:3, 2] * 1.9, m[:3, 3] + m[:3, 2] * 0.995])


def at(track, t):
	"""Cette méthode permet de rendre l'image de la piste la plus proche de l'instant t (pas de 1/240 s)."""
	return track["frames"][min(int(round(t * 240)), len(track["frames"]) - 1)]


def angle(v):
	"""Cette méthode permet de rendre l'angle d'un vecteur d'écran (degrés, 90 = haut)."""
	return np.degrees(np.arctan2(-v[1], v[0])) % 360


def compare(track, keys, offset, shift):
	"""Cette méthode permet de rendre, par instant du relevé, l'écart de position (% de la largeur d'écran), les écarts
	d'angle (lame, manche tenu, manche libre) et si la bonne face est montrée."""
	rows = []
	for k in keys:
		p = points(at(track, shift(k["t"]) + offset))
		s = rig.project(p) * [1920, 1080]
		ref = {n: np.array(k[n], float) * 3 for n in "PTHF" if k[n]}
		row = {"t": k["t"], "pos": np.linalg.norm(s[0] - ref["P"]) / 19.2}
		for j, n in ((1, "T"), (2, "H"), (3, "F")):
			if n in ref and np.linalg.norm(ref[n] - ref["P"]) > 150:
				row[n] = abs((angle(s[j] - s[0]) - angle(ref[n] - ref["P"]) + 180) % 360 - 180)
		if k["face"] in "AB":
			h = rig.mat(at(track, shift(k["t"]) + offset)["Handle"])
			row["face"] = (h[:3, 0] @ -h[:3, 3] > 0) == (k["face"] == "A")
		rows.append(row)
	return rows


def dips(v, lo, hi):
	"""Cette méthode permet de rendre le pire creux d'une vitesse entre deux instants : 1 - minimum local / plus petit des
	maximums de part et d'autre (0 = bosse unique)."""
	a, b = int(lo * 240), int(hi * 240)
	w = v[a:b]
	left, right = np.maximum.accumulate(w), np.maximum.accumulate(w[::-1])[::-1]
	d = 1 - w / np.maximum(np.minimum(left, right), 1e-6)
	return d.max(), (a + int(d.argmax())) / 240


def speeds(track):
	"""Cette méthode permet de rendre les vitesses à l'écran (px/s, 1920 x 1080) du bout du bras et de la pointe. En studs/s,
	un geste vers le fond paraît rapide alors que le bras est arrêté à l'écran (E5 : arrêt manqué)."""
	p = np.array([[rig.mat(f["RightLowerArm"])[:3, 3] - rig.mat(f["RightLowerArm"])[:3, 1] * rig.LOWER / 2, points(f)[1]] for f in track["frames"]])
	v = np.linalg.norm(np.gradient(rig.project(p) * [1920, 1080], 1 / 240, axis=0), axis=2)
	return {"bout du bras": v[:, 0], "pointe": v[:, 1]}


def fist(track, keys):
	"""Cette méthode permet de rendre, par instant du relevé, l'écart entre le bout du bras et le poing de CS:GO (% de la
	largeur d'écran, relevé lu à ±15 px soit 2,3 %) et l'écart de direction de l'avant-bras (degrés)."""
	dist, turn = [], []
	for k in keys:
		f = at(track, late(k["t"]))
		h, arm = rig.mat(f["Handle"]), rig.mat(f["RightLowerArm"])
		d, mid = arm[:3, 1], h[:3, 3] + h[:3, 2] * 0.95
		p = arm[:3, 3] + d * ((mid - arm[:3, 3]) @ d)
		s = rig.project(np.array([p, p + d * 0.6])) * [640, 360]
		dist.append(np.linalg.norm(s[0] - k["C"]) / 6.4)
		turn.append(abs((angle(s[1] - s[0]) - angle(np.array(k["W"], float) - k["C"]) + 180) % 360 - 180))
	return dist, turn


def slip(frames):
	"""Cette méthode permet de rendre de combien le couteau se déplace dans le repère de l'avant-bras (studs, au milieu du
	manche ; degrés entre l'axe du manche et celui du bras) : 0 = prise rigide."""
	local = np.array([rig.inv(rig.mat(f["RightLowerArm"])) @ rig.mat(f["Handle"]) for f in frames])
	mid = local[:, :3, 3] + local[:, :3, 2]
	# la section du bras est carrée : un quart de tour autour de son axe ne se voit pas, on mesure hauteur et distance à l'axe
	seen = np.column_stack([mid[:, 1], np.hypot(mid[:, 0], mid[:, 2])])
	return float(np.linalg.norm(seen - seen[-1], axis=1).max()), float(np.ptp(np.degrees(np.arccos(np.clip(local[:, 1, 2], -1, 1)))))


def overshoot(f):
	"""Cette méthode permet de rendre de combien le bout du manche libre (son axe) dépasse de la silhouette du bras à
	l'écran, en pixels sur 1920 x 1080 (négatif : dedans)."""
	c = np.array([[a, b, e] for a in (-1, 1) for b in (-1, 1) for e in (-1, 1)]) / 2
	arm = rig.mat(f["RightLowerArm"])
	q = arm[:3, 3] + (c * [rig.WIDTH, rig.LOWER, rig.WIDTH]) @ arm[:3, :3].T
	hull = ConvexHull(rig.project(q[-q[:, 2] > 0.1]) * [1920, 1080])
	return float((hull.equations[:, :2] @ (rig.project(points(f)[3]) * [1920, 1080]) + hull.equations[:, 2]).max())


def main():
	old, new = (json.load(open(p))["tracks"] for p in sys.argv[1:3])
	ref = json.load(open(os.path.join(HERE, "reference.json")))
	out = ["# Balisong : écart à CS:GO et prise, avant et après", "",
		"Position = distance entre pivots, en % de la largeur d'écran ; angles à l'écran en degrés ; médiane (pire). Relevé lu à ±4 px (0,6 %) et ±3°.", "",
		"| Geste | Piste | Position | Lame | Manche tenu | Manche libre | Bonne face |", "|---|---|---|---|---|---|---|"]
	detail = []
	for name, gesture, offset in PAIRS:
		res = {}
		for label, tracks in (("avant", old), ("après", new)):
			shift = late if name == "Inspect" else lambda t: t
			rows = compare(tracks[name], ref[gesture], offset, shift)
			res[label] = rows
			cells = []
			for n in ("pos", "T", "H", "F"):
				v = [r[n] for r in rows if n in r]
				cells.append("-" if not v else ("%.1f %% (%.1f)" if n == "pos" else "%.0f° (%.0f)") % (np.median(v), max(v)))
			f = [r["face"] for r in rows if "face" in r]
			out.append(f"| {gesture} | {name} {label} | " + " | ".join(cells) + f" | {sum(f)} / {len(f)} |")
		detail += ["", f"## {name} face à {gesture}, instant par instant (avant → après)", "", "| t (s) | Position | Lame | Manche tenu | Manche libre |", "|---|---|---|---|---|"]
		for a, b in zip(res["avant"], res["après"]):
			f = lambda n, u: f"{a[n]:.0f}{u} → {b[n]:.0f}{u}" if n in a else "-"
			detail.append(f"| {a['t']:.3f} | {a['pos']:.1f} % → {b['pos']:.1f} % | {f('T', '°')} | {f('H', '°')} | {f('F', '°')} |")

	out += ["", "## Le bras tient le couteau", "",
		"Toutes les images à 60 i/s où le manche tenu est visible. Couvert = part visible du manche tenu devant ou dans le bras (poing de CS:GO : environ 78 %).",
		"Talon = dépassement du bout du manche tenu (négatif : caché dans le bras). Jour = distance entre manche et bras. Bras = part de l'écran (CS:GO, main et couteau compris : 14 % au plus).", "",
		"| Piste | Couvert : médiane | Couvert : pire | Talon : pire | Jour : pire | Bras : pire |", "|---|---|---|---|---|---|"]
	for name in ("Equip", "Inspect", "Shoot", "Shoot2"):
		for label, tracks in (("avant", old), ("après", new)):
			g = [(f["t"], rig.grip_check(f)) for f in tracks[name]["frames"][::4]]
			g = [(t, x) for t, x in g if x]
			# le bras n'est pas encore entré dans l'image : seule la tête du manche se voit
			late_in = [(t, x) for t, x in g if x["area"] > 0.01]
			worst = min(late_in, key=lambda q: q[1]["cover"])
			butts = [x["butt"] for _, x in g if x["butt"] != -1.0]
			out.append(f"| {name} {label} | {np.median([x['cover'] for _, x in late_in]) * 100:.0f} % | {worst[1]['cover'] * 100:.0f} % à {worst[0]:.2f} s | "
				+ (f"{max(butts):+.0f} px" if butts else "hors cadre") + f" | {max(x['gap'] for _, x in g):.2f} stud | {max(x['area'] for _, x in g) * 100:.0f} % |")
	out += ["", "| Inspect face au poing de CS:GO | Centre du poing | Direction du bras |", "|---|---|---|"]
	for label, tracks in (("avant", old), ("après", new)):
		d, a = fist(tracks["Inspect"], ref["inspect1"])
		out.append(f"| {label} | {np.median(d):.1f} % ({max(d):.1f}) | {np.median(a):.0f}° ({max(a):.0f}) |")

	out += ["", "## Le couteau dans le bras, image par image (240 i/s)", "", "Écart le plus grand à la position finale : 0 = rigide.", "",
		"| Piste | Moment | Avant | Après |", "|---|---|---|---|"]
	spans = {"Equip": (("toute la piste", 0, 9), ("à partir de la butée", STRIKE, 9)),
		"Inspect": (("départ : la prise change", 0, START), ("geste", START, PLUNGE[1] - 0.005), ("remontée au repos", PLUNGE[1], 9)), "Idle": (("tout", 0, 9),)}
	for name, moments in spans.items():
		for label, lo, hi in moments:
			cells = ["%.3f stud, %.1f°" % slip([f for f in tracks[name]["frames"] if lo <= f["t"] <= hi]) for tracks in (old, new)]
			out.append(f"| {name} | {label} | " + " | ".join(cells) + " |")
	if len(sys.argv) > 5:
		first = json.load(open(sys.argv[5]))["tracks"]
		out += ["", "## Écart à la pièce d'origine (studs, pire coordonnée ; bras, avant-bras et couteau)", "", "| Piste | Avant | Après |", "|---|---|---|"]
		names = ("Handle", "RightLowerArm", "RightUpperArm")
		gap = lambda f, g: max(np.abs(np.array(f[n][:3]) - g[n][:3]).max() for n in names)
		rest = first["Idle"]["frames"][0]
		for name in ("Idle", "Stab"):
			out.append(f"| {name}, toutes les images | " + " | ".join("%.4f" % max(gap(f, g) for f, g in zip(t[name]["frames"], first[name]["frames"])) for t in (old, new)) + " |")
		for name in ("Equip", "Inspect", "Shoot", "Shoot2", "Stab"):
			out.append(f"| {name}, dernière image contre le repos | " + " | ".join("%.4f" % gap(t[name]["frames"][-1], rest) for t in (old, new)) + " |")
	out += ["", "## Après l'ouverture : le retour (pixels 1080p)", "", "Dépassement = la pointe va plus bas ou plus loin que le repos avant d'y revenir. Immobile = temps où la pointe va à moins de 60 px/s avant d'être à moins de 15 px du repos.", "",
		"| Piste | Durée jusqu'au repos (15 px) | Dépassement de la pointe | Immobile en route | Cadre vide |", "|---|---|---|---|---|"]
	for name, t0 in (("Equip", STRIKE), ("Inspect", PLUNGE[0])):
		for label, tracks in (("avant", old), ("après", new)):
			f = [x for x in tracks[name]["frames"] if x["t"] >= t0]
			q = np.array([rig.project(points(x)[1]) * [1920, 1080] for x in f])
			far = np.linalg.norm(q - q[-1], axis=1)
			last = int(np.nonzero(far > 15)[0].max()) + 1
			slow = np.linalg.norm(np.diff(q, axis=0), axis=1)[:last] * 240 < 60
			way = (q[-1] - q[0]) / np.linalg.norm(q[-1] - q[0])
			empty = sum(not rig.box_visible(rig.mat(x["RightLowerArm"]), (rig.WIDTH, rig.LOWER, rig.WIDTH)) for x in f)
			over = max(((q - q[-1]) @ way).max(), 0) if name == "Equip" else max((q[-1] - q)[len(q) // 3:, 1].max(), 0)
			out.append(f"| {name} {label} | {last / 240:.2f} s | {over:.0f} px | {slow.sum() / 240:.2f} s | {empty / 240:.2f} s |")
	out += ["", "## Equip : par où sort la lame", "", "Pointe de la lame par rapport aux pivots, à mi-ouverture (la lame à angle droit du manche tenu).", "",
		"| Piste | Instant | Vers la caméra | Vers le haut |", "|---|---|---|---|"]
	for label, tracks in (("avant", old), ("après", new)):
		best = None
		for f in tracks["Equip"]["frames"]:
			q = points(f)
			b, h = q[1] - q[0], q[2] - q[0]
			c = abs(b @ h) / np.linalg.norm(b) / np.linalg.norm(h)
			if best is None or c < best[0]:
				best = (c, f["t"], b)
		out.append(f"| {label} | {best[1]:.2f} s | {best[2][2]:+.2f} stud | {best[2][1]:+.2f} stud |")
	out += ["", "## Inspect : mouvement pendant l'observation (1,0 à 2,45 s, pixels 1080p)", "", "| Piste | Chemin de la pointe | Chemin des pivots | Inclinaison de la lame |", "|---|---|---|---|"]
	for label, tracks in (("avant", old), ("après", new)):
		held = tracks["Inspect"]["frames"][240:588]
		q = np.array([rig.project(points(f)[:2]) * [1920, 1080] for f in held])
		way = np.linalg.norm(np.diff(q, axis=0), axis=2).sum(axis=0)
		x = np.array([rig.mat(f["Handle"])[:3, 0] for f in held])
		mean = x.mean(axis=0) / np.linalg.norm(x.mean(axis=0))
		out.append(f"| {label} | {way[1]:.0f} px | {way[0]:.0f} px | {np.degrees(np.arccos(np.clip(x @ mean, -1, 1))).max():.1f}° |")

	import matplotlib

	matplotlib.use("Agg")
	import matplotlib.pyplot as plt

	fig, axes = plt.subplots(2, 1, figsize=(10, 7), sharex=True, sharey=True, constrained_layout=True)
	out += ["", "## Equip : vitesses à l'écran (px/s, 1920 x 1080)", "",
		"Creux = baisse entre deux pics (0 % = la vitesse ne remonte jamais). Réaccélération = somme des hausses.", "",
		"| Piste | Point | À la butée | Minimum de 0,45 à 0,65 s | Pire creux de 0,45 s au repos | Réaccélération après 0,45 s | Creux avant la butée (0,25 à 0,44 s) |", "|---|---|---|---|---|---|---|"]
	for ax, (label, tracks) in zip(axes, (("Avant", old), ("Après", new))):
		for (n, v), color in zip(speeds(tracks["Equip"]).items(), ("#c2703d", "#3b6ea5")):
			ax.plot(np.arange(len(v)) / 240, v, label=n, color=color, lw=2)
			# à 0,45 s, la dérivée sur trois images ne voit plus la lame qui claque
			d, t = dips(v, 0.45, tracks["Equip"]["length"])
			e, u = dips(v, 0.25, STRIKE)
			low = v[108:157]
			out.append(f"| {label} | {n} | {v[108]:.0f} | {low.min():.0f} à {(108 + low.argmin()) / 240:.2f} s | {d * 100:.0f} % à {t:.2f} s | {np.maximum(np.diff(v[108:]), 0).sum():.0f} px/s | {e * 100:.0f} % à {u:.2f} s |")
		ax.axvline(STRIKE, color="#999", ls=":", lw=1)
		ax.axvspan(0.45, 0.65, color="#000", alpha=0.05, lw=0)
		ax.set_title(label, loc="left")
		ax.set_ylabel("vitesse à l'écran (px/s)")
		ax.set_ylim(0, 3000)
		ax.set_xlim(0.1, 1.2)
		ax.grid(alpha=0.25)
	axes[0].legend(frameon=False)
	axes[1].set_xlabel("temps (s) ; pointillé = couteau déplié, bande grise = 0,45 à 0,65 s")
	fig.savefig(sys.argv[4], dpi=110)

	out += ["", "## Présentation : manche libre dans la silhouette du bras", ""]
	for t in (1.0, 1.4, 1.8, 2.2, 2.6):
		f = at(new["Inspect"], t)
		p = points(f)
		blade = np.linalg.norm((rig.project(p[1]) - rig.project(p[0])) * [16 / 9, 1])
		out.append(f"- {t:.1f} s : bout du manche libre à {overshoot(f):+.0f} px du bord (négatif = dedans) ; lame {blade * 100:.0f} % de la hauteur d'écran (CS:GO : 37 %)")
	open(sys.argv[3], "w", encoding="utf-8", newline="\n").write("\n".join(out + detail) + "\n")
	print("\n".join(out))


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	main()
