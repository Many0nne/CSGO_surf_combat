"""Relève les cotes de surf_ski_2 (collision du monde, port CS2) et en sort des vues de dessus et de côté.

À lancer sans interface (la session Blender de l'utilisateur serait figée) :
    blender -b --factory-startup --python tools/map/ski2_survey.py -- <ski2_out> <sortie.json> <dossier_vues>
où <ski2_out> est la sortie de Source2Viewer-CLI (cf. docs/maps.md). Aucune géométrie de Valve n'entre dans le dépôt :
seules des cotes (JSON) et des vues de référence en sortent.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

SU = 0.12 / 0.0254  # studs par mètre : 0,12 stud par unité Source (pouce), échelle du relevé #646
SURF_MIN = 0.08  # composante verticale de la normale : filtre des faces de surf (cf. bsp_measure.py)
SURF_MAX = 0.7


# Cette méthode permet de vider la scène de départ lorsqu'on importe la collision dans un Blender neuf.
def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


# Cette méthode permet de regrouper les triangles coplanaires qui se touchent, pour mesurer des faces entières
# (une rampe est une face, pas deux triangles).
def plane_groups(bm, tol_n=0.002, tol_d=0.05):
    key_of = {}
    for f in bm.faces:
        n = f.normal
        if n.length < 1e-6:
            continue
        n = n.normalized()
        d = n.dot(f.verts[0].co)
        key_of[f] = (round(n.x / tol_n), round(n.y / tol_n), round(n.z / tol_n), round(d / tol_d))
    parent = {}

    # Cette méthode permet de retrouver le représentant d'un groupe (union-find) lorsqu'on fusionne des triangles.
    def find(a):
        while parent.get(a, a) != a:
            parent[a] = parent.get(parent[a], parent[a])
            a = parent[a]
        return a

    for f in key_of:
        parent.setdefault(f, f)
    for f in key_of:
        for e in f.edges:
            for g in e.link_faces:
                if g is not f and key_of.get(g) == key_of[f]:
                    ra, rb = find(f), find(g)
                    if ra is not rb:
                        parent[ra] = rb
    groups = {}
    for f in key_of:
        groups.setdefault(find(f), []).append(f)
    return groups


# Cette méthode permet de donner longueur, hauteur et pente d'un groupe de triangles coplanaires (en studs et degrés).
def face_size(faces):
    n = faces[0].normal.normalized()
    pts = [v.co for f in faces for v in f.verts]
    zs = [p.z for p in pts]
    height = (max(zs) - min(zs)) * SU
    # longueur = extension horizontale le long de la ligne de niveau de la face
    horiz = Vector((n.x, n.y, 0.0))
    if horiz.length < 1e-6:
        along = Vector((1.0, 0.0, 0.0))
    else:
        along = Vector((-n.y, n.x, 0.0)).normalized()
    ps = [p.x * along.x + p.y * along.y for p in pts]
    length = (max(ps) - min(ps)) * SU
    area = sum(f.calc_area() for f in faces) * SU * SU
    slope = math.degrees(math.acos(min(1.0, abs(n.z))))
    return length, height, area, slope, n


# Cette méthode permet de relever la collision et d'écrire le bilan JSON lorsqu'on étudie la map de référence.
def survey(src, out_json):
    clear()
    glb = os.path.join(src, "maps", "surf_ski_2", "world_physics.glb")
    bpy.ops.import_scene.gltf(filepath=glb)
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    print("[survey] objets :", len(objs))

    bm = bmesh.new()
    for o in objs:
        me = o.data.copy()
        me.transform(o.matrix_world)
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.normal_update()
    print("[survey] triangles :", len(bm.faces))

    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    box = {
        "x_studs": (max(xs) - min(xs)) * SU,
        "y_studs": (max(ys) - min(ys)) * SU,
        "z_studs": (max(zs) - min(zs)) * SU,
        "min_m": [min(xs), min(ys), min(zs)],
        "max_m": [max(xs), max(ys), max(zs)],
    }

    groups = plane_groups(bm)
    surf, floors, walls = [], [], []
    for faces in groups.values():
        length, height, area, slope, n = face_size(faces)
        item = {
            "length": round(length, 1),
            "height": round(height, 1),
            "area": round(area, 1),
            "slope": round(slope, 1),
            "nz": round(n.z, 3),
            "center": [round(c * SU, 1) for c in (sum((v.co for f in faces for v in f.verts), Vector()) / sum(len(f.verts) for f in faces))],
        }
        if SURF_MIN <= abs(n.z) <= SURF_MAX:
            surf.append(item)
        elif abs(n.z) > SURF_MAX:
            floors.append(item)
        else:
            walls.append(item)

    # Cette méthode permet de résumer une liste de faces par ses quantiles lorsqu'on compare aux maps de référence.
    def quant(vals):
        if not vals:
            return None
        vals = sorted(vals)
        q = lambda p: vals[min(len(vals) - 1, int(p * len(vals)))]
        return {"med": round(q(0.5), 1), "d9": round(q(0.9), 1), "max": round(vals[-1], 1)}

    big = [s for s in surf if s["area"] >= 400]  # faces de surf jouables (pas les copeaux)
    data = {
        "source": "surf_ski_2 (port CS2, collision du monde) — cotes seules, aucune géométrie reprise",
        "scale": {"studs_per_source_unit": 0.12, "studs_per_meter": round(SU, 3)},
        "box": {k: (round(v, 1) if isinstance(v, float) else [round(c, 2) for c in v]) for k, v in box.items()},
        "counts": {"surf_faces": len(surf), "surf_faces_400": len(big), "floors": len(floors), "walls": len(walls)},
        "surf": {
            "length": quant([s["length"] for s in big]),
            "height": quant([s["height"] for s in big]),
            "slope": quant([s["slope"] for s in big]),
        },
        "surf_faces": sorted(big, key=lambda s: -s["area"])[:60],
        "floors_top": sorted([f for f in floors if f["area"] >= 2000], key=lambda f: -f["area"])[:40],
    }
    with open(out_json, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    print("[survey] écrit", out_json)
    print("[survey] boîte (studs) :", {k: data["box"][k] for k in ("x_studs", "y_studs", "z_studs")})
    print("[survey] faces de surf >=400 studs² :", len(big), data["surf"])
    bm.free()
    return objs


# Cette méthode permet de rendre des vues orthographiques de la collision (Workbench, quelques secondes) pour la planche.
def views(src, outdir):
    # Blender résout un chemin de rendu relatif depuis le .blend (ici aucun) : les vues partiraient à la racine du disque
    outdir = os.path.abspath(outdir)
    os.makedirs(outdir, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 1600
    scene.render.film_transparent = False
    scene.display.shading.light = "STUDIO"
    scene.display.shading.show_cavity = True
    scene.display.shading.color_type = "SINGLE"
    scene.display.shading.single_color = (0.62, 0.62, 0.60)

    # la boîte de ciel est un mur d'air (physics_passbullets_playerclip) : elle masquerait toute la map
    for o in list(scene.objects):
        if "playerclip" in o.name:
            bpy.data.objects.remove(o)
    objs = [o for o in scene.objects if o.type == "MESH"]
    lo = Vector((min(min((o.matrix_world @ Vector(c)).x for c in o.bound_box) for o in objs),
                 min(min((o.matrix_world @ Vector(c)).y for c in o.bound_box) for o in objs),
                 min(min((o.matrix_world @ Vector(c)).z for c in o.bound_box) for o in objs)))
    hi = Vector((max(max((o.matrix_world @ Vector(c)).x for c in o.bound_box) for o in objs),
                 max(max((o.matrix_world @ Vector(c)).y for c in o.bound_box) for o in objs),
                 max(max((o.matrix_world @ Vector(c)).z for c in o.bound_box) for o in objs)))
    mid = (lo + hi) / 2
    size = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)

    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = size * 1.05
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam

    shots = {
        "dessus": (Vector((mid.x, mid.y, hi.z + size)), (0.0, 0.0, 0.0)),
        "cote_x": (Vector((mid.x, lo.y - size, mid.z)), (math.pi / 2, 0.0, 0.0)),
        "cote_y": (Vector((hi.x + size, mid.y, mid.z)), (math.pi / 2, 0.0, math.pi / 2)),
    }
    for name, (loc, rot) in shots.items():
        cam.location = loc
        cam.rotation_euler = rot
        scene.render.filepath = os.path.join(outdir, "ski2_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("[survey] vue", scene.render.filepath)


# Cette méthode permet de dessiner le plan de dessus (hauteur en couleur, rampes de surf teintées) lorsqu'on veut lire
# la map sans sa boîte de ciel, qui masque tout en vue orthographique.
def plan(outdir, ents_json=None, step_studs=1.0):
    from mathutils.bvhtree import BVHTree

    outdir = os.path.abspath(outdir)
    os.makedirs(outdir, exist_ok=True)
    bm = bmesh.new()
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        me = o.data.copy()
        me.transform(o.matrix_world)
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.normal_update()
    tree = BVHTree.FromBMesh(bm)

    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    lo, hi = Vector((min(xs), min(ys), min(zs))), Vector((max(xs), max(ys), max(zs)))
    step = step_studs / SU
    nx, ny = int((hi.x - lo.x) / step) + 1, int((hi.y - lo.y) / step) + 1
    print("[plan] grille", nx, "x", ny)

    # la map est enfermée dans une boîte de ciel : partir sous son plafond, et traiter son fond comme du vide
    top = hi.z - 10.0 / SU
    bottom = lo.z + 5.0 / SU
    down = Vector((0, 0, -1))
    pix = [0.0] * (nx * ny * 4)
    zmin, zmax = top, bottom
    cells = []
    for j in range(ny):
        for i in range(nx):
            org = Vector((lo.x + i * step, lo.y + j * step, top))
            hit = None
            for _ in range(24):  # traverse les plafonds jusqu'à la première surface tournée vers le haut
                loc, nor, _idx, _d = tree.ray_cast(org, down)
                if loc is None:
                    break
                if nor.z > 0.25 and loc.z > bottom:  # sol, palier ou rampe de surf (fond de la boîte exclu)
                    hit = (loc.z, nor.z)
                    break
                org = loc + down * 0.01
            cells.append(hit)
            if hit:
                zmin, zmax = min(zmin, hit[0]), max(zmax, hit[0])

    # échelle de couleur sur les hauteurs vraiment occupées (2e au 98e centile) : le fond de la boîte écraserait tout
    hs = sorted(h[0] for h in cells if h)
    if hs:
        zmin, zmax = hs[int(0.02 * len(hs))], hs[int(0.98 * (len(hs) - 1))]
    span = max(1e-6, zmax - zmin)
    for k, hit in enumerate(cells):
        i, j = k % nx, k // nx
        o = ((ny - 1 - j) * nx + i) * 4  # image Blender : première ligne en bas
        if not hit:
            pix[o : o + 4] = [0.04, 0.04, 0.05, 1.0]
            continue
        t = min(1.0, max(0.0, (hit[0] - zmin) / span))
        # dégradé sombre (bas) → clair (haut) ; rampes de surf en ocre, sols et paliers en gris bleuté
        if 0.08 <= hit[1] <= 0.7:
            col = [0.25 + 0.75 * t, 0.16 + 0.5 * t, 0.05 + 0.25 * t]
        else:
            col = [0.12 + 0.72 * t, 0.16 + 0.76 * t, 0.22 + 0.74 * t]
        pix[o : o + 4] = col + [1.0]

    # repères : graduations tous les 100 studs sur les bords
    for s in range(0, int((hi.x - lo.x) * SU), 100):
        i = int(s / step_studs)
        for j in range(0, 8):
            for row in (j, ny - 1 - j):
                o = ((ny - 1 - row) * nx + min(i, nx - 1)) * 4
                pix[o : o + 4] = [1.0, 1.0, 1.0, 1.0]
    for s in range(0, int((hi.y - lo.y) * SU), 100):
        j = int(s / step_studs)
        for i in range(0, 8):
            for col in (i, nx - 1 - i):
                o = ((ny - 1 - min(j, ny - 1)) * nx + col) * 4
                pix[o : o + 4] = [1.0, 1.0, 1.0, 1.0]

    # entités : apparitions, arrivées de téléporteur, déclencheurs, rampes tournantes (repère x = +y source, y = -x)
    if ents_json:
        with open(ents_json, encoding="utf-8") as fh:
            ents = json.load(fh)["entities"]
        marks = [
            ("info_player_terrorist", (0.2, 1.0, 0.3), 4),
            ("info_player_counterterrorist", (0.3, 0.9, 1.0), 4),
            ("info_teleport_destination", (1.0, 0.3, 0.9), 5),
            ("trigger_teleport", (1.0, 0.25, 0.2), 3),
            ("func_rotating", (1.0, 0.9, 0.1), 5),
        ]
        for cls, col, rad in marks:
            for e in ents.get(cls, []):
                p = e.get("studs")
                if not p:
                    continue
                i = int((p[1] - lo.x * SU) / step_studs)
                j = int((-p[0] - lo.y * SU) / step_studs)
                for dj in range(-rad, rad + 1):
                    for di in range(-rad, rad + 1):
                        if di * di + dj * dj > rad * rad:
                            continue
                        ii, jj = i + di, j + dj
                        if 0 <= ii < nx and 0 <= jj < ny:
                            o = ((ny - 1 - jj) * nx + ii) * 4
                            pix[o : o + 4] = list(col) + [1.0]

    img = bpy.data.images.new("plan", nx, ny, alpha=True)
    img.pixels = pix
    img.filepath_raw = os.path.join(outdir, "ski2_plan.png")
    img.file_format = "PNG"
    img.save()
    print("[plan] écrit", img.filepath_raw, "| hauteurs", round(zmin * SU, 1), "→", round(zmax * SU, 1), "studs")
    bm.free()


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    src, out_json, outdir = args[0], args[1], args[2]
    ents_json = args[3] if len(args) > 3 else None
    survey(src, out_json)
    plan(outdir, ents_json)
    views(src, outdir)
