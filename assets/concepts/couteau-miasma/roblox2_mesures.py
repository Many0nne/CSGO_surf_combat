# Préparation Roblox (#694), étape 2 : densité de texels (px par stud) et coutures des pièces cuites.
# Couture : arête dont les deux faces ont des UV différentes ; on lit les cartes de part et d'autre (à 2 px de l'arête,
# vers l'intérieur de chaque face) au milieu de l'arête : écart de couleur (0-255) et écart d'angle des normales
# reconstruites en monde (repère tangent de chaque côté). Recouvrement d'UV : triangles qui se chevauchent (rastérisés).
#   blender -b --factory-startup --python roblox2_mesures.py -- <dossier>   → roblox/mesures_cuisson.json
import json
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ICI = Path(sys.argv[sys.argv.index("--") + 1 :][0])
R = ICI / "roblox"
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_cuit.blend"))
PIECES = ["LameFace", "LameDos", "LameBords", "Chair", "VeinesManche", "Bande", "Pommeau"]
res = {}
q_ = lambda a, p: round(float(np.percentile(a, p)), 1) if len(a) else None  # noqa: E731  (pas de couture : None)


# Cette méthode permet de lire une carte PNG en tableau flottant (hauteur, largeur, 3), origine en bas à gauche (UV).
def carte(nom, suffixe):
    img = bpy.data.images.load(str(R / "cartes" / f"{nom}_{suffixe}.png"), check_existing=True)
    img.colorspace_settings.name = "Non-Color"
    a = np.array(img.pixels[:], dtype=np.float32).reshape(img.size[1], img.size[0], 4)[..., :3]
    return a


# Cette méthode permet de lire un pixel (plus proche) d'une carte à des coordonnées UV.
def lire(a, uv):
    h, w = a.shape[:2]
    x = int(np.clip(uv[0] * w, 0, w - 1))
    y = int(np.clip(uv[1] * h, 0, h - 1))
    return a[y, x]


for nom in PIECES:
    ob = bpy.data.objects[nom]
    me = ob.data
    me.calc_tangents(uvmap="UVRoblox")
    uvl = me.uv_layers["UVRoblox"].data
    mw = ob.matrix_world
    # densité : aire 3D (monde) et aire UV
    a3 = sum(p.area for p in me.polygons)
    auv = 0.0
    for p in me.polygons:
        pts = [uvl[li].uv for li in p.loop_indices]
        for i in range(1, len(pts) - 1):
            auv += abs((pts[i] - pts[0]).cross(pts[i + 1] - pts[0])) / 2
    px_stud = 1024 * (auv / a3) ** 0.5
    # recouvrement : rastérisation des triangles UV à 1024, pixels couverts plus d'une fois
    cnt = np.zeros((1024, 1024), np.uint8)
    for p in me.polygons:
        pts = np.array([tuple(uvl[li].uv) for li in p.loop_indices]) * 1024
        for i in range(1, len(pts) - 1):
            tri = np.array([pts[0], pts[i], pts[i + 1]])
            x0, y0 = np.floor(tri.min(0)).astype(int)
            x1, y1 = np.ceil(tri.max(0)).astype(int)
            xs, ys = np.meshgrid(np.arange(max(x0, 0), min(x1, 1023) + 1) + 0.5, np.arange(max(y0, 0), min(y1, 1023) + 1) + 0.5)
            if xs.size == 0:
                continue
            (ax, ay), (bx, by), (cx, cy) = tri
            d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(d) < 1e-9:
                continue
            l1 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / d
            l2 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / d
            dedans = (l1 > 0) & (l2 > 0) & (1 - l1 - l2 > 0)
            cnt[ys[dedans].astype(int), xs[dedans].astype(int)] += 1
    recouvre = int((cnt > 1).sum())
    couvert = float((cnt > 0).mean())
    # coutures
    col, nor = carte(nom, "Couleur"), carte(nom, "Normales")
    cote = {}  # arête → liste de (uv milieu poussé vers la face, normale monde)
    for p in me.polygons:
        c_uv = sum((uvl[li].uv for li in p.loop_indices), Vector((0, 0))) / p.loop_total
        for k, li in enumerate(p.loop_indices):
            lj = p.loop_indices[(k + 1) % p.loop_total]
            e = tuple(sorted((me.loops[li].vertex_index, me.loops[lj].vertex_index)))
            m_uv = (uvl[li].uv + uvl[lj].uv) / 2
            dirv = (c_uv - m_uv)
            uv_in = m_uv + (dirv.normalized() * (2.5 / 1024) if dirv.length > 1e-9 else Vector((0, 0)))
            lo = me.loops[li]
            T, B, N = lo.tangent, lo.bitangent, lo.normal
            n_t = lire(nor, uv_in) * 2 - 1
            n_w = (mw.to_3x3() @ (T * float(n_t[0]) + B * float(n_t[1]) + N * float(n_t[2]))).normalized()
            cote.setdefault(e, []).append((tuple(uvl[li].uv), tuple(uvl[lj].uv), uv_in, n_w, Vector(p.normal)))
    d_col, d_ang, b_col, b_ang = [], [], [], []
    for e, l in cote.items():
        if len(l) != 2:
            continue
        (a0, a1, ua, na, ga), (b0, b1, ub, nb, gb) = l
        if ga.dot(gb) < np.cos(np.radians(15)):
            continue  # arête vive : l'écart y est voulu (face / tranche), pas une couture visible
        if np.allclose(sorted([a0, a1]), sorted([b0, b1]), atol=1e-6):
            # référence : arête intérieure à un îlot, mêmes lectures de part et d'autre (variation propre de la carte)
            b_col.append(float(np.abs(lire(col, ua) - lire(col, ub)).max() * 255))
            b_ang.append(float(np.degrees(np.arccos(np.clip(na.dot(nb), -1, 1)))))
            continue
        d_col.append(float(np.abs(lire(col, ua) - lire(col, ub)).max() * 255))
        d_ang.append(float(np.degrees(np.arccos(np.clip(na.dot(nb), -1, 1)))))
    d_col, d_ang = np.array(d_col), np.array(d_ang)
    res[nom] = {"px_par_stud": round(px_stud, 1), "uv_couvert": round(couvert, 3), "pixels_recouverts": recouvre,
                "coutures": int(len(d_col)),
                "couture_couleur_med": q_(d_col, 50), "couture_couleur_p95": q_(d_col, 95),
                "couture_normale_med_deg": q_(d_ang, 50), "couture_normale_p95_deg": q_(d_ang, 95),
                "coutures_franches": int(((d_col > 25) | (d_ang > 20)).sum()),
                "reference_interieur_couleur_med": q_(b_col, 50), "reference_interieur_couleur_p95": q_(b_col, 95),
                "reference_interieur_normale_med_deg": q_(b_ang, 50), "reference_interieur_normale_p95_deg": q_(b_ang, 95)}
    me.free_tangents()
    print("CUISSON", nom, json.dumps(res[nom]))


