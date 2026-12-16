# Lame (#694), cassures, arrêt A : éclats sur les bords de la lame, en vraie géométrie (matière enlevée, facettes
# planes), placés un par un depuis la table ECLATS (pas de tirage au hasard). Chaque éclat est l'enveloppe convexe de
# deux contours de morsure (face avant −Y et face arrière +Y, de profondeurs différentes : l'éclat part d'une face,
# comme sur du silex), soustraite de la lame (booléen exact). Base : la scène de la jonction validée (J12), chair et
# veines figées. Contrôles : aucun éclat à moins de 0,04 de la chair ou des veines (vue de face), rien à moins de 0,15
# du pied du manche sur le bord supérieur, pointe intacte.
#   blender -b --factory-startup --python cassures_blender.py -- <dossier> <A|B>
#   → cassures/<N>/miasma_jonction.blend (scène, lue par cassures_rendu.py), cassures/<N>/eclats.json (plan, mesures)
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI, NIV = Path(ARGS[0]), ARGS[1]
SORTIE = ICI / "cassures" / NIV
SORTIE.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(ICI / "jonction" / "J12" / "miasma_jonction.blend"))
sc = bpy.context.scene
lame = sc.objects["Lame"]
mw = lame.matrix_world
assert mw == mw.Identity(4)

# ── contour du fil (sommets à |Y| < 0,013), en boucle, départ à la pointe ──
V = np.array([v.co[:] for v in lame.data.vertices])
fil = V[np.abs(V[:, 1]) < 0.013][:, [0, 2]]
ang = np.arctan2(fil[:, 1] + 2.5, fil[:, 0])
fil = fil[np.argsort(ang)]
_, keep = np.unique(np.round(fil, 4), axis=0, return_index=True)
fil = fil[np.sort(keep)]
i_tip = int(np.argmin(fil[:, 1]))
fil = np.roll(fil, -i_tip, axis=0)
seg = np.r_[0, np.cumsum(np.hypot(*np.diff(np.r_[fil, fil[:1]], axis=0).T))]
PER = seg[-1]
s_fil = seg[:-1]
i_cd = int(np.argmax(np.where(fil[:, 1] > -0.6, fil[:, 0], -9)))  # coin haut droit
i_cg = int(np.argmax(fil[:, 1]))  # coin haut gauche (pointe de la corne)
i_md = i_cd + int(np.argmax(np.abs(fil[i_cd:i_cg, 0]) < 0.33))  # manche, côté droit (X < 0,33)
i_mg = i_cg - int(np.argmax(np.abs(fil[i_cg::-1, 0]) < 0.33))  # manche, côté gauche
BORDS = {  # (début, fin) en abscisse curviligne, du haut vers le bas ou du coin vers le manche
    "droit": (s_fil[i_cd], 0.0), "haut_droit": (s_fil[i_cd], s_fil[i_md]),
    "haut_gauche": (s_fil[i_cg], s_fil[i_mg]), "gauche": (s_fil[i_cg], PER)}
LONG = {k: abs(b - a) for k, (a, b) in BORDS.items()}


# Cette méthode permet de tester si un point (X, Z) est dans la silhouette de la lame (règle pair-impair).
def dedans(p):
    x, y = p
    ins = False
    for (x0, y0), (x1, y1) in zip(fil, np.roll(fil, -1, axis=0)):
        if (y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0 + 1e-12) + x0:
            ins = not ins
    return ins


# Cette méthode permet de donner, à la fraction f d'un bord, le point du fil, la tangente et la normale vers
# l'intérieur de la lame (plan X, Z).
def repere(bord, f):
    a, b = BORDS[bord]
    s = (a + (b - a) * f) % PER
    p = np.array([np.interp(s, seg, np.r_[fil[:, 0], fil[0, 0]]), np.interp(s, seg, np.r_[fil[:, 1], fil[0, 1]])])
    q = np.array([np.interp(s + 0.03, seg, np.r_[fil[:, 0], fil[0, 0]]), np.interp(s + 0.03, seg, np.r_[fil[:, 1], fil[0, 1]])])
    t = (q - p) / (np.linalg.norm(q - p) + 1e-12)
    n = np.array([-t[1], t[0]])
    if not dedans(p + 0.04 * n):
        n = -n
    return p, t, n


# ── table des éclats : bord, fraction (du haut), longueur, profondeur, type, apex (−0,5 à 0,5 le long), face qui
# perd le plus (−1 avant, +1 arrière), niveaux où il existe. Répartition : le gauche plus abîmé que le droit, groupes de
# deux ou trois puis de longs tronçons intacts, le bas plus mangé que le haut, deux entailles franches (A), quatre ou
# cinq et les coins cassés (B). ──
E = []


# Cette méthode permet d'ajouter un éclat à la table (dimensions A et B).
def ecl(bord, f, LA, dA, LB, dB, typ, apex, face, niv="AB"):
    E.append({"bord": bord, "f": f, "A": (LA, dA), "B": (LB, dB), "type": typ, "apex": apex, "face": face, "niv": niv})


