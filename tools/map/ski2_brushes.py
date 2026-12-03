"""Relève les brushes de surf_ski_2 (le .bsp CS:GO publié, v21) : un solide convexe par élément construit par le mappeur.

    python -I tools/map/ski2_brushes.py <surf_ski_2_GO.bsp> tools/map/ski2_brushes.json

Pourquoi les brushes et pas la collision du port CS2 (cf. docs/maps.md, « Ski2 ») : la collision CS2 est un maillage
recousu (705 morceaux dont 130 non convexes et 149 ouverts), dont le relevé face par face avait donné des blocs
imbriqués et des murs dans les rampes. Le lump des brushes garde, lui, les solides du mappeur : une rampe = un prisme.

Sortie (studs, repère Roblox : X = x source, Y = z source, Z = -y source, puis recentré : Y = 0 au fond de la boîte du
jeu, X et Z centrés sur elle) :
- `brushes` : id, rôle (voir ROLES), modèle (0 = monde, sinon l'entité qui le porte), sommets, faces (indices de
  sommets dans l'ordre, normale sortante), pente de surf la plus raide, faces de surf ;
- `entities` : apparitions, échelles, téléporteurs, rampes tournantes, déclencheurs, chacun avec sa position ;
- `box` : la boîte du jeu (murs d'air du mappeur qui enferment l'arène).
Ne lancer que sur un .bsp rangé seul dans son dossier (fichier téléchargé : donnée non sûre, rien n'y est exécuté).
"""

import json
import math
import struct
import sys
from collections import Counter

SU = 0.12  # stud par unité Source (échelle du relevé #646, pentes gardées)
EPS = 0.01  # unités Source

# drapeaux de contenu Source (bspflags.h)
SOLID, WINDOW, GRATE, WATER = 0x1, 0x2, 0x8, 0x20
PLAYERCLIP, MONSTERCLIP = 0x10000, 0x20000
DETAIL, LADDER = 0x8000000, 0x20000000


# Cette méthode permet de lire un lump (non compressé dans ce .bsp ; refuse un lump LZMA plutôt que de le mal lire).
def lump(data, i):
    ofs, length, ver, _ = struct.unpack_from("<iiii", data, 8 + 16 * i)
    raw = data[ofs : ofs + length]
    if raw[:4] == b"LZMA":
        sys.exit("lump %d compressé : non pris en charge" % i)
    return raw, ver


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


# Cette méthode permet de calculer les sommets d'un solide convexe donné par ses plans (normale sortante, distance)
# lorsqu'on reconstruit un brush : intersections de trois plans gardées si elles sont dans tous les autres.
def brush_vertices(planes):
    pts = []
    n = len(planes)
    for i in range(n):
        for j in range(i + 1, n):
            for k in range(j + 1, n):
                a, b, c = planes[i][0], planes[j][0], planes[k][0]
                bc = cross(b, c)
                det = dot(a, bc)
                if abs(det) < 1e-9:
                    continue
                ca, ab = cross(c, a), cross(a, b)
                p = [(planes[i][1] * bc[t] + planes[j][1] * ca[t] + planes[k][1] * ab[t]) / det for t in range(3)]
                if all(dot(pl[0], p) - pl[1] <= EPS for pl in planes):
                    if not any(max(abs(p[t] - q[t]) for t in range(3)) < 0.05 for q in pts):
                        pts.append(p)
    return pts


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


# Cette méthode permet de construire les faces d'un brush (sommets d'un plan rangés dans l'ordre autour de la normale)
# lorsqu'on veut le dessiner ou le découper en pièces.
def brush_faces(planes, pts):
    faces = []
    for pi, (normal, dist) in enumerate(planes):
        idx = [i for i, p in enumerate(pts) if abs(dot(normal, p) - dist) < 0.05]
        if len(idx) < 3:
            continue
        c = [sum(pts[i][t] for i in idx) / len(idx) for t in range(3)]
        # repère dans le plan de la face
        ref = (1, 0, 0) if abs(normal[0]) < 0.9 else (0, 1, 0)
        u = cross(normal, ref)
        lu = math.sqrt(dot(u, u))
        u = (u[0] / lu, u[1] / lu, u[2] / lu)
        v = cross(normal, u)
        idx.sort(key=lambda i: math.atan2(dot([pts[i][t] - c[t] for t in range(3)], v),
                                          dot([pts[i][t] - c[t] for t in range(3)], u)))
        faces.append((normal, idx, pi))
    return faces


