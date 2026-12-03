"""Relève le plan de Ski2 (réplique de surf_ski_2) depuis sa collision Source 2 et l'écrit en pièces Roblox.

Réutilise la machinerie de `extract_dizzy.py` (dalle par face plane, WedgePart par triangle, boîte par bloc de décor :
couverture sans trou par construction) avec les réglages de cette map. Sources hors dépôt (propriété de Valve) :
`worktrees/.archive/surf_ski_2.1/surf_ski_2.vpk` (port CS2 publié sur ModDB), extraction Source 2 Viewer dans
`worktrees/.tools/ski2_out`. Le dépôt ne garde que des cotes et des pièces, ni maillage ni texture de Valve.

    blender -b --factory-startup --python tools/map/extract_ski2.py -- \
        ../.tools/ski2_out tools/map/ski2_ents.json tools/map/ski2_layout.json

Écarts assumés par rapport à l'original (cf. docs/maps.md, « Ski2 ») : échelle uniforme 0,12 stud par unité Source
(les pentes des rampes sont donc gardées telles quelles), prison et salles secrètes non construites (hors de la boîte
du jeu, elles ne s'atteignaient qu'en téléporteur), téléporteurs et pickups d'armes remplacés par nos règles.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
# extract_dizzy se lance tout seul quand la ligne de commande porte « -- » : on l'importe sans arguments
_ARGV = sys.argv[:]
sys.argv = sys.argv[:1]
import extract_dizzy as ed  # noqa: E402

sys.argv = _ARGV

SU = 0.12 / 0.0254  # studs par mètre : 0,12 stud par unité Source (pouce)
INCH = 0.0254
CLIP_NAME = "physics_passbullets_playerclip"  # boîte du jeu : mur d'air qui enferme l'arène
LADDER_NAME = "physics_ladder"
MARGIN = 1.0  # m : tolérance autour de la boîte du jeu pour garder une pièce


# Cette méthode permet de donner la boîte englobante d'un objet (repère Blender, mètres). Les sommets sont lus
# directement : `bound_box` n'est pas à jour tant que le graphe de dépendances n'a pas été évalué.
def bounds(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


# Cette méthode permet de séparer un maillage en composantes connexes lorsqu'on veut trier les blocs un par un.
def components(bm):
    seen, comps = set(), []
    for v in bm.verts:
        if v in seen:
            continue
        stack, group = [v], []
        seen.add(v)
        while stack:
            w = stack.pop()
            group.append(w)
            for e in w.link_edges:
                x = e.other_vert(w)
                if x not in seen:
                    seen.add(x)
                    stack.append(x)
        comps.append(group)
    return comps


# Cette méthode permet de charger la collision de ski_2 en ne gardant que l'arène : tout ce qui est hors de la boîte
# du jeu (prison, salles secrètes) ne s'atteignait qu'en téléporteur et n'est pas construit.
def load_scene(src):
    sc = bpy.data.scenes.get("Ski2Hulls") or bpy.data.scenes.new("Ski2Hulls")
    bpy.context.window.scene = sc
    for o in list(sc.objects):
        bpy.data.objects.remove(o)
    bpy.ops.import_scene.gltf(filepath=os.path.join(src, "maps", "surf_ski_2", "world_physics.glb"))
    for o in sc.objects:
        if o.type == "MESH":
            o.data.transform(o.matrix_world)
            o.matrix_world.identity()

    clip = next(o for o in sc.objects if CLIP_NAME in o.name)
    lo, hi = bounds(clip)
    lo, hi = lo - Vector((MARGIN,) * 3), hi + Vector((MARGIN,) * 3)
    print("[ski2] boîte du jeu (studs) :", [round((hi[k] - lo[k]) * SU, 1) for k in range(3)])

    dropped = 0
    for o in sc.objects:
        if o.type != "MESH" or o is clip:
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
        kill = []
        for g in components(bm):
            c = sum((v.co for v in g), Vector()) / len(g)
            if not all(lo[k] <= c[k] <= hi[k] for k in range(3)):
                kill += list({f for v in g for f in v.link_faces})
                dropped += 1
        if kill:
            bmesh.ops.delete(bm, geom=kill, context="FACES")
        bm.to_mesh(o.data)
        bm.free()
    print("[ski2] blocs hors de la boîte écartés :", dropped)
    return sc


# Cette méthode permet de construire l'arbre de la géométrie solide (sans les échelles ni la boîte du jeu) lorsqu'on
# veut tirer des rayons dans la map relevée.
def solid_tree(sc):
    from mathutils.bvhtree import BVHTree

    solid = []
    for o in sc.objects:
        if o.type != "MESH" or LADDER_NAME in o.name or CLIP_NAME in o.name:
            continue
        sb = bmesh.new()
        sb.from_mesh(o.data)
        bmesh.ops.triangulate(sb, faces=sb.faces[:])
        for f in sb.faces:
            solid.append([v.co.copy() for v in f.verts])
        sb.free()
    verts = [p for t in solid for p in t]
    return BVHTree.FromPolygons(verts, [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(solid))])


# Cette méthode permet de poser chaque apparition sur son sol : le générateur a besoin de la hauteur du sol, pas de
# celle de l'entité source (elle flotte de 3 studs environ, et pas toujours de la même hauteur).
def spawn_floors(sc, spawns, z0, tree):
    down = Vector((0, 0, -1))
    missed = 0
    for s in spawns:
        bx, by = s[1] / SU, -s[3] / SU
        bz = s[2] / SU + z0
        loc, _n, _i, _d = tree.ray_cast(Vector((bx, by, bz + 0.1)), down, 20.0)
        if loc is None:
            missed += 1
            s.append(round(s[2], 2))
        else:
            s.append(round((loc.z - z0) * SU, 3))
    print("[ski2] apparitions posées sur le sol, sans sol dessous :", missed)
    return spawns


# Cette méthode permet de relever les échelles (brushes `physics_ladder`) en volumes de grimpe orientés hors du mur.
def ladders(src, z0, tree):
    sc = bpy.context.window.scene
    obj = next((o for o in sc.objects if LADDER_NAME in o.name), None)
    if obj is None:
        return []
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    out = []
    for g in components(bm):
        xs = [v.co.x for v in g]
        ys = [v.co.y for v in g]
        zs = [v.co.z for v in g]
        lo = Vector((min(xs), min(ys), min(zs)))
        hi = Vector((max(xs), max(ys), max(zs)))
        size = hi - lo
        center = (lo + hi) / 2
        thin = 0 if size.x <= size.y else 1  # axe mince = normale du mur (les échelles sont des plaques)
        n = Vector((1, 0, 0)) if thin == 0 else Vector((0, 1, 0))
        # le mur est du côté où un rayon court touche du solide : la grimpe regarde de l'autre côté
        probe = 1.2  # m
        inward = None
        for s in (1, -1):
            hitl, _n, _i, d = tree.ray_cast(center + n * s * 0.05, n * s, probe)
            if hitl is not None and (inward is None or d < inward[1]):
                inward = (s, d)
        s_out = -inward[0] if inward else 1
        look = n * s_out
        depth = 2.2 / SU  # volume de grimpe devant le mur (studs → m)
        over = 7.0 / SU  # dépassement au-dessus du haut du mur, sinon on reste coincé sous l'acrotère
        c = Vector((center.x, center.y, center.z + over / 2))
        c[thin] = center[thin] + s_out * depth / 2
        width = size[1 - thin]  # le long du mur
        out.append({
            "pos": [round(v, 2) for v in (c.x * SU, (c.z - z0) * SU, -c.y * SU)],
            # repère du volume : X le long du mur, Y la hauteur, Z la profondeur devant le mur
            "size": [round(max(width, 0.2) * SU, 2), round((size.z + over) * SU, 2), round(depth * SU, 2)],
            "look": [round(look.x, 3), 0.0, round(-look.y, 3)],
        })
    bm.free()
    print("[ski2] échelles :", len(out))
    return out


# Cette méthode permet de lire les apparitions de l'original (info_player_*) dans le relevé d'entités.
def spawns_from(ents_json):
    with open(ents_json, encoding="utf-8") as fh:
        ents = json.load(fh)["entities"]
    out = {}
    for cls, team in (("info_player_terrorist", "T"), ("info_player_counterterrorist", "CT")):
        pts = []
        for e in ents.get(cls, []):
            o = [float(v) for v in e["origin"].split()]
            yaw = float(e.get("angles", "0 0 0").split()[1])
            pts.append((o[0], o[1], o[2], yaw))
        out[team] = pts
    print("[ski2] apparitions :", {k: len(v) for k, v in out.items()})
    return out


# Cette méthode permet de régler l'extracteur de Dizzy pour ski_2 (échelle, repère, objets à écarter) : le relevé
# comme sa vérification passent par là.
def configure(src, ents_json=None):
    # échelle uniforme : les pentes de l'original (53° médian) sont gardées
    ed.H_SCALE = ed.V_SCALE = SU
    ed.Z_CUT = -1e9  # pas de coupe en hauteur (propre à la tour de Dizzy)
    ed.SKIP = (LADDER_NAME,)  # les échelles deviennent des volumes de grimpe, pas des dalles
    ed.CLIP = (CLIP_NAME,)
    ed.ENTITIES = {}
    ed.SPAWNS = spawns_from(ents_json) if ents_json else {}
    ed.load_scene = load_scene

    # Y = 0 au fond de la boîte du jeu (la chute) : tout le jeu est au-dessus
    sc = load_scene(src)
    clip = next(o for o in sc.objects if CLIP_NAME in o.name)
    lo, hi = bounds(clip)
    inner = sorted(set(round(v.co.z, 3) for v in clip.data.vertices))
    ed.Z0 = inner[1] if len(inner) > 1 else lo.z  # dessus de la dalle du fond
    print("[ski2] Y = 0 à z = %.3f m (%.1f studs sous le haut de la boîte)" % (ed.Z0, (hi.z - ed.Z0) * SU))
    ed.KILL_TOP_INCH = (ed.Z0 + 6.0 / SU) / INCH  # mort sous 6 studs au-dessus du fond
    return sc


def main(src, ents_json, out_path):
    configure(src, ents_json)
    data = ed.extract(src, out_path)
    data["source"] = "surf_ski_2 (port CS2, collision world_physics), relevé par tools/map/extract_ski2.py"
    data["scale"] = {"h": ed.H_SCALE, "v": ed.V_SCALE, "z0": round(ed.Z0, 4), "studs_per_source_unit": 0.12}
    data.pop("shaft", None)
    data.pop("cutY", None)
    tree = solid_tree(bpy.context.window.scene)
    data["ladders"] = ladders(src, ed.Z0, tree)
    # 7e champ d'une apparition : hauteur du sol sous le point (le générateur y pose les pieds)
    data["spawns"] = spawn_floors(bpy.context.window.scene, data["spawns"], ed.Z0, tree)
    ys = [p[4] for p in data["parts"]]
    print("[ski2] hauteurs des pièces : %.1f → %.1f studs" % (min(ys), max(ys)))
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))
    print("[ski2] écrit", out_path, ":", len(data["parts"]), "pièces")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1 :]
    main(args[0], args[1], args[2])