# bord gauche (le plus abîmé)
ecl("gauche", 0.115, 0.06, 0.025, 0.09, 0.04, "fil", 0.2, -1)
ecl("gauche", 0.135, 0.09, 0.04, 0.12, 0.055, "fil", -0.25, 1)
ecl("gauche", 0.160, 0.0, 0.0, 0.07, 0.03, "fil", 0.1, -1, "B")
ecl("gauche", 0.405, 0.07, 0.03, 0.10, 0.045, "fil", 0.3, 1)
ecl("gauche", 0.425, 0.11, 0.05, 0.20, 0.13, "entaille", -0.1, -1)
ecl("gauche", 0.448, 0.0, 0.0, 0.08, 0.035, "fil", 0.2, 1, "B")
ecl("gauche", 0.620, 0.06, 0.03, 0.09, 0.04, "fil", -0.2, -1)
ecl("gauche", 0.645, 0.14, 0.08, 0.24, 0.17, "entaille", 0.15, 1)
ecl("gauche", 0.770, 0.10, 0.05, 0.14, 0.07, "fil", -0.3, -1)
ecl("gauche", 0.792, 0.08, 0.04, 0.22, 0.15, "entaille", 0.2, 1, "AB")
ecl("gauche", 0.815, 0.0, 0.0, 0.07, 0.03, "fil", 0.0, -1, "B")
# bord droit (moins abîmé, pas aux mêmes hauteurs)
ecl("droit", 0.180, 0.07, 0.03, 0.10, 0.04, "fil", 0.25, 1)
ecl("droit", 0.200, 0.0, 0.0, 0.07, 0.03, "fil", -0.2, -1, "B")
ecl("droit", 0.505, 0.13, 0.07, 0.18, 0.12, "entaille", -0.2, -1)
ecl("droit", 0.720, 0.09, 0.04, 0.12, 0.05, "fil", 0.1, 1)
ecl("droit", 0.745, 0.06, 0.025, 0.20, 0.12, "entaille", -0.25, -1)
# bords supérieurs (loin du manche)
ecl("haut_gauche", 0.45, 0.0, 0.0, 0.08, 0.035, "fil", 0.2, 1, "B")
ecl("haut_droit", 0.40, 0.07, 0.03, 0.09, 0.04, "fil", -0.2, -1)
# coins hauts
ecl("haut_gauche", 0.0, 0.08, 0.04, 0.22, 0.10, "coin", 0.0, -1)
ecl("haut_droit", 0.0, 0.0, 0.0, 0.18, 0.09, "coin", 0.0, 1, "B")

# ── chair et veines (vue de face) : distance minimale aux éclats ──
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


# Cette méthode permet de construire le contour (X, Z) de la morsure d'un éclat, à une profondeur d : bord extérieur
# hors de la lame, fond en une ou deux facettes, apex décalé le long du bord.
def contour(p, t, n, L, d, typ, apex):
    if typ == "coin":
        return None
    a = apex * L
    out = [p - t * L * 0.75 - n * 0.06, p + t * L * 0.75 - n * 0.06]
    if typ == "entaille":  # deux facettes en V, apex profond
        inner = [p + t * (L / 2), p + t * a + n * d, p - t * (L / 2)]
    else:  # éclat du fil : fond en deux pans inégaux
        inner = [p + t * (L / 2), p + t * (a + 0.18 * L) + n * d * 0.85, p + t * (a - 0.12 * L) + n * d,
                 p - t * (L / 2)]
    return out + inner


# Cette méthode permet de construire le contour d'un coin cassé : la pointe du coin est enlevée par deux pans,
# à la distance L le long des deux bords qui s'y rejoignent.
def contour_coin(i_c, L, d):
    p = fil[i_c]
    k1 = int(np.searchsorted(s_fil, (s_fil[i_c] - L) % PER)) % len(fil)
    k2 = int(np.searchsorted(s_fil, (s_fil[i_c] + L * 0.8) % PER)) % len(fil)
    a, b = fil[k1], fil[k2]
    m = (a + b) / 2
    vers = (p - m) / (np.linalg.norm(p - m) + 1e-12)
    mid = m + vers * (np.linalg.norm(p - m) - d) * 0.45
    return [a, mid, b, p + vers * 0.15, a + (a - p) * 0.05 + vers * 0.08, b + (b - p) * 0.05 + vers * 0.08]


