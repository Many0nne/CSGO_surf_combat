# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy"]
# ///
"""Contrôle image par image des bras fins d'un couteau (M9) : une sortie de thin_arms_redraw.luau contre une autre
(en général la piste publiée), sans rendu (#712).

Pour chaque image : part de la lame, de la garde et de l'anneau cachée par le bras (rayons caméra -> points du couteau
contre les boîtes de l'avant-bras et du bras), anneau dans le bras (interpénétration), distance caméra -> bras, vitesse
angulaire de l'avant-bras ; et, entre deux clés (pose interpolée comme Roblox), lame ou anneau qui entre dans
l'avant-bras (le manche, tenu dans le poing, n'est pas compté).
Liste les images qui s'écartent du repos ou de la sortie de référence. Repères du couteau : ceux de la M9 (relevés sur
une capture du repos, docs/animations.md) ; à adapter pour un autre couteau.

Usage : uv run tools/anim/thin_arms_knife_check.py <sortie nouvelle> <sortie de référence> <rapport.txt> [<détail.json>]
"""

import json
import math
import sys

import numpy as np

NEW, OLD, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
OUT_JSON = sys.argv[4] if len(sys.argv) > 4 else None
TRACKS = ["Idle", "Equip", "Shoot", "Shoot2", "Stab", "Inspect"]
SIZES = {"RightLowerArm": np.array([0.85, 3.325, 0.85]), "RightUpperArm": np.array([0.85, 1.925, 0.85])}
# repères du couteau, repère de Handle (mesh 0,93 x 0,37 x 3,72), relevés sur la capture du repos
BLADE = [np.array([0.05, 0, z]) for z in np.linspace(-0.55, 1.8, 24)]
GUARD = [np.array([x, 0, -0.62]) for x in np.linspace(0.42, -0.15, 8)]
RING_C, RING_R = np.array([-0.30, 0, -0.64]), 0.12
RING = [RING_C + RING_R * np.array([math.cos(a), 0, math.sin(a)]) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)]


def cf(v):
	"""Cette méthode permet de rendre (position, rotation) d'un CFrame à 12 nombres."""
	return np.array(v[:3]), np.array(v[3:]).reshape(3, 3)


def slab(o, d, pos, rot, size, tmax):
	"""Cette méthode permet de dire si le rayon o + t·d (0 < t < tmax) traverse la boîte orientée."""
	lo_, ld, h = rot.T @ (o - pos), rot.T @ d, size / 2
	t0, t1 = 0.0, tmax
	for i in range(3):
		if abs(ld[i]) < 1e-12:
			if abs(lo_[i]) > h[i]:
				return False
			continue
		a, b = (-h[i] - lo_[i]) / ld[i], (h[i] - lo_[i]) / ld[i]
		t0, t1 = max(t0, min(a, b)), min(t1, max(a, b))
		if t0 > t1:
			return False
	return True


def inside(p, pos, rot, size, margin=0.0):
	"""Cette méthode permet de dire si un point est dans la boîte (réduite de `margin`)."""
	return bool(np.all(np.abs(rot.T @ (p - pos)) <= size / 2 - margin))


def on_screen(p):
	"""Cette méthode permet de dire si un point de l'espace caméra est dans l'image 16:9 au FOV 90° vertical."""
	z = -p[2]
	return z > 0.1 and abs(p[0] / z) <= 16 / 9 and abs(p[1] / z) <= 1


def box_dist(p, pos, rot, size):
	"""Cette méthode permet de rendre la distance d'un point à une boîte orientée (0 dedans)."""
	q = np.abs(rot.T @ (p - pos)) - size / 2
	return float(np.linalg.norm(np.maximum(q, 0)))


def hidden_share(points, boxes):
	"""Cette méthode permet de rendre la part des points visibles à l'écran que les boîtes cachent à la caméra."""
	vis = [p for p in points if on_screen(p)]
	if not vis:
		return None
	n = 0
	for p in vis:
		dist = np.linalg.norm(p)
		if any(slab(np.zeros(3), p / dist, b[0], b[1], b[2], dist - 0.01) for b in boxes):
			n += 1
	return n / len(vis)


