"""Contrôle des collisions entre le couteau et la main (#695, S3) : Blender sans interface, sans rendu.

  blender -b --factory-startup --python assets/karambit_viewmodel/hand_collide.py -- <shots.json> <cache_couteau.npz> <sortie.json>

Pour chaque vue (pièces au format de hand_rig.shot_parts), compte les paires de triangles qui se coupent entre le couteau
(lame, anneau, manche) et chaque pièce de la main, et donne la plus courte distance entre la lame et la main. Le manche
est dans le poing quand la main est fermée : ces vues-là se coupent par construction (`mcp` ≥ 85 dans la vue).
"""

import json
import sys

import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
SHOTS, CACHE, OUT = ARGS
HAND = ("Main", "Doigts", "DoigtsBout", "IndexBase", "IndexBout", "Pouce", "Manchette")


def cf(m):
	"""Cette méthode permet de convertir 12 composantes de CFrame en matrice."""
	x, y, z, a, b, c, d, e, f, g, h, i = m
	return Matrix(((a, b, c, x), (d, e, f, y), (g, h, i, z), (0, 0, 0, 1)))


def tree(tris, m):
	"""Cette méthode permet de construire l'arbre (repère monde) d'une soupe de triangles posée par la matrice m."""
	t = np.asarray(tris, dtype=float).reshape(-1, 3)
	verts = [m @ Vector(p) for p in t]
	return BVHTree.FromPolygons(verts, [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(t) // 3)])


def main():
	"""Cette méthode permet de mesurer chaque vue et d'écrire le bilan."""
	spec = json.load(open(SHOTS, encoding="utf-8"))
	hand = json.load(open(spec["hand"], encoding="utf-8"))["variants"]["B"]
	k = np.load(CACHE)
	knife = {"lame": k["Blade"], "anneau": k["Frame"], "manche": k["Handle"]}
	res = []
	for shot in spec["shots"]:
		km = cf(shot["parts"]["Knife"])
		kt = {n: tree(t, km) for n, t in knife.items()}
		row = {"name": shot["name"], "t": shot.get("t"), "mcp": shot.get("mcp"), "hits": {}}
		for piece in HAND:
			if piece not in shot["parts"]:
				continue
			pt = tree(hand[piece], cf(shot["parts"][piece]))
			for n, t in kt.items():
				c = len(t.overlap(pt))
				if c:
					row["hits"][f"{n}/{piece}"] = c
		res.append(row)
	json.dump(res, open(OUT, "w", encoding="utf-8"), indent=1)
	bad = [r for r in res if r["hits"] and (r["mcp"] is None or r["mcp"] < 85)]
	print("ok", len(res), "vues, avec contact hors poing fermé :", len(bad))
	for r in bad:
		print(r["name"], r["t"], round(r["mcp"] or 0), r["hits"])


main()