plan, refus = [], []
cutters = []
for k, e in enumerate(E):
    if NIV not in e["niv"]:
        continue
    L, d = e[NIV]
    if L <= 0:
        continue
    if e["type"] == "coin":
        i_c = i_cg if e["bord"] == "haut_gauche" else i_cd
        c2 = np.array(contour_coin(i_c, L, d))
        p, t, n = fil[i_c], np.array([1.0, 0.0]), np.array([0.0, -1.0])
    else:
        p, t, n = repere(e["bord"], e["f"])
        c2 = np.array(contour(p, t, n, L, d, e["type"], e["apex"]))
    # exclusions
    if e["bord"].startswith("haut") and abs(p[0]) < 0.33 and e["type"] != "coin":
        refus.append({"n": k, "raison": "trop près du manche"})
        continue
    if np.hypot(*(p - PT)) < 0.5:
        refus.append({"n": k, "raison": "pointe"})
        continue
    dmin = 9.0
    for q in np.linspace(c2.min(0), c2.max(0), 6):
        pass
    for q in c2:
        dmin = min(dmin, kd.find((q[0], 0.0, q[1]))[2])
    for u in np.linspace(0, 1, 12):
        q = c2[len(c2) // 2] * u + p * (1 - u)
        dmin = min(dmin, kd.find((q[0], 0.0, q[1]))[2])
    if dmin < 0.04:
        refus.append({"n": k, "raison": f"chair à {dmin:.3f}"})
        continue
    # enveloppe convexe : contour à pleine profondeur sur la face qui perd le plus, à 55 % sur l'autre
    bm = bmesh.new()
    for face_y, kprof in ((-0.14 * e["face"], 1.0), (0.14 * e["face"], 0.55)):
        cc = c2 if kprof == 1.0 else p + (c2 - p) * np.array([[1.0, 1.0]]) * 0 + (c2 - p) * kprof
        if e["type"] == "coin":
            cc = c2 if kprof == 1.0 else c2 + (fil[i_c] - c2) * 0.35
        for q in cc:
            bm.verts.new((float(q[0]), face_y, float(q[1])))
    bmesh.ops.convex_hull(bm, input=bm.verts)
    me = bpy.data.meshes.new(f"eclat{k}")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(f"eclat{k}", me)
    sc.collection.objects.link(ob)
    cutters.append(ob)
    plan.append({"n": len(plan) + 1, "table": k, "bord": e["bord"], "f": e["f"], "X": round(float(p[0]), 3),
                 "Z": round(float(p[1]), 3), "longueur": L, "profondeur": d, "type": e["type"],
                 "face": "avant" if e["face"] < 0 else "arriere", "contour": np.round(c2, 4).tolist()})


# Cette méthode permet de mesurer l'aire de la silhouette de face d'un maillage (pixels de 0,004 sur une grille).
def aire_face(ob):
    me = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    vs = np.array([v.co[:] for v in me.vertices])[:, [0, 2]]
    tris = [list(p.vertices) for p in me.polygons]
    G = 0.004
    gx, gz = np.arange(-1.5, 1.4, G), np.arange(-5.9, 0.7, G)
    occ = np.zeros((len(gz), len(gx)), bool)
    for t in tris:
        q = vs[t[:3]]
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
    ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh_clear()
    return float(occ.sum() * G * G)


aire0 = aire_face(lame)
tri0 = sum(len(p.vertices) - 2 for p in lame.data.polygons)
bpy.context.view_layer.objects.active = lame
for ob in cutters:
    m = lame.modifiers.new("b", "BOOLEAN")
    m.operation, m.solver, m.object = "DIFFERENCE", "EXACT", ob
    with bpy.context.temp_override(object=lame):
        bpy.ops.object.modifier_apply(modifier="b")
for ob in cutters:
    bpy.data.objects.remove(ob)
aire1 = aire_face(lame)
tri1 = sum(len(p.vertices) - 2 for p in lame.data.polygons)
bm = bmesh.new()
bm.from_mesh(lame.data)
nm = sum(1 for e_ in bm.edges if not e_.is_manifold)
bm.free()
# mesures
par = {}
for e in plan:
    par.setdefault(e["bord"], {}).setdefault(e["type"], 0)
    par[e["bord"]][e["type"]] += 1
Ls = [e["longueur"] for e in plan]
ds = [e["profondeur"] for e in plan]
part = {b: round(sum(e["longueur"] for e in plan if e["bord"] == b) / LONG[b], 3) for b in LONG}
info = {"niveau": NIV, "eclats": len(plan), "par_bord_et_type": par,
        "longueur_min_med_max": [min(Ls), float(np.median(Ls)), max(Ls)],
        "profondeur_min_med_max": [min(ds), float(np.median(ds)), max(ds)],
        "longueur_des_bords": {b: round(v, 3) for b, v in LONG.items()}, "part_entamee_par_bord": part,
        "aire_retiree_pct": round(100 * (aire0 - aire1) / aire0, 3), "triangles_avant_apres": [tri0, tri1],
        "aretes_non_manifold": nm, "refus": refus}
(SORTIE / "eclats.json").write_text(json.dumps({"info": info, "plan": plan, "fil": np.round(fil, 4).tolist()},
                                               indent=0, ensure_ascii=False), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(SORTIE / "miasma_jonction.blend"))
print("CASSURES", NIV, json.dumps(info, ensure_ascii=False))
