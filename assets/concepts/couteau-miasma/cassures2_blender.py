# Lame (#694), cassures, reprise 1 : éclats de casse et non de découpe. Même méthode que cassures_blender.py (table
# écrite à la main, vraie matière enlevée par booléen exact, rien sous la chair, pointe intacte), mais chaque éclat est
# fait de plusieurs volumes convexes à facettes planes :
# - éclat du fil : conque plus longue que profonde, parois qui rejoignent le fil en biais (20 à 40°), plus mangée sur
#   une face que sur l'autre ;
# - entaille : fond à pans inégaux (un coin principal asymétrique à quatre pans + un ressaut décalé), contour brisé, et
#   une écaille mince enlevée sur une seule face, sur le biseau, autour de l'entaille ;
# - coin : deux ou trois pans de tailles et d'angles différents, contour en escalier.
#   blender -b --factory-startup --python cassures2_blender.py -- <dossier> <B|C>
#   → cassures/R1<N>/miasma_jonction.blend, cassures/R1<N>/eclats.json
import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, NIV = Path(ARGS[0]), ARGS[1]
SORTIE = ICI / "cassures" / (f"R2{NIV}" if os.environ.get("CASSES_R2") else f"R1{NIV}")
SORTIE.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(ICI / "jonction" / "J12" / "miasma_jonction.blend"))
sc = bpy.context.scene
lame = sc.objects["Lame"]
assert lame.matrix_world == lame.matrix_world.Identity(4)
BVH = BVHTree.FromPolygons([v.co.copy() for v in lame.data.vertices], [tuple(p.vertices) for p in lame.data.polygons])

# ── contour du fil, en boucle depuis la pointe (comme cassures_blender.py) ──
V = np.array([v.co[:] for v in lame.data.vertices])
fil = V[np.abs(V[:, 1]) < 0.013][:, [0, 2]]
fil = fil[np.argsort(np.arctan2(fil[:, 1] + 2.5, fil[:, 0]))]
_, keep = np.unique(np.round(fil, 4), axis=0, return_index=True)
fil = fil[np.sort(keep)]
fil = np.roll(fil, -int(np.argmin(fil[:, 1])), axis=0)
seg = np.r_[0, np.cumsum(np.hypot(*np.diff(np.r_[fil, fil[:1]], axis=0).T))]
PER = seg[-1]
s_fil = seg[:-1]
i_cd = int(np.argmax(np.where(fil[:, 1] > -0.6, fil[:, 0], -9)))
i_cg = int(np.argmax(fil[:, 1]))
i_md = i_cd + int(np.argmax(np.abs(fil[i_cd:i_cg, 0]) < 0.33))
i_mg = i_cg - int(np.argmax(np.abs(fil[i_cg::-1, 0]) < 0.33))
BORDS = {"droit": (s_fil[i_cd], 0.0), "haut_droit": (s_fil[i_cd], s_fil[i_md]),
         "haut_gauche": (s_fil[i_cg], s_fil[i_mg]), "gauche": (s_fil[i_cg], PER)}
LONG = {k: abs(b - a) for k, (a, b) in BORDS.items()}
FX = np.r_[fil[:, 0], fil[0, 0]]
FZ = np.r_[fil[:, 1], fil[0, 1]]


# Cette méthode permet de donner le point du fil à l'abscisse curviligne s.
def au(s):
    s = s % PER
    return np.array([np.interp(s, seg, FX), np.interp(s, seg, FZ)])


# Cette méthode permet de tester si un point (X, Z) est dans la silhouette de la lame (règle pair-impair).
def dedans(p):
    x, y = p
    ins = False
    for (x0, y0), (x1, y1) in zip(fil, np.roll(fil, -1, axis=0)):
        if (y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0 + 1e-12) + x0:
            ins = not ins
    return ins


# Cette méthode permet de donner, à la fraction f d'un bord, l'abscisse curviligne, le point du fil, la tangente et la
# normale vers l'intérieur.
def repere(bord, f):
    a, b = BORDS[bord]
    s = a + (b - a) * f
    p, q = au(s), au(s + 0.03)
    t = (q - p) / (np.linalg.norm(q - p) + 1e-12)
    n = np.array([-t[1], t[0]])
    if not dedans(p + 0.04 * n):
        n = -n
    return s, p, t, n