# Cette méthode permet de passer un point Source (pouces, Z en haut) en studs dans le repère Roblox (Y en haut).
def to_studs(p, shift):
    return [round(p[0] * SU - shift[0], 3), round(p[2] * SU - shift[1], 3), round(-p[1] * SU - shift[2], 3)]


# Cette méthode permet de passer une normale Source en repère Roblox.
def to_dir(n):
    return [round(n[0], 5), round(n[2], 5), round(-n[1], 5)]


# Cette méthode permet de lire une origine d'entité "x y z" (pouces).
def vec(text):
    try:
        v = [float(t) for t in text.split()]
        return v if len(v) == 3 else None
    except (AttributeError, ValueError):
        return None


# Cette méthode permet de lire le .bsp et de rendre ses brushes en solides convexes (unités Source, origine des
# entités appliquée), ses entités et ses modèles.
def load(path):
    data = open(path, "rb").read()
    if data[:4] != b"VBSP" or struct.unpack_from("<i", data, 4)[0] not in (20, 21):
        sys.exit("format non pris en charge : .bsp Source v20 ou v21 attendu")

    raw, _ = lump(data, 1)
    planes = [struct.unpack_from("<3ffi", raw, o) for o in range(0, len(raw), 20)]
    raw, _ = lump(data, 18)
    brushes = [struct.unpack_from("<iii", raw, o) for o in range(0, len(raw), 12)]
    raw, _ = lump(data, 19)
    sides = [struct.unpack_from("<HhhBB", raw, o) for o in range(0, len(raw), 8)]
    raw, _ = lump(data, 14)
    models = [struct.unpack_from("<9f3i", raw, o) for o in range(0, len(raw), 48)]
    raw, _ = lump(data, 5)
    nodes = [struct.unpack_from("<3i", raw, o) for o in range(0, len(raw), 32)]
    raw, lver = lump(data, 10)
    lsize = 32 if lver == 1 else 56
    leaves = [struct.unpack_from("<i", raw, o)[0:1] + struct.unpack_from("<HH", raw, o + 24) for o in range(0, len(raw), lsize)]
    raw, _ = lump(data, 17)
    leafbrushes = [struct.unpack_from("<H", raw, o)[0] for o in range(0, len(raw), 2)]
    raw, _ = lump(data, 0)
    ents = parse_entities(raw.rstrip(b"\x00").decode("latin-1"))
    # matière de chaque côté : texinfo → texdata → table des noms
    raw, _ = lump(data, 6)
    texinfo_data = [struct.unpack_from("<i", raw, o + 68)[0] for o in range(0, len(raw), 72)]
    raw, _ = lump(data, 2)
    texdata_name = [struct.unpack_from("<i", raw, o + 12)[0] for o in range(0, len(raw), 32)]
    raw, _ = lump(data, 44)
    name_ofs = [struct.unpack_from("<i", raw, o)[0] for o in range(0, len(raw), 4)]
    strings, _ = lump(data, 43)

    # Cette méthode permet de donner le nom de matière d'un côté de brush (texinfo), en minuscules.
    def material(texinfo):
        if texinfo < 0 or texinfo >= len(texinfo_data):
            return ""
        td = texinfo_data[texinfo]
        if td < 0 or td >= len(texdata_name):
            return ""
        o = name_ofs[texdata_name[td]]
        return strings[o : strings.index(b"\x00", o)].decode("latin-1").lower()
    print("[brushes] plans %d, brushes %d, côtés %d, modèles %d, entités %d"
          % (len(planes), len(brushes), len(sides), len(models), len(ents)))

    # modèle de chaque brush : parcours de l'arbre de chaque modèle jusqu'à ses feuilles
    owner = {}
    for mi, m in enumerate(models):
        stack = [m[9]]
        while stack:
            nd = stack.pop()
            if nd < 0:
                leaf = leaves[-1 - nd]
                for k in range(leaf[1], leaf[1] + leaf[2]):
                    owner.setdefault(leafbrushes[k], mi)
                continue
            stack += [nodes[nd][1], nodes[nd][2]]

    model_ent = {0: {"classname": "worldspawn"}}
    for e in ents:
        mdl = e.get("model", "")
        if mdl.startswith("*"):
            model_ent[int(mdl[1:])] = e

    # solides convexes, en unités Source, origine des entités appliquée
    solids = []
    for bi, (first, num, contents) in enumerate(brushes):
        pls, mats = [], []
        for s in sides[first : first + num]:
            if s[3]:  # côté de biseau (ajouté pour la collision, tangent) : ne change pas le solide
                continue
            nx, ny, nz, dist, _t = planes[s[0]]
            pls.append(((nx, ny, nz), dist))
            mats.append(material(s[1]))
        pts = brush_vertices(pls)
        if len(pts) < 4:
            continue
        mi = owner.get(bi, -1)
        ent = model_ent.get(mi, {})
        o = vec(ent.get("origin", "")) if mi > 0 else None
        if o:
            pts = [[p[0] + o[0], p[1] + o[1], p[2] + o[2]] for p in pts]
            pls = [(n, d + dot(n, o)) for n, d in pls]
        solids.append({"bi": bi, "contents": contents, "model": mi, "ent": ent, "planes": pls, "pts": pts,
                       "mats": mats})
    return solids, ents, models


