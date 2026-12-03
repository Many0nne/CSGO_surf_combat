"""Relève des mesures dans un .bsp Source (v19 à v21, CS:S et CS:GO, lumps LZMA compris ; pas le v25 de Momentum) :
boîte, rampes de surf, sols, entités (spawns, téléporteurs, pushes). Cf. docs/maps.md « Maps de surf de référence ».

Usage : python -I tools/map/bsp_measure.py <map.bsp> <sortie.json>
Ne lancer que sur un .bsp rangé seul dans son dossier (fichier téléchargé : donnée non sûre, rien n'y est exécuté).
Aucune géométrie n'est réutilisée : le JSON sert à des mesures et à une vue de dessus de référence.
"""

import json
import lzma
import math
import struct
import sys
from collections import defaultdict

SU = 0.12  # stud par unité Source


# Cette méthode permet de lire un lump lorsque le .bsp est éventuellement compressé en LZMA (format Valve).
def read_lump(data, lumps, i):
    ofs, length, _ver, fourcc = lumps[i]
    raw = data[ofs : ofs + length]
    if raw[:4] == b"LZMA":
        actual, lz = struct.unpack_from("<II", raw, 4)
        props = raw[12:17]
        alone = props + struct.pack("<Q", actual) + raw[17 : 17 + lz]
        return lzma.decompress(alone, format=lzma.FORMAT_ALONE)
    return raw


# Cette méthode permet de découper le texte du lump d'entités en dictionnaires clé/valeur.
def parse_entities(text):
    ents, cur = [], None
    for line in text.splitlines():
        line = line.strip()
        if line == "{":
            cur = {}
        elif line == "}":
            if cur is not None:
                ents.append(cur)
            cur = None
        elif cur is not None and line.startswith('"'):
            parts = line.split('"')
            if len(parts) >= 4:
                cur.setdefault(parts[1], parts[3])
    return ents