# Cette méthode permet de donner Y de la surface de la lame en (X, Z), sur la face sy (−1 avant, +1 arrière).
def surf_y(x, z, sy):
    hit = BVH.ray_cast(Vector((x, sy * 1.0, z)), Vector((0, -sy, 0)), 2.0)
    return hit[0].y if hit[0] is not None else 0.0


# ── table : bord, f, (L, d) en B, (L, d) en C, type, apex, face (−1 avant / +1 arrière qui perd le plus), niveaux ──
E = []


# Cette méthode permet d'ajouter un éclat à la table.
def ecl(bord, f, LB, dB, LC, dC, typ, apex, face, niv="BC"):
    E.append({"bord": bord, "f": f, "B": (LB, dB), "C": (LC, dC), "type": typ, "apex": apex, "face": face, "niv": niv})


# les 20 emplacements de B (arrêt A), conques un peu plus longues que profondes
ecl("gauche", 0.115, 0.11, 0.040, 0.13, 0.045, "fil", 0.2, -1)
ecl("gauche", 0.135, 0.14, 0.055, 0.16, 0.060, "fil", -0.25, 1)
ecl("gauche", 0.160, 0.09, 0.030, 0.10, 0.035, "fil", 0.1, -1)
ecl("gauche", 0.405, 0.12, 0.045, 0.14, 0.050, "fil", 0.3, 1)
ecl("gauche", 0.425, 0.20, 0.130, 0.22, 0.150, "entaille", -0.1, -1)
ecl("gauche", 0.448, 0.10, 0.035, 0.11, 0.040, "fil", 0.2, 1)
ecl("gauche", 0.620, 0.11, 0.040, 0.12, 0.045, "fil", -0.2, -1)
ecl("gauche", 0.645, 0.24, 0.170, 0.25, 0.180, "entaille", 0.15, 1)  # (plus profond : touche la chair)
ecl("gauche", 0.770, 0.16, 0.070, 0.18, 0.080, "fil", -0.3, -1)
ecl("gauche", 0.792, 0.22, 0.150, 0.24, 0.160, "entaille", 0.2, 1)
ecl("gauche", 0.848, 0.0, 0.0, 0.27, 0.260, "entaille", -0.1, -1, "C")  # C : traverse tout le biseau (0,26)
ecl("gauche", 0.815, 0.09, 0.030, 0.10, 0.035, "fil", 0.0, -1)
ecl("droit", 0.180, 0.12, 0.040, 0.13, 0.045, "fil", 0.25, 1)
ecl("droit", 0.200, 0.09, 0.030, 0.10, 0.035, "fil", -0.2, -1)
ecl("droit", 0.505, 0.18, 0.120, 0.24, 0.150, "entaille", -0.2, -1)  # C : traverse le biseau droit (0,15)
ecl("droit", 0.720, 0.14, 0.050, 0.15, 0.055, "fil", 0.1, 1)
ecl("droit", 0.745, 0.20, 0.120, 0.22, 0.130, "entaille", -0.25, -1)
ecl("haut_gauche", 0.45, 0.10, 0.035, 0.11, 0.040, "fil", 0.2, 1)
ecl("haut_droit", 0.40, 0.11, 0.040, 0.12, 0.045, "fil", -0.2, -1)
ecl("haut_gauche", 0.0, 0.22 if not os.environ.get("CASSES_R2") else 0.09, 0.10 if not os.environ.get("CASSES_R2") else 0.04,
    0.24, 0.11, "coin", 0.0, -1)  # arrêt B : la corne garde sa longueur (cassure de 0,15 au plus)
ecl("haut_droit", 0.0, 0.18 if not os.environ.get("CASSES_R2") else 0.11, 0.09 if not os.environ.get("CASSES_R2") else 0.05,
    0.18, 0.09, "coin", 0.0, 1)
# C seulement : bord droit plus entamé, tiers bas des deux bords mangé (morsures larges et peu profondes)
ecl("droit", 0.320, 0.0, 0.0, 0.12, 0.045, "fil", 0.15, -1, "C")
ecl("droit", 0.340, 0.0, 0.0, 0.09, 0.030, "fil", -0.2, 1, "C")
ecl("droit", 0.600, 0.0, 0.0, 0.13, 0.050, "fil", 0.0, 1, "C")
ecl("droit", 0.640, 0.0, 0.0, 0.18, 0.110, "entaille", 0.2, 1, "C")
ecl("droit", 0.850, 0.0, 0.0, 0.26, 0.042, "morsure", 0.1, -1, "C")
ecl("gauche", 0.905, 0.0, 0.0, 0.28, 0.042, "morsure", -0.15, 1, "C")
ecl("gauche", 0.710, 0.0, 0.0, 0.11, 0.040, "fil", 0.2, 1, "C")

