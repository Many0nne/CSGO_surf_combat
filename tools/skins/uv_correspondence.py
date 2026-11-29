"""Correspondance ancien -> nouveau dépliage d'une pièce, pour remap_textures.py, quand la triangulation a changé (#624).

repack_uv.py écrit cette correspondance triangle pour triangle, ce qui suppose les mêmes triangles. Ici, la géométrie est
la même mais les flancs ont pu être retriangulés : l'UV d'origine d'un sommet d'un nouveau triangle est lue sur le même
sommet dans une face ancienne de même nature, flanc (+Y ou -Y, dépliage affine sur tout le flanc) ou même quad du
pourtour (même centre). Écrit <objet>_old et <objet>_new (N, 3, 2) par triangle du nouveau dépliage.

Usage, une pièce à la fois (chacune a sa propre carte depuis #624 : deux pièces dans un même .npz se superposeraient
dans la carte transposée) :
  blender -b <nouveau.blend> --factory-startup --python tools/skins/uv_correspondence.py -- <ancien.blend> <sortie.npz>
    Stock
puis : uv run --with numpy --with pillow --with scipy tools/skins/remap_textures.py <sortie.npz> <cartes d'avant>
  <dossier> WOOD --check <aller-retour.png>   (écrit WOOD_*.png : à renommer en WOOD_STOCK_*.png)
"""

import sys

import bpy
import numpy as np

old_path, out, name = sys.argv[sys.argv.index("--") + 1 :]
if "," in name:
	sys.exit("uv_correspondence : une seule pièce par correspondance (une carte par pièce)")
names = [name]
with bpy.data.libraries.load(old_path) as (src, dst):
	dst.meshes = list(names)
old_meshes = dict(zip(names, dst.meshes))


# Cette méthode permet de nommer un coin de face par sa position et la nature de sa face (flanc et son côté, ou quad du
# pourtour par son centre) lorsqu'on cherche le même coin dans l'ancien dépliage.
def key_of(me, poly, vi, hw):
	co = me.vertices[vi].co
	ys = [me.vertices[v].co.y for v in poly.vertices]
	if len(poly.vertices) == 3 and all(abs(abs(y) - hw) < 1e-6 for y in ys):
		kind = ("cap", round(ys[0], 4))
	else:
		c = poly.center
		kind = ("rim", round(c.x, 5), round(c.y, 5), round(c.z, 5))
	return (round(co.x, 6), round(co.y, 6), round(co.z, 6)) + kind


data = {}
for n in names:
	new = bpy.data.objects[n].data
	old = old_meshes[n]
	hw = max(abs(v.co.y) for v in new.vertices)
	table = {}
	ouv = old.uv_layers.active.data
	for p in old.polygons:
		for li, vi in zip(p.loop_indices, p.vertices):
			table[key_of(old, p, vi, hw)] = tuple(ouv[li].uv)
	nuv = new.uv_layers.active.data
	new.calc_loop_triangles()
	o_tris, n_tris, miss = [], [], 0
	for t in new.loop_triangles:
		p = new.polygons[t.polygon_index]
		o, nn = [], []
		for li, vi in zip(t.loops, t.vertices):
			k = key_of(new, p, vi, hw)
			if k not in table:
				miss += 1
				break
			o.append(table[k])
			nn.append(tuple(nuv[li].uv))
		else:
			o_tris.append(o)
			n_tris.append(nn)
	data[n + "_old"] = np.array(o_tris, np.float64)
	data[n + "_new"] = np.array(n_tris, np.float64)
	print(f"[uv_correspondence] {n} : {len(n_tris)} triangles, {miss} triangle(s) sans correspondance")
np.savez(out, **data)
