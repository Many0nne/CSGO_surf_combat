# Préparation Roblox (#694), étape 1 : écarts géométriques haut / bas par pièce et par zone (distance de chaque sommet
# haut à la surface basse et inversement, en unités Blender = studs à l'export 1:1). Veines du manche : écart veine par
# veine (chaque veine haute contre sa veine basse) et bouts des pointes (distance du bout haut au maillage bas).
#   blender -b --factory-startup --python roblox1_mesures.py -- <dossier>   → roblox/mesures_geo.json
import json
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ICI = Path(sys.argv[sys.argv.index("--") + 1 :][0])
R = ICI / "roblox"
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox.blend"))
sc = bpy.context.scene
C = np.load(R / "veines_courbes.npz")


# Cette méthode permet de lire les sommets monde et les triangles d'un objet (filtrés par une liste de faces).
def geo(ob, faces=None):
    me = ob.data
    mw = ob.matrix_world
    vs = np.array([tuple(mw @ v.co) for v in me.vertices])
    polys = [tuple(p.vertices) for i, p in enumerate(me.polygons) if faces is None or i in faces]
    return vs, polys


# Cette méthode permet de mesurer l'écart d'un nuage de points à une surface (max, p99, médiane) lorsque les points sont
# donnés en monde ; renvoie aussi le point du max.
def ecart(pts, vs, polys):
    t = BVHTree.FromPolygons([Vector(v) for v in vs], polys)
    d = np.array([(t.find_nearest(Vector(p))[3] or 0.0) for p in pts])
    i = int(d.argmax())
    return {"max": round(float(d.max()), 4), "p99": round(float(np.percentile(d, 99)), 4),
            "med": round(float(np.median(d)), 4), "ou_max": [round(float(x), 3) for x in pts[i]]}, d


res = {}
PAIRES = {"Lame": ["Lame_H"], "Chair": ["Bourrelet_H"], "VeinesManche": ["VeinesManche_H"],
          "Bande": ["Bande_H", "Poignee_H"], "Pommeau": ["Pommeau_H"]}
ZONES = {"Chair": [("oeil_et_lame_basse", -9, -0.9), ("lame_milieu", -0.9, -0.35), ("jonction", -0.35, 9)]}
for bas, hauts in PAIRES.items():
    vb, pb = geo(sc.objects[bas])
    vh_l, ph = [], []
    for h in hauts:
        v, p = geo(sc.objects[h])
        ph += [tuple(i + sum(len(x) for x in vh_l) for i in f) for f in p]
        vh_l.append(v)
    vh = np.concatenate(vh_l)
    e_hb, d_hb = ecart(vh, vb, pb)
    e_bh, _ = ecart(vb, vh, ph)
    res[bas] = {"haut_vers_bas": e_hb, "bas_vers_haut": e_bh}
    for nz, z0, z1 in ZONES.get(bas, []):
        m = (vh[:, 2] >= z0) & (vh[:, 2] < z1)
        res[bas]["zone_" + nz] = {"max": round(float(d_hb[m].max()), 4), "p99": round(float(np.percentile(d_hb[m], 99)), 4)}
    if bas == "Chair":  # pourtour de l'œil (paupière, 0,33 à 0,50 du centre dans le plan XZ) et racines proches (0,50 à 0,80)
        oc = sc.objects["OeilCentre"].matrix_world.translation
        dxz = np.hypot(vh[:, 0] - oc.x, vh[:, 2] - oc.z)
        for nz, r0, r1 in (("pourtour_oeil", 0.33, 0.50), ("racines_oeil", 0.50, 0.80)):
            m = (dxz >= r0) & (dxz < r1)
            res[bas]["zone_" + nz] = {"max": round(float(d_hb[m].max()), 4), "p99": round(float(np.percentile(d_hb[m], 99)), 4),
                                      "med": round(float(np.median(d_hb[m])), 4)}
    print("ECART", bas, json.dumps(res[bas]))

# ── veines : veine par veine ──
vH, _ = geo(sc.objects["VeinesManche_H"])
obB = sc.objects["VeinesManche"]
vB = np.array([tuple(obB.matrix_world @ v.co) for v in obB.data.vertices])
fveine = np.zeros(len(obB.data.polygons), int)
obB.data.attributes["veine"].data.foreach_get("value", fveine)
polysB = [tuple(p.vertices) for p in obB.data.polygons]
par_type, bouts, o_h, o_c, trop = {}, [], 0, 0, []
for iv, m in enumerate(C["n"]):
    nom = str(C["nom"][iv])
    nv_h = 16 * m + 2  # 16 points par anneau en J12, plus deux bouts
    bloc = vH[o_h : o_h + nv_h]
    dessus = np.r_[[r * 16 + j for r in range(m) for j in range(14)], [16 * m, 16 * m + 1]]
    pts = bloc[dessus]  # sans le dessous enfoui (absent du bas)
    o_h += nv_h
    pl = [polysB[i] for i in np.nonzero(fveine == iv)[0]]
    t = BVHTree.FromPolygons([Vector(v) for v in vB], pl)
    d = np.array([(t.find_nearest(Vector(p))[3] or 0.0) for p in pts])
    tp = par_type.setdefault(nom, {"max": 0.0, "p99": []})
    tp["max"] = max(tp["max"], round(float(d.max()), 4))
    tp["p99"].append(float(np.percentile(d, 99)))
    # bas → haut (géométrie en trop : dents) : sommets bas de la veine contre la veine haute complète
    ring_h = [(r * 16 + j, r * 16 + (j + 1) % 16, (r + 1) * 16 + (j + 1) % 16, (r + 1) * 16 + j) for r in range(m - 1) for j in range(16)]
    ring_h += [(16 * m, (j + 1) % 16, j) for j in range(16)] + [(16 * m + 1, (m - 1) * 16 + j, (m - 1) * 16 + (j + 1) % 16) for j in range(16)]
    th = BVHTree.FromPolygons([Vector(v) for v in bloc], ring_h)
    vb_i = sorted({i for f in pl for i in f})
    db = np.array([th.find_nearest(Vector(vB[i]))[3] for i in vb_i])
    trop.append((float(db.max()), nom, iv, [round(float(x), 3) for x in vB[vb_i[int(db.argmax())]]]))
    if C["pointe"][iv]:
        bout = bloc[16 * m + 1]  # sommet du bout (éventail de fin)
        bouts.append(float(t.find_nearest(Vector(bout))[3]))
    o_c += m
for tp in par_type.values():
    tp["p99"] = round(max(tp["p99"]), 4)
res["veines_par_type"] = par_type
trop.sort(reverse=True)
res["veines_en_trop_pires"] = [{"ecart": round(t_[0], 4), "type": t_[1], "veine": t_[2], "ou": t_[3]} for t_ in trop[:10]]
print("TROP", json.dumps(res["veines_en_trop_pires"]))
res["bouts_pointes"] = {"n": len(bouts), "ecart_max": round(max(bouts), 4), "ecart_med": round(float(np.median(bouts)), 4),
                        "plus_de_0_01": int(sum(b > 0.01 for b in bouts))}
# arêtes libres des veines basses (hors bords enfouis voulus) : nombre de bords ouverts par veine attendu = 2 côtés
(R / "mesures_geo.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print("VEINES", json.dumps({"par_type": par_type, "bouts": res["bouts_pointes"]}))
