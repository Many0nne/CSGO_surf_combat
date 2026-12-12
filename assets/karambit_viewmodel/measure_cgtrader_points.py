"""Points de repère du karambit CGTrader dans le repère de la Handle du viewmodel (#695, animations A1).

  blender -b --factory-startup --python assets/karambit_viewmodel/measure_cgtrader_points.py -- <dossier_source> <travail> 0 <sortie.json>

Reconstruit les pièces comme export_cgtrader.py (même origine : centre de la boîte de `Handle`), puis mesure en studs
(échelle réelle, axes Roblox de la Handle : Roblox = (x, z, -y) Blender) : centre du trou de l'anneau, pointe, dos et
tranchant au milieu de la lame, garde, et le contour de la lame et du manche (pour l'occultation et les mesures).
"""

import json
import math
import os
import sys

import bpy

STUD_PER_INCH = 0.3125
HERE = os.path.dirname(os.path.abspath(__file__))
KNIFE = os.path.join(os.path.dirname(HERE), "karambit_knife")
argv = sys.argv[sys.argv.index("--") + 1 :]
OUT = argv[3]
NS = {"__name__": "cgtrader_lod", "__file__": os.path.join(KNIFE, "cgtrader_lod.py")}
with open(NS["__file__"], encoding="utf-8") as fh:
	exec(compile(fh.read(), NS["__file__"], "exec"), NS)
bbox = NS["NS"]["world_bbox"]


def roblox(v):
	"""Cette méthode permet de convertir un point Blender (studs, repère de la Handle) en axes Roblox de la Handle."""
	return [round(v[0], 5), round(v[2], 5), round(-v[1], 5)]


def verts(ob):
	"""Cette méthode permet de lire les sommets d'un objet en coordonnées monde."""
	return [ob.matrix_world @ v.co for v in ob.data.vertices]


def hole_center(pts):
	"""Cette méthode permet de trouver le centre du trou de l'anneau : point du profil (y, z) le plus éloigné de tout
	sommet de l'anneau, cherché dans sa boîte (plus grand cercle vide)."""
	ys = [p.y for p in pts]
	zs = [p.z for p in pts]
	prof = [(p.y, p.z) for p in pts]
	best = None
	for i in range(61):
		for j in range(61):
			y = min(ys) + (max(ys) - min(ys)) * i / 60
			z = min(zs) + (max(zs) - min(zs)) * j / 60
			d = min((y - a) ** 2 + (z - b) ** 2 for a, b in prof)
			if best is None or d > best[0]:
				best = (d, y, z)
	return best[1], best[2], math.sqrt(best[0])


def main():
	"""Cette méthode permet de construire les pièces, de mesurer les repères et d'écrire le JSON."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	cg, _ = NS["NS"]["place_b"](cam)
	_, after = NS["build_pieces"](cg)
	origin = sum(bbox([after["Handle"]]), start=type(cam.location)((0, 0, 0))) / 2
	conv = lambda p: (p - origin) * STUD_PER_INCH  # noqa: E731
	ring_pts = [conv(p) for p in verts(after["Frame"])]
	blade_pts = [conv(p) for p in verts(after["Blade"])]
	handle_pts = [conv(p) for p in verts(after["Handle"])]
	cy, cz, r = hole_center(ring_pts)
	ring = type(cam.location)((0, cy, cz))
	tip = max(blade_pts, key=lambda p: (p.y - cy) ** 2 + (p.z - cz) ** 2)
	# contour de la lame en profil : par tranches le long de la corde garde → pointe, point le plus haut et le plus bas
	guard_y = min(p.y for p in blade_pts)
	out_spine, out_edge = [], []
	n = 12
	for k in range(n + 1):
		a = guard_y + (tip.y - guard_y) * k / n
		sl = [p for p in blade_pts if abs(p.y - a) < (tip.y - guard_y) / n / 2 + 1e-4]
		if not sl:
			continue
		out_spine.append(roblox(max(sl, key=lambda p: p.z)))
		out_edge.append(roblox(min(sl, key=lambda p: p.z)))
	hlo, hhi = bbox([after["Handle"]])
	data = {
		"ring": roblox(ring),
		"ring_radius": round(r, 5),
		"tip": roblox(tip),
		"spine": out_spine,
		"edge": out_edge,
		"handle_box": [roblox(conv(hlo)), roblox(conv(hhi))],
		"note": "studs, échelle réelle (×1 ; le viewmodel est à ×1,3), axes Roblox de la Handle",
	}
	with open(OUT, "w", encoding="utf-8") as fh:
		json.dump(data, fh, indent=1)
	print("OK", OUT, data["ring"], data["tip"], r)


main()