# Cette méthode permet de relever un .bsp et d'écrire le bilan JSON lorsqu'on étudie une map de référence.
def main(path, out):
    data = open(path, "rb").read()
    version = struct.unpack_from("<i", data, 4)[0]
    if data[:4] != b"VBSP" or version not in (19, 20, 21):
        sys.exit("format non pris en charge (%r v%d) : seuls les .bsp Source v19 à v21 sont lus" % (data[:4], version))
    lumps = [struct.unpack_from("<iiii", data, 8 + 16 * i) for i in range(64)]
    L = lambda i: read_lump(data, lumps, i)

    planes = [struct.unpack_from("<4fi", b, o) for b in [L(1)] for o in range(0, len(b), 20)]
    verts = [struct.unpack_from("<3f", b, o) for b in [L(3)] for o in range(0, len(b), 12)]
    edges = [struct.unpack_from("<2H", b, o) for b in [L(12)] for o in range(0, len(b), 4)]
    b = L(13)
    surfedges = struct.unpack_from("<%di" % (len(b) // 4), b, 0)
    texinfo = [struct.unpack_from("<16f2i", b, o) for b in [L(6)] for o in range(0, len(b), 72)]
    texdata = [struct.unpack_from("<3f5i", b, o) for b in [L(2)] for o in range(0, len(b), 32)]
    sdata = L(43)
    b = L(44)
    stab = struct.unpack_from("<%di" % (len(b) // 4), b, 0)

    # Cette méthode permet de donner le nom de texture d'un texinfo, pour écarter les textures outils.
    def texname(ti):
        if ti < 0:
            return ""
        td = texinfo[ti][17]
        if td < 0 or td >= len(texdata):
            return ""
        s = stab[texdata[td][3]]
        return sdata[s : sdata.index(b"\0", s)].decode("latin1").upper()

    models = [struct.unpack_from("<9f3i", b, o) for b in [L(14)] for o in range(0, len(b), 48)]
    fb = L(7) or L(58)
    faces = []
    for o in range(0, len(fb), 56):
        planenum, side, _on, firstedge, numedges, ti, disp = struct.unpack_from("<HBBihhh", fb, o)
        faces.append((planenum, side, firstedge, numedges, ti, disp))

    ents = parse_entities(L(0).decode("latin1", "replace"))
    world_faces = set(range(models[0][10], models[0][10] + models[0][11]))
    # faces des brush entities non solides ou mobiles à exclure de la géométrie (déclencheurs, portes…)
    model_class = {}
    for e in ents:
        m = e.get("model", "")
        if m.startswith("*"):
            model_class[int(m[1:])] = e.get("classname", "")
    solid_models = {0}
    for mi, cls in model_class.items():
        if cls in ("func_brush", "func_wall", "func_detail", "func_illusionary_solid", "func_breakable", "func_physbox"):
            solid_models.add(mi)
    # décalage (origin) de chaque brush entity : ses faces sont stockées dans son repère
    model_origin = {}
    for e in ents:
        m = e.get("model", "")
        if m.startswith("*") and "origin" in e:
            model_origin[int(m[1:])] = [float(c) for c in e["origin"].split()]
    solid_faces = {}
    for mi in solid_models:
        if mi < len(models):
            o = model_origin.get(mi, [0.0, 0.0, 0.0])
            for fi in range(models[mi][10], models[mi][10] + models[mi][11]):
                solid_faces[fi] = o

    polys = []
    for fi, (pn, side, fe, ne, ti, disp) in enumerate(faces):
        if fi not in solid_faces:
            continue
        flags = texinfo[ti][16] if ti >= 0 else 0
        name = texname(ti)
        if flags & (0x4 | 0x2 | 0x80 | 0x40 | 0x100 | 0x200) or name.startswith("TOOLS/"):
            continue
        nx, ny, nz, dist, _t = planes[pn]
        if side:
            nx, ny, nz = -nx, -ny, -nz
        pts = []
        for k in range(fe, fe + ne):
            se = surfedges[k]
            v = edges[se][0] if se >= 0 else edges[-se][1]
            o = solid_faces[fi]
            pts.append((verts[v][0] + o[0], verts[v][1] + o[1], verts[v][2] + o[2]))
        if len(pts) < 3:
            continue
        # aire par produit vectoriel
        ax = ay = az = 0.0
        p0 = pts[0]
        for i in range(1, len(pts) - 1):
            u = [pts[i][j] - p0[j] for j in range(3)]
            w = [pts[i + 1][j] - p0[j] for j in range(3)]
            ax += u[1] * w[2] - u[2] * w[1]
            ay += u[2] * w[0] - u[0] * w[2]
            az += u[0] * w[1] - u[1] * w[0]
        area = 0.5 * math.sqrt(ax * ax + ay * ay + az * az)
        if area < 1:
            continue
        polys.append({"n": [nx, ny, nz], "p": pts, "a": area, "disp": disp >= 0, "tex": name})

    # boîte du jeu = faces gardées
    xs = [p[0] for f in polys for p in f["p"]]
    ys = [p[1] for f in polys for p in f["p"]]
    zs = [p[2] for f in polys for p in f["p"]]
    bbox = [[min(xs), min(ys), min(zs)], [max(xs), max(ys), max(zs)]]

    # Cette méthode permet de regrouper des faces voisines (sommets communs à 1 unité près) de même nature.
    def clusters(idx, maxangle):
        key = lambda p: (round(p[0]), round(p[1]), round(p[2]))
        byv = defaultdict(list)
        for i in idx:
            for p in polys[i]["p"]:
                byv[key(p)].append(i)
        parent = {i: i for i in idx}

        # Cette méthode permet de retrouver le représentant d'un groupe (union-find) lorsqu'on fusionne des faces voisines.
        def find(i):
            while parent[i] != i:
                parent[i] = parent[parent[i]]
                i = parent[i]
            return i

        cosmax = math.cos(math.radians(maxangle))
        for lst in byv.values():
            for a in lst:
                for c in lst:
                    if a < c:
                        na, nc = polys[a]["n"], polys[c]["n"]
                        if na[0] * nc[0] + na[1] * nc[1] + na[2] * nc[2] >= cosmax:
                            ra, rc = find(a), find(c)
                            if ra != rc:
                                parent[ra] = rc
        groups = defaultdict(list)
        for i in idx:
            groups[find(i)].append(i)
        return list(groups.values())

    surf_idx = [i for i, f in enumerate(polys) if 0.08 < f["n"][2] < 0.7 and not f["disp"]]
    floor_idx = [i for i, f in enumerate(polys) if f["n"][2] >= 0.7]

    ramps = []
    for g in clusters(surf_idx, 35):
        area = sum(polys[i]["a"] for i in g)
        if area < 20000:  # < ~290 studs² : détail
            continue
        pts = [p for i in g for p in polys[i]["p"]]
        nzs = sum(polys[i]["n"][2] * polys[i]["a"] for i in g) / area
        ang = math.degrees(math.acos(max(-1, min(1, nzs))))
        zmin, zmax = min(p[2] for p in pts), max(p[2] for p in pts)
        # longueur le long de la rampe : aire / largeur de pente (largeur de pente = hauteur / sin(angle) par face)
        slope_w = []
        for i in g:
            fz = [p[2] for p in polys[i]["p"]]
            slope_w.append((max(fz) - min(fz)) / max(0.05, math.sqrt(1 - polys[i]["n"][2] ** 2)))
        sw = max(slope_w)
        planes_n = len({tuple(round(c, 2) for c in polys[i]["n"]) for i in g})
        ramps.append(
            {
                "faces": len(g),
                "planes": planes_n,
                "area_u2": round(area),
                "angle_deg": round(ang, 1),
                "z": [round(zmin), round(zmax)],
                "height_u": round(zmax - zmin),
                "slope_width_u": round(sw),
                "length_u": round(area / max(sw, 1)),
                "bbox_xy": [
                    [round(min(p[0] for p in pts)), round(min(p[1] for p in pts))],
                    [round(max(p[0] for p in pts)), round(max(p[1] for p in pts))],
                ],
                "ids": g,
            }
        )
    ramps.sort(key=lambda r: -r["area_u2"])

    floors = []
    for g in clusters(floor_idx, 25):
        area = sum(polys[i]["a"] for i in g)
        if area < 40000:  # < ~576 studs²
            continue
        pts = [p for i in g for p in polys[i]["p"]]
        floors.append(
            {
                "area_u2": round(area),
                "z": [round(min(p[2] for p in pts)), round(max(p[2] for p in pts))],
                "bbox_xy": [
                    [round(min(p[0] for p in pts)), round(min(p[1] for p in pts))],
                    [round(max(p[0] for p in pts)), round(max(p[1] for p in pts))],
                ],
                "ids": g,
            }
        )
    floors.sort(key=lambda r: -r["area_u2"])

    # entités utiles
    # Cette méthode permet de donner la boîte (unités Source) d'une brush entity lorsqu'on relève ses déclencheurs.
    def mbox(e):
        m = e.get("model", "")
        if not m.startswith("*"):
            return None
        mm = models[int(m[1:])]
        o = [float(c) for c in e.get("origin", "0 0 0").split()]
        return [[round(mm[0] + o[0]), round(mm[1] + o[1]), round(mm[2] + o[2])], [round(mm[3] + o[0]), round(mm[4] + o[1]), round(mm[5] + o[2])]]

    keep = {}
    counts = defaultdict(int)
    for e in ents:
        c = e.get("classname", "")
        counts[c] += 1
        if c.startswith("info_player") or c in ("info_teleport_destination", "info_target"):
            keep.setdefault(c, []).append({"o": e.get("origin"), "name": e.get("targetname")})
        elif c in ("trigger_teleport", "trigger_push", "trigger_hurt", "trigger_multiple", "func_door", "func_button", "trigger_gravity", "trigger_once", "func_water_analog", "func_rotating", "func_movelinear"):
            d = {"box": mbox(e)}
            for k in ("target", "speed", "pushdir", "damage", "spawnflags", "targetname", "filtername", "gravity"):
                if k in e:
                    d[k] = e[k]
            keep.setdefault(c, []).append(d)

    res = {
        "file": path,
        "version": version,
        "polys": len(polys),
        "bbox_u": [[round(c) for c in bbox[0]], [round(c) for c in bbox[1]]],
        "size_u": [round(bbox[1][i] - bbox[0][i]) for i in range(3)],
        "size_studs": [round((bbox[1][i] - bbox[0][i]) * SU) for i in range(3)],
        "ramps": ramps,
        "floors": floors,
        "entity_counts": dict(sorted(counts.items())),
        "entities": keep,
        "geom": [{"n": [round(c, 3) for c in f["n"]], "p": [[round(c, 1) for c in p] for p in f["p"]]} for f in polys],
    }
    json.dump(res, open(out, "w"))
    print(path, "v", version, "polys", len(polys), "size_u", res["size_u"], "studs", res["size_studs"])
    print("  ramps (>290 st2):", len(ramps), " floors (>576 st2):", len(floors))
    for r in ramps[:25]:
        print(
            "  ramp a=%6d st2 ang=%4.1f z=%s h=%4d st  L=%4d st  slope=%3d st  planes=%d bb=%s"
            % (r["area_u2"] * SU * SU, r["angle_deg"], [round(z * SU) for z in r["z"]], r["height_u"] * SU, r["length_u"] * SU, r["slope_width_u"] * SU, r["planes"], [[round(c * SU) for c in p] for p in r["bbox_xy"]])
        )
    for f in floors[:15]:
        print("  floor a=%6d st2 z=%s bb=%s" % (f["area_u2"] * SU * SU, [round(z * SU) for z in f["z"]], [[round(c * SU) for c in p] for p in f["bbox_xy"]]))
    print("  counts:", {k: v for k, v in res["entity_counts"].items() if not k.startswith(("prop_", "light", "env_", "ambient", "info_overlay", "keyframe", "move_rope", "point_", "logic_", "func_areaportal", "info_node"))})


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
