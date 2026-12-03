"""Vérifie que le plan relevé de Ski2 (tools/map/ski2_layout.json) n'a ni trou ni surplus par rapport à la collision
d'origine, sans Studio : mêmes rayons tirés dans les deux géométries, premier impact comparé.

    blender -b --factory-startup --python tools/map/verify_ski2.py -- <dossier ski2_out> tools/map/ski2_layout.json

Trou : un rayon passe (ou touche plus loin) dans la reconstruction là où l'original l'arrête. Surplus : l'inverse.
Même méthode que `verify_dizzy.py` (dont les outils sont réutilisés), avec le repère et les objets de ski_2.
Code de sortie 1 s'il reste des écarts groupés.
"""

import json
import os
import sys

import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_ARGV = sys.argv[:]
sys.argv = sys.argv[:1]  # verify_dizzy et extract_dizzy se lancent seuls quand la ligne de commande porte « -- »
import extract_dizzy as ed  # noqa: E402
import extract_ski2 as sk  # noqa: E402
import verify_dizzy as vd  # noqa: E402

sys.argv = _ARGV

STEP = 2.0  # studs entre deux rayons (1 sur Dizzy : la map est ici 3 fois plus large)
LEVEL = 6.0  # studs entre deux hauteurs de rayons horizontaux


# Cette méthode permet de construire l'arbre de rayons de la collision d'origine (mêmes objets écartés que le relevé).
def original_tree(sc):
    verts, polys = [], []
    for o in sc.objects:
        if o.type != "MESH" or o.name.startswith(ed.SKIP):
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        for t, _ in ed.tri_list(bm.faces):
            polys.append((len(verts), len(verts) + 1, len(verts) + 2))
            verts += t
        bm.free()
    return BVHTree.FromPolygons(verts, polys)


# Cette méthode permet de lancer toute la vérification et de rendre le nombre d'écarts groupés.
def verify(src, layout_path):
    sc = sk.configure(src)
    layout = json.load(open(layout_path, encoding="utf-8"))
    orig = original_tree(sc)
    new, owner = vd.rebuilt_tree(layout)
    xs = [e[3] for e in layout["parts"]]
    ys = [e[4] for e in layout["parts"]]
    zs = [e[5] for e in layout["parts"]]
    x0, x1, z0, z1 = min(xs) - 20, max(xs) + 20, min(zs) - 20, max(zs) + 20
    y0, y1 = min(ys) + 2, max(ys) - 2
    rays = []
    x = x0
    while x < x1:
        z = z0
        while z < z1:
            rays.append((Vector((x, y1 + 200, z)), Vector((0, -1, 0))))
            z += STEP
        x += STEP
    y = y0
    while y < y1:
        z = z0
        while z < z1:
            rays.append((Vector((x0, y, z)), Vector((1, 0, 0))))
            rays.append((Vector((x1, y, z)), Vector((-1, 0, 0))))
            z += STEP
        x = x0
        while x < x1:
            rays.append((Vector((x, y, z0)), Vector((0, 0, 1))))
            rays.append((Vector((x, y, z1)), Vector((0, 0, -1))))
            x += STEP
        y += LEVEL
    holes, extras, culprits = vd.compare(orig, new, owner, rays, 3000.0)
    ch, ce = vd.clusters(holes), vd.clusters(extras)
    print("rayons %d, trous %d (%d groupes), surplus %d (%d groupes)" % (len(rays), len(holes), len(ch), len(extras), len(ce)))
    for name, cs in (("trou", ch), ("surplus", ce)):
        for n, c in cs[:15]:
            print("  %s x%d vers (%.0f, %.0f, %.0f)" % (name, n, c.x, c.y, c.z))
    count = {}
    for i in culprits:
        count[i] = count.get(i, 0) + 1
    by_role = {}
    for i, n in count.items():
        e = layout["parts"][i]
        k = "%s/%s/%s" % (e[0], e[1], "coin" if e[2] else "bloc")
        by_role[k] = by_role.get(k, 0) + n
    print("  surplus par pièce :", sorted(by_role.items(), key=lambda kv: -kv[1])[:10])
    return len(ch) + len(ce)


if "--" in sys.argv:
    args = sys.argv[sys.argv.index("--") + 1 :]
    sys.exit(1 if verify(args[0], args[1]) else 0)