# ── chair et veines (vue de face) ──
pts_chair = []
for nom in ("Bourrelet", "VeinesManche"):
    ob = sc.objects[nom]
    pts_chair += [(ob.matrix_world @ v.co) for v in ob.data.vertices]
kd = KDTree(len(pts_chair))
for i, p in enumerate(pts_chair):
    kd.insert((p.x, 0.0, p.z), i)
kd.balance()
PT = fil[0]
mat = lame.data.materials[0]
if os.environ.get("CASSES_R2"):  # arrêt B : faces de cassure en pierre non polie (matiere_blender, MIASMA_CASSE=1)
    with bpy.data.libraries.load(str(ICI / "cassures" / "base_casse.blend"), link=False) as (src_, dst_):
        dst_.materials = ["PierreCasse"]
    mat = dst_.materials[0]
ECAILLE = float(os.environ.get("CASSES_ECAILLE", "1.0"))  # facteur de profondeur des écailles


# Cette méthode permet de passer de points (le long, vers l'intérieur) du repère local à des points (X, Z).
def loc(p, t, n, pts):
    return np.array([p + t * a + n * b for a, b in pts])


# Cette méthode permet de donner les morceaux d'un éclat du fil (une conque) : contour (le long, vers l'intérieur),
# parois en biais (angles a1, a2 avec le fil) et fond à trois pans.
def conque(L, d, apex, a1=28, a2=34):
    g = max(L / 2 - d / math.tan(math.radians(a1)), -0.2 * L)
    dr = min(-L / 2 + d / math.tan(math.radians(a2)), 0.2 * L)
    c = apex * 0.25 * L
    return [[(-L / 2 - 0.01, -0.06), (L / 2 + 0.01, -0.06), (L / 2, 0.0), (max(g, c + 0.12 * L), 0.75 * d),
             (c + 0.05 * L, d), (min(dr, c - 0.1 * L), 0.8 * d), (-L / 2, 0.0)]]


# Cette méthode permet de donner les morceaux d'une entaille : coin principal asymétrique à quatre pans, ressaut
# décalé moins profond (marche), petite conque d'entrée de l'autre côté.
def entaille(L, d, apex):
    a = apex * L
    main = [(-L * 0.45, -0.06), (L * 0.42, -0.06), (L * 0.42, 0.0), (a + 0.22 * L, 0.42 * d), (a + 0.06 * L, 0.88 * d),
            (a - 0.03 * L, d), (a - 0.16 * L, 0.7 * d), (-L * 0.45, 0.0)]
    ressaut = [(L * 0.25, -0.06), (L * 0.62, -0.06), (L * 0.62, 0.0), (L * 0.5, 0.28 * d), (L * 0.33, 0.52 * d),
               (L * 0.22, 0.3 * d)]
    entree = [(-L * 0.62, -0.06), (-L * 0.3, -0.06), (-L * 0.32, 0.12 * d), (-L * 0.48, 0.16 * d), (-L * 0.62, 0.0)]
    return [main, ressaut, entree]


plan, refus, cutters = [], [], []


# Cette méthode permet d'ajouter un volume convexe : contour local à pleine profondeur sur la face qui perd le plus
# (y = ∓0,14) et réduit à kprof sur l'autre face.
def volume(nom, p, t, n, pts, face, kprof=0.55):
    c2 = loc(p, t, n, pts)
    bm = bmesh.new()
    for fy, k in ((-0.14 * face, 1.0), (0.14 * face, kprof)):
        cc = loc(p, t, n, [(a, b * k if b > 0 else b) for a, b in pts])
        for q in cc:
            bm.verts.new((float(q[0]), fy, float(q[1])))
    bmesh.ops.convex_hull(bm, input=bm.verts)
    me = bpy.data.meshes.new(nom)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(nom, me)
    sc.collection.objects.link(ob)
    cutters.append(ob)
    return c2