def angle(r1, r2):
	"""Cette méthode permet de rendre l'angle (degrés) entre deux rotations."""
	c = (np.trace(r1.T @ r2) - 1) / 2
	return math.degrees(math.acos(max(-1, min(1, c))))


def measure(frame):
	"""Cette méthode permet de mesurer une image : parts cachées, anneau dans le bras, distance caméra -> bras."""
	hp, hr = cf(frame["old"]["Handle"])
	boxes = []
	for name, size in SIZES.items():
		if name in frame["new"]:
			p, r = cf(frame["new"][name])
			boxes.append((p, r, size))
	blade = [hp + hr @ x for x in BLADE]
	guard = [hp + hr @ x for x in GUARD]
	ring = [hp + hr @ x for x in RING]
	lower = boxes[0]
	return {
		"blade": hidden_share(blade, boxes),
		"guard": hidden_share(guard, boxes),
		"ring": hidden_share(ring, boxes),
		"ring_in": sum(inside(p, *lower, margin=0.02) for p in ring),
		"cam": min(box_dist(np.zeros(3), *b) for b in boxes),
		"rot": lower[1],
	}


def slerp_cf(a, b):
	"""Cette méthode permet de rendre le CFrame (12 nombres) à mi-chemin de deux autres (position linéaire, rotation
	sphérique), comme l'interpolation des clés par Roblox."""
	from scipy.spatial.transform import Rotation, Slerp

	ra, rb = np.array(a[3:]).reshape(3, 3), np.array(b[3:]).reshape(3, 3)
	r = Slerp([0, 1], Rotation.from_matrix([ra, rb]))([0.5]).as_matrix()[0]
	p = (np.array(a[:3]) + np.array(b[:3])) / 2
	return list(p) + list(r.reshape(-1))


def mid(f1, f2):
	"""Cette méthode permet de rendre l'image interpolée à mi-chemin de deux images (pièces utiles seulement)."""
	return {
		"old": {"Handle": slerp_cf(f1["old"]["Handle"], f2["old"]["Handle"])},
		"new": {k: slerp_cf(f1["new"][k], f2["new"][k]) for k in SIZES if k in f1["new"]},
	}


def interior(frame):
	"""Cette méthode permet de compter les points du couteau (lame depuis la garde, anneau ; le manche, tenu dans le
	poing, n'est pas compté) à l'intérieur de l'avant-bras, à 0,03 stud près."""
	hp, hr = cf(frame["old"]["Handle"])
	lp, lr = cf(frame["new"]["RightLowerArm"])
	pts = [hp + hr @ x for x in BLADE + RING]
	return sum(inside(p, lp, lr, SIZES["RightLowerArm"], margin=0.03) for p in pts)


def fmt(v):
	"""Cette méthode permet d'écrire une part (ou « - » si rien n'est à l'écran)."""
	return "  -  " if v is None else f"{v:5.2f}"