# Cette méthode permet de lister, pour une pièce de lame, ses arêtes de bord (une seule face) par paire de positions
# arrondies, avec la normale de coin à chaque bout et l'UV poussée de 2,5 px vers l'intérieur de la face.
def bords_piece(nom):
    ob = bpy.data.objects[nom]
    me = ob.data
    uvl = me.uv_layers["UVRoblox"].data
    cn = me.corner_normals
    cle = lambda v: tuple(round(c, 4) for c in (ob.matrix_world @ v.co))  # noqa: E731
    compte = {}
    for p in me.polygons:
        for k in range(p.loop_total):
            a, b = p.vertices[k], p.vertices[(k + 1) % p.loop_total]
            compte[tuple(sorted((a, b)))] = compte.get(tuple(sorted((a, b))), 0) + 1
    out = {}
    for p in me.polygons:
        c_uv = sum((uvl[li].uv for li in p.loop_indices), Vector((0, 0))) / p.loop_total
        for k, li in enumerate(p.loop_indices):
            lj = p.loop_indices[(k + 1) % p.loop_total]
            a, b = me.loops[li].vertex_index, me.loops[lj].vertex_index
            if compte[tuple(sorted((a, b)))] != 1:
                continue
            m_uv = (uvl[li].uv + uvl[lj].uv) / 2
            dv = c_uv - m_uv
            uv_in = m_uv + (dv.normalized() * (2.5 / 1024) if dv.length > 1e-9 else Vector((0, 0)))
            ka, kb = cle(me.vertices[a]), cle(me.vertices[b])
            out[tuple(sorted((ka, kb)))] = {ka: Vector(cn[li].vector), kb: Vector(cn[lj].vector), "uv": uv_in}
    return out


# jonctions entre les pièces de la lame : normales aux sommets communs (même sommet, une pièce de chaque côté) et couleur
# lue de part et d'autre de l'arête commune
jonc = {}
bb = {n: bords_piece(n) for n in ("LameFace", "LameDos", "LameBords")}
cols = {n: carte(n, "Couleur") for n in bb}
for a_, b_ in (("LameFace", "LameBords"), ("LameDos", "LameBords")):
    communes = set(bb[a_]) & set(bb[b_])
    d_n, d_c = [], []
    for e in communes:
        ea, eb = bb[a_][e], bb[b_][e]
        for kv in e:
            d_n.append(float(np.degrees(ea[kv].angle(eb[kv], 0.0))))
        d_c.append(float(np.abs(lire(cols[a_], ea["uv"]) - lire(cols[b_], eb["uv"])).max() * 255))
    jonc[f"{a_}|{b_}"] = {"aretes_communes": len(communes), "normale_ecart_max_deg": q_(d_n, 100),
                         "couleur_ecart_med": q_(d_c, 50), "couleur_ecart_p95": q_(d_c, 95)}
    print("JONCTION", a_, b_, json.dumps(jonc[f"{a_}|{b_}"]))
res["jonctions_lame"] = jonc
(R / "mesures_cuisson.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print("FIN")