def main(path, out):
    solids, ents, models = load(path)
    mat_count = Counter(m for s in solids for m in s["mats"])
    print("[brushes] matières :", mat_count.most_common(25))
    print("[brushes] solides :", len(solids), "| par modèle :", dict(Counter(s["model"] for s in solids).most_common(8)))
    print("[brushes] contenus :", {hex(k): v for k, v in Counter(s["contents"] for s in solids).most_common(12)})
    # boîte du jeu : l'intérieur des 6 murs de ciel (toolsskybox) qui enferment l'arène ; ce .bsp n'a pas de murs
    # d'air (la boîte `passbullets_playerclip` du port CS2 a été ajoutée par le portage)
    sky = [s for s in solids if s["model"] == 0 and "tools/toolsskybox" in s["mats"]]
    outer_lo = [min(p[t] for s in sky for p in s["pts"]) for t in range(3)]
    outer_hi = [max(p[t] for s in sky for p in s["pts"]) for t in range(3)]
    lo, hi = list(outer_lo), list(outer_hi)
    for s in sky:
        slo = [min(p[t] for p in s["pts"]) for t in range(3)]
        shi = [max(p[t] for p in s["pts"]) for t in range(3)]
        thin = min(range(3), key=lambda t: shi[t] - slo[t])
        if abs(slo[thin] - outer_lo[thin]) < 1:
            lo[thin] = max(lo[thin], shi[thin])
        else:
            hi[thin] = min(hi[thin], slo[thin])
    print("[brushes] murs de ciel : %d, intérieur %s studs" % (len(sky), [round((hi[t] - lo[t]) * SU, 1) for t in range(3)]))
    sky_ids = {s["bi"] for s in sky}
    # recentrage : fond de la boîte à Y = 0, boîte centrée en X et Z (studs Roblox)
    shift = [(lo[0] + hi[0]) / 2 * SU, lo[2] * SU, -(lo[1] + hi[1]) / 2 * SU]

    # Cette méthode permet de dire si un point Source est dans la boîte du jeu (marge d'une unité).
    def inside(p):
        return all(lo[t] - 1 <= p[t] <= hi[t] + 1 for t in range(3))

    out_brushes, roles = [], Counter()
    for s in solids:
        c = s["contents"]
        cls = s["ent"].get("classname", "?")
        center = [sum(p[t] for p in s["pts"]) / len(s["pts"]) for t in range(3)]
        if s["bi"] in sky_ids:
            role = "sky"
        elif s["model"] == 0:
            if c & LADDER:
                role = "ladder"
            elif c & PLAYERCLIP and not c & SOLID:
                role = "clip"
            elif c & WATER:
                role = "water"
            elif c & (SOLID | WINDOW | GRATE):
                role = "solid"
            else:
                role = "other"
        elif cls.startswith("trigger_") or cls in ("func_buyzone", "func_bomb_target"):
            role = "trigger"
        elif cls == "func_rotating":
            role = "rotating"
        elif cls in ("func_illusionary",):
            role = "illusionary"
        else:
            role = "entity"
        where = "arena" if inside(center) else "outside"
        faces = brush_faces(s["planes"], s["pts"])
        surf = [i for i, (n, _, _) in enumerate(faces) if 0.08 <= n[2] <= 0.7]
        steep = max((math.degrees(math.acos(min(1.0, faces[i][0][2]))) for i in surf), default=None)
        roles[(role, where)] += 1
        out_brushes.append({
            "id": s["bi"],
            "role": role,
            "where": where,
            "model": s["model"],
            "entity": {k: s["ent"][k] for k in ("classname", "targetname", "maxspeed", "spawnflags", "target") if k in s["ent"]} if s["model"] else None,
            "contents": c,
            "verts": [to_studs(p, shift) for p in s["pts"]],
            "faces": [{"n": to_dir(n), "v": idx, "m": s["mats"][pi]} for n, idx, pi in faces],
            "surf": surf,
            "surfSlope": round(steep, 1) if steep is not None else None,
        })
    print("[brushes] rôles :", dict(sorted(roles.items())))

    # entités utiles au plan
    keep = ("info_player_terrorist", "info_player_counterterrorist", "info_teleport_destination", "func_rotating",
            "trigger_teleport", "trigger_hurt", "trigger_push", "func_ladder", "game_player_equip", "light_environment")
    out_ents = []
    for e in ents:
        cls = e.get("classname", "")
        if cls not in keep:
            continue
        o = vec(e.get("origin", "")) or [0, 0, 0]
        item = {k: e[k] for k in ("classname", "targetname", "target", "angles", "maxspeed", "speed", "pushdir") if k in e}
        item["pos"] = to_studs(o, shift)
        item["inArena"] = inside(o)
        mdl = e.get("model", "")
        if mdl.startswith("*"):
            m = models[int(mdl[1:])]
            a = [m[0] + o[0], m[1] + o[1], m[2] + o[2]]
            b = [m[3] + o[0], m[4] + o[1], m[5] + o[2]]
            p1, p2 = to_studs(a, shift), to_studs(b, shift)
            item["min"] = [min(p1[t], p2[t]) for t in range(3)]
            item["max"] = [max(p1[t], p2[t]) for t in range(3)]
        out_ents.append(item)
    print("[brushes] entités gardées :", dict(Counter(e["classname"] for e in out_ents)))

    data = {
        "source": "surf_ski_2_GO.bsp (CS:GO, v21), lump des brushes ; relevé par tools/map/ski2_brushes.py",
        "frame": "studs, X = x source, Y = z source, Z = -y source, × 0,12 ; Y = 0 au fond de la boîte du jeu, X et Z centrés",
        "scale": SU,
        "shift": [round(v, 3) for v in shift],
        # bornes rangées par axe (Z = -y source : le min Source donne le max Roblox)
        "box": {"min": [min(a, b) for a, b in zip(to_studs(lo, shift), to_studs(hi, shift))],
                "max": [max(a, b) for a, b in zip(to_studs(lo, shift), to_studs(hi, shift))]},
        "brushes": out_brushes,
        "entities": out_ents,
    }
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))
    print("[brushes] écrit", out, ":", len(out_brushes), "brushes")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