lines, data = [], {}
rest = measure(json.load(open(f"{NEW}/frames_Idle.json", encoding="utf-8"))["frames"][0])
lines.append(
	f"repos (Idle, image 0) : lame cachée {fmt(rest['blade'])}, garde {fmt(rest['guard'])}, anneau {fmt(rest['ring'])}, "
	f"anneau dans le bras {rest['ring_in']} pts, caméra -> bras {rest['cam']:.2f}"
)
for track in TRACKS:
	fn = json.load(open(f"{NEW}/frames_{track}.json", encoding="utf-8"))["frames"]
	fo = json.load(open(f"{OLD}/frames_{track}.json", encoding="utf-8"))["frames"]
	mn = [measure(f) for f in fn]
	mo = [measure(f) for f in fo]
	times = [f["t"] for f in fn]
	vn = [0.0] + [angle(mn[i - 1]["rot"], mn[i]["rot"]) / max(times[i] - times[i - 1], 1e-6) for i in range(1, len(mn))]
	vo = [0.0] + [angle(mo[i - 1]["rot"], mo[i]["rot"]) / max(times[i] - times[i - 1], 1e-6) for i in range(1, len(mo))]
	lines.append("")
	lines.append(f"== {track} ({len(fn)} images, {times[-1]:.2f} s)")
	lines.append(
		f"   max caché nouveau / publié : lame {max((m['blade'] or 0) for m in mn):.2f} / {max((m['blade'] or 0) for m in mo):.2f}, "
		f"garde {max((m['guard'] or 0) for m in mn):.2f} / {max((m['guard'] or 0) for m in mo):.2f}, "
		f"anneau {max((m['ring'] or 0) for m in mn):.2f} / {max((m['ring'] or 0) for m in mo):.2f} ; "
		f"caméra -> bras min {min(m['cam'] for m in mn):.2f} / {min(m['cam'] for m in mo):.2f} ; "
		f"avant-bras max {max(vn):.0f} / {max(vo):.0f} °/s"
	)
	flagged = []
	for i, (a, b) in enumerate(zip(mn, mo)):
		notes = []
		if a["blade"] is not None and a["blade"] > max(rest["blade"] or 0, (b["blade"] or 0)) + 0.05:
			notes.append(f"lame cachée {a['blade']:.2f} (publié {fmt(b['blade']).strip()})")
		if a["guard"] is not None and a["guard"] > max(rest["guard"] or 0, (b["guard"] or 0)) + 0.1:
			notes.append(f"garde cachée {a['guard']:.2f} (publié {fmt(b['guard']).strip()})")
		if a["ring"] is not None and a["ring"] > max(rest["ring"] or 0, (b["ring"] or 0)) + 0.1:
			notes.append(f"anneau caché {a['ring']:.2f} (publié {fmt(b['ring']).strip()})")
		if a["ring_in"] > max(rest["ring_in"], b["ring_in"]):
			notes.append(f"anneau dans le bras ({a['ring_in']} pts, publié {b['ring_in']})")
		if a["cam"] < 0.3:
			notes.append(f"bras à {a['cam']:.2f} de la caméra (publié {b['cam']:.2f})")
		# pic de vitesse nouveau : image plus rapide que ses deux voisines, absent de la piste publiée
		if 0 < i < len(vn) - 1 and vn[i] > 150 and vn[i] > 1.6 * max(vn[i - 1], vn[i + 1]):
			if not (vo[i] > 1.6 * max(vo[i - 1], vo[i + 1]) and vo[i] > 150):
				notes.append(f"pic de vitesse {vn[i]:.0f} °/s (voisines {vn[i - 1]:.0f}/{vn[i + 1]:.0f} ; publié {vo[i]:.0f})")
		if notes:
			flagged.append(i)
			lines.append(f"   image {i:3d} t={times[i]:.3f} : " + " ; ".join(notes))
	if not flagged:
		lines.append("   aucune image signalée")
	# entre deux clés : pose à mi-chemin (Roblox interpole chaque joint ; à 60 i/s, interpolation des pièces dans
	# l'espace caméra) ; couteau (lame, anneau) qui entre dans l'avant-bras plus que dans la piste publiée
	mids = []
	for i in range(len(fn) - 1):
		a = interior(mid(fn[i], fn[i + 1]))
		b = interior(mid(fo[i], fo[i + 1]))
		if a > b and a > 0:
			mids.append(f"{i}-{i + 1} ({a} pts, publié {b})")
	keys = [i for i in range(len(fn)) if interior(fn[i]) > interior(fo[i])]
	lines.append(
		"   couteau dans l'avant-bras, aux clés : "
		+ (", ".join(str(i) for i in keys) if keys else "aucune")
		+ " ; entre deux clés : "
		+ (", ".join(mids) if mids else "aucun passage")
	)
	data[track] = {
		"flagged": flagged,
		"vn": vn,
		"vo": vo,
		"m": [{k: v for k, v in m.items() if k != "rot"} for m in mn],
	}
open(OUT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
if OUT_JSON:
	json.dump(data, open(OUT_JSON, "w", encoding="utf-8"))
print("\n".join(lines))