# Cette méthode permet d'ajouter une écaille : une couche mince enlevée sur une seule face (sy), sur le biseau autour de
# l'entaille, plan de cassure un peu incliné par rapport au biseau (profondeurs 0,006 à 0,016 sous la surface).
def ecaille(nom, p, t, n, L, d, sy):
    zone = [(-0.35 * L, 0.0), (0.4 * L, 0.0), (0.3 * L, 1.5 * d), (-0.15 * L, 1.75 * d)]
    prof = [0.004 * ECAILLE, 0.006 * ECAILLE, 0.016 * ECAILLE, 0.011 * ECAILLE]
    bm = bmesh.new()
    for (a, b), e in zip(zone, prof):
        q = p + t * a + n * b
        y = surf_y(float(q[0]), float(q[1]), sy)
        bm.verts.new((float(q[0]), y - sy * e, float(q[1])))
        bm.verts.new((float(q[0]), sy * 0.6, float(q[1])))
    bmesh.ops.convex_hull(bm, input=bm.verts)
    me = bpy.data.meshes.new(nom)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(nom, me)
    sc.collection.objects.link(ob)
    cutters.append(ob)


# Cette méthode permet d'ajouter un coin cassé en trois pans inégaux, contour en escalier : une grande cassure, puis
# deux plus petites décalées sur chacun des bords qui se rejoignent au coin.
def coin(nom, i_c, L, d, face):
    p = fil[i_c]
    s = s_fil[i_c]
    a, b = au(s - L), au(s + 0.75 * L)
    m = (a + b) / 2
    v = (p - m) / (np.linalg.norm(p - m) + 1e-12)
    w = np.array([-v[1], v[0]])
    pts = [a, m + v * 0.25 * d + w * 0.1 * L * np.sign(np.dot(a - m, w)), b, p + v * 0.2, a + v * 0.1, b + v * 0.1]
    out = [np.array(pts)]
    a2 = au(s - 1.45 * L)
    out.append(np.array([a2, a + (m - a) * 0.3 + v * 0.0, a + v * 0.12, a2 + v * 0.12, (a2 + a) / 2 - v * 0.035 + w * 0.0]))
    b2 = au(s + 1.15 * L)
    out.append(np.array([b, b2, b2 + v * 0.1, b + v * 0.1, (b + b2) / 2 - v * 0.028]))
    cs = []
    for k, c2 in enumerate(out):
        bm = bmesh.new()
        for fy, kk in ((-0.14 * face, 0.0), (0.14 * face, 0.3)):
            for q in c2 + (p - c2) * kk * (k == 0):
                bm.verts.new((float(q[0]), fy, float(q[1])))
        bmesh.ops.convex_hull(bm, input=bm.verts)
        me = bpy.data.meshes.new(f"{nom}_{k}")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(mat)
        ob = bpy.data.objects.new(f"{nom}_{k}", me)
        sc.collection.objects.link(ob)
        cutters.append(ob)
        cs.append(c2)
    return np.concatenate(cs)


for k, e in enumerate(E):
    if NIV not in e["niv"]:
        continue
    L, d = e[NIV]
    if L <= 0:
        continue
    if e["type"] == "coin":
        i_c = i_cg if e["bord"] == "haut_gauche" else i_cd
        p = fil[i_c]
        n0 = len(cutters)
        c2 = coin(f"e{k}", i_c, L, d, e["face"])
    else:
        s, p, t, n = repere(e["bord"], e["f"])
        if e["bord"].startswith("haut") and abs(p[0]) < 0.33:
            refus.append({"n": k, "raison": "trop près du manche"})
            continue
        if np.hypot(*(p - PT)) < 0.5:
            refus.append({"n": k, "raison": "pointe"})
            continue
        if e["type"] == "fil":
            pieces = conque(L, d, e["apex"])
        elif e["type"] == "morsure":  # large et peu profonde : le fil recule, trois pans
            pieces = conque(L, d, e["apex"], 18, 22) + conque(0.45 * L, 0.6 * d, -0.5)
            pieces[1] = [(a + 0.22 * L, b) for a, b in pieces[1]]
        else:
            pieces = entaille(L, d, e["apex"])
        c_all = np.concatenate([loc(p, t, n, pc) for pc in pieces])
        dmin = min(kd.find((q[0], 0.0, q[1]))[2] for q in c_all)
        if dmin < 0.04:
            refus.append({"n": k, "raison": f"chair à {dmin:.3f}"})
            continue
        n0 = len(cutters)
        c2 = np.concatenate([volume(f"e{k}_{j}", p, t, n, pc, e["face"]) for j, pc in enumerate(pieces)])
        if e["type"] == "entaille":
            ecaille(f"e{k}_ec", p, t, n, L, d, e["face"])
    plan.append({"n": len(plan) + 1, "table": k, "bord": e["bord"], "f": e["f"], "X": round(float(p[0]), 3),
                 "Z": round(float(p[1]), 3), "longueur": L, "profondeur": d, "type": e["type"],
                 "face": "avant" if e["face"] < 0 else "arriere", "volumes": len(cutters) - n0,
                 "contour": np.round(c2, 4).tolist()})


# Cette méthode permet de mesurer l'aire de la silhouette de face d'un maillage (grille de 0,004).
def aire_face(ob):
    me = ob.data
    vs = np.array([v.co[:] for v in me.vertices])[:, [0, 2]]
    G = 0.004
    gx, gz = np.arange(-1.5, 1.4, G), np.arange(-5.9, 0.7, G)
    occ = np.zeros((len(gz), len(gx)), bool)
    for pl in me.polygons:
        t = list(pl.vertices)
        for j in range(1, len(t) - 1):
            q = vs[[t[0], t[j], t[j + 1]]]
            i0, i1 = np.searchsorted(gx, q[:, 0].min()), np.searchsorted(gx, q[:, 0].max(), "right")
            j0, j1 = np.searchsorted(gz, q[:, 1].min()), np.searchsorted(gz, q[:, 1].max(), "right")
            if i1 <= i0 or j1 <= j0:
                continue
            xx, zz = np.meshgrid(gx[i0:i1], gz[j0:j1])
            a, b, c = q
            den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(den) < 1e-14:
                continue
            l1 = ((b[1] - c[1]) * (xx - c[0]) + (c[0] - b[0]) * (zz - c[1])) / den
            l2 = ((c[1] - a[1]) * (xx - c[0]) + (a[0] - c[0]) * (zz - c[1])) / den
            occ[j0:j1, i0:i1] |= (l1 >= 0) & (l2 >= 0) & (1 - l1 - l2 >= 0)
    return float(occ.sum() * G * G)


aire0 = aire_face(lame)
tri0 = sum(len(p.vertices) - 2 for p in lame.data.polygons)
bpy.context.view_layer.objects.active = lame
for ob in cutters:
    m = lame.modifiers.new("b", "BOOLEAN")
    m.operation, m.solver, m.object = "DIFFERENCE", "EXACT", ob
    m.material_mode = "TRANSFER"  # les faces de cassure gardent la matière de l'emporte-pièce
    with bpy.context.temp_override(object=lame):
        bpy.ops.object.modifier_apply(modifier="b")
for ob in cutters:
    bpy.data.objects.remove(ob)
aire1 = aire_face(lame)
tri1 = sum(len(p.vertices) - 2 for p in lame.data.polygons)
bm = bmesh.new()
bm.from_mesh(lame.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0008)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0008)
bm.to_mesh(lame.data)
nm = sum(1 for e_ in bm.edges if not e_.is_manifold)
print("NM", [tuple(round(c, 3) for c in ((e_.verts[0].co + e_.verts[1].co) / 2)) for e_ in bm.edges if not e_.is_manifold][:8])
bm.free()
par = {}
for e in plan:
    par.setdefault(e["bord"], {}).setdefault(e["type"], 0)
    par[e["bord"]][e["type"]] += 1
Ls, ds = [e["longueur"] for e in plan], [e["profondeur"] for e in plan]
part = {b: round(sum(e["longueur"] for e in plan if e["bord"] == b) / LONG[b], 3) for b in LONG}
info = {"niveau": NIV, "eclats": len(plan), "volumes": len(cutters), "par_bord_et_type": par,
        "longueur_min_med_max": [min(Ls), float(np.median(Ls)), max(Ls)],
        "profondeur_min_med_max": [min(ds), float(np.median(ds)), max(ds)],
        "part_entamee_par_bord": part, "aire_retiree_pct": round(100 * (aire0 - aire1) / aire0, 3),
        "triangles_avant_apres": [tri0, tri1], "aretes_non_manifold": nm, "refus": refus}
(SORTIE / "eclats.json").write_text(json.dumps({"info": info, "plan": plan, "fil": np.round(fil, 4).tolist()},
                                               indent=0, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(SORTIE / "miasma_jonction.blend"))
print("CASSURES", NIV, json.dumps(info, ensure_ascii=False))
