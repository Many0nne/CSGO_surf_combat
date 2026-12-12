# Préparation Roblox (#694), étape 1 : version basse de MIASMA en gris, depuis la scène haute validée
# (bandage/B/miasma_jonction.blend, ouverte en lecture seule). Les objets hauts sont gardés, renommés « <nom>_H », dans
# la collection « Haut » ; les pièces basses portent les noms Roblox :
#   Lame (telle quelle, PierreA + PierreCasse en une seule matière), Chair (Bourrelet décimé), VeinesManche (refaites
#   depuis les axes des veines J12, pas adaptatif, section à 5 points ouverte dessous : le dessous est enfoui),
#   Bande (Bande + Poignee), Pommeau, OeilGlobe / OeilIris / OeilCornee (tels quels, pivot au centre de la sphère).
#   blender -b --factory-startup --python roblox1_bas.py -- <dossier> [cible_veines] [cible_chair, 0 : chair/J10/bourrelet_roblox]
#   → roblox/miasma_roblox.blend, roblox/bas.json
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI = Path(ARGS[0])
CIBLE_VEINES = int(ARGS[1]) if len(ARGS) > 1 else 4000
CIBLE_CHAIR = int(ARGS[2]) if len(ARGS) > 2 else 4900
R = ICI / "roblox"
bpy.ops.wm.open_mainfile(filepath=str(ICI / "bandage" / "B" / "miasma_jonction.blend"))
sc = bpy.context.scene
HAUT = bpy.data.collections.new("Haut")
sc.collection.children.link(HAUT)
BAS = bpy.data.collections.new("Bas")
sc.collection.children.link(BAS)
PIECES_H = ["Lame", "Bourrelet", "VeinesManche", "Bande", "Poignee", "Pommeau", "OeilGlobe", "OeilIris", "OeilCornee"]


# Cette méthode permet de compter les triangles d'un objet maillage (polygones triangulés).
def ntri(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


# Cette méthode permet de copier un objet haut dans la collection Bas sous son nom Roblox lorsque la pièce basse est la
# même géométrie (lame, œil, pommeau) ; le parent et la matrice monde sont conservés.
def copie_bas(nom_h, nom):
    h = sc.objects[nom_h]
    b = h.copy()
    b.data = h.data.copy()
    BAS.objects.link(b)
    b.name, b.data.name = nom, nom
    return b


# les objets hauts passent dans Haut, renommés _H
for nom in PIECES_H:
    ob = sc.objects[nom]
    for c in list(ob.users_collection):
        c.objects.unlink(ob)
    HAUT.objects.link(ob)
    ob.name = nom + "_H"
H = {nom: sc.objects[nom + "_H"] for nom in PIECES_H}

bas = {}
# ── Lame, œil, pommeau : tels quels ──
for nom in ("Lame", "Pommeau", "OeilGlobe", "OeilIris", "OeilCornee"):
    bas[nom] = copie_bas(nom + "_H", nom)
bas["OeilCornee"].parent = bas["OeilIris"]  # garde le lien cornée → iris (matrice parent inverse copiée)
bas["OeilCornee"].matrix_parent_inverse = H["OeilCornee"].matrix_parent_inverse.copy()
lame = bas["Lame"]  # garde PierreA et PierreCasse jusqu'à la cuisson (une seule carte, une seule MeshPart à l'export)

# ── Bande : bande de cuir + âme, gardées séparées jusqu'à l'export (même carte, une seule MeshPart) : l'occlusion
# locale du cuir ne voit que son objet, une âme jointe assombrissait les tours du bas à la cuisson ──
bas["Bande"] = copie_bas("Bande_H", "Bande")
# normales vers l'extérieur (étape 2) : dans la scène haute, les tours du bas (Z < 0,5) ont leurs faces visibles tournées
# vers le manche (99 % sous 0,25) ; Cycles les retourne vers la caméra au rendu, mais la cuisson (occlusion) et Roblox
# (une seule face affichée) non
_meH = H["Bande"].data
_nH = {}  # normale de coin de la haute, par (face, sommet) : l'ombrage d'origine
for _p in _meH.polygons:
    for _li in _p.loop_indices:
        _nH[(_p.index, _meH.loops[_li].vertex_index)] = Vector(_meH.corner_normals[_li].vector)
_bm = bmesh.new()
_bm.from_mesh(bas["Bande"].data)
_orig = _bm.faces.layers.int.new("orig")
_bm.faces.ensure_lookup_table()
_n0 = [f.normal.copy() for f in _bm.faces]
for _f in _bm.faces:
    _f[_orig] = _f.index
bmesh.ops.recalc_face_normals(_bm, faces=_bm.faces[:])
# puis par visibilité : rayons depuis l'extérieur (tour complet, trois inclinaisons) ; une face touchée en premier plus
# souvent par son envers que par son endroit est retournée (dessous de rabats, croisements que le recalcul laisse)
_bm.faces.ensure_lookup_table()
_t = BVHTree.FromBMesh(_bm)
_vote = np.zeros(len(_bm.faces))
for _k in range(360):
    _th = math.radians(_k)
    for _inc in (-0.5, 0.0, 0.5):
        _d = Vector((math.cos(_th), math.sin(_th), _inc)).normalized()
        for _z in np.arange(-0.05, 1.46, 0.01):
            _o = Vector((0, 0, float(_z))) + _d * 1.0
            _hit = _t.ray_cast(_o, -_d, 2.0)
            if _hit[0] is not None:
                _vote[_hit[2]] += 1 if _hit[1].dot(_d) > 0 else -1
_inv = [f for f in _bm.faces if _vote[f.index] < 0]
bmesh.ops.reverse_faces(_bm, faces=_inv)
print("BANDE faces retournées par visibilité", len(_inv))
# faces finalement retournées par rapport à la haute ; puis triangulée ici (les normales de coin posées ensuite doivent
# partir telles quelles dans le FBX) ; normales de coin = celles de la haute, opposées sur les faces retournées : le
# lissage d'origine sans les normales de sommet moyennées entre faces d'orientations contraires (taches sombres)
_bm.normal_update()
_ret = {f[_orig] for f in _bm.faces if f.normal.dot(_n0[f[_orig]]) < 0}
bmesh.ops.triangulate(_bm, faces=_bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
_bm.to_mesh(bas["Bande"].data)
_bm.free()
_me = bas["Bande"].data
_cn = []
_att = _me.attributes["orig"].data
for _p in _me.polygons:
    _o = _att[_p.index].value
    for _li in _p.loop_indices:
        _n = _nH[(_o, _me.loops[_li].vertex_index)]
        _cn.append(tuple(-_n if _o in _ret else _n))
_me.normals_split_custom_set(_cn)
_me.attributes.remove(_me.attributes["orig"])
print("BANDE faces retournées par rapport à la haute", len(_ret))
bas["BandeAme"] = copie_bas("Poignee_H", "BandeAme")

# ── Chair ──
# reprise 2 : refaite par le générateur (chair_pose.py sur le champ de hauteur dense de J10, CHAIR_TRIANGLES,
# CHAIR_SORTIE_NOM=roblox → chair/J10/bourrelet_roblox.blend) ; le Bourrelet haut est la même pose à 16 000
SRC_CHAIR = ICI / "chair" / "J10" / "bourrelet_roblox.blend"
if CIBLE_CHAIR == 0:
    with bpy.data.libraries.load(str(SRC_CHAIR), link=False) as (src_l, dst_l):
        dst_l.objects = ["Bourrelet"]
    chair = dst_l.objects[0]
    BAS.objects.link(chair)
    chair.name, chair.data.name = "Chair", "Chair"
    chair.parent = H["Bourrelet"].parent
    chair.matrix_world = H["Bourrelet"].matrix_world.copy()
    chair.data.materials.clear()
    chair.data.materials.append(H["Bourrelet"].data.materials[0])
    bas["Chair"] = chair
else:
    chair = copie_bas("Bourrelet_H", "Chair")
dec = chair.modifiers.new("Dec", "DECIMATE")
dec.decimate_type = "COLLAPSE"
dec.use_collapse_triangulate = True
dec.ratio = CIBLE_CHAIR / ntri(chair) if CIBLE_CHAIR else 1.0  # 0 : chair du générateur, pas de décimation
# l'œil (paupière fine, racines proches) garde plus de faces que les longues veines de la lame : poids 1 jusqu'à 0,42 du
# centre de l'œil (plan XZ), décroissant jusqu'à 0,3 à 0,75
oc = sc.objects["OeilCentre"].matrix_world.translation
vg = chair.vertex_groups.new(name="Garde")
for v in chair.data.vertices:
    p = chair.matrix_world @ v.co
    d = ((p.x - oc.x) ** 2 + (p.z - oc.z) ** 2) ** 0.5
    vg.add([v.index], float(np.clip(1 - (d - 0.42) / 0.33 * 0.7, 0.3, 1.0)), "REPLACE")
if len(ARGS) > 3:  # essai : pondération (pire mesurée, 0,033 à 0,063 contre 0,020 sans), désactivée par défaut
    dec.vertex_group = "Garde"
    dec.invert_vertex_group = True  # Blender décime davantage les poids forts : on inverse pour garder l'œil
    dec.vertex_group_factor = float(ARGS[3])
bpy.context.view_layer.objects.active = chair
bpy.ops.object.modifier_apply(modifier="Dec")
bas["Chair"] = chair

# ── VeinesManche : refaites depuis les axes (jonction12_veines.py, J12_COURBES) ──
C = np.load(R / "veines_courbes.npz")
BURY = float(C["consts"][0])
S_TOP = np.array([-1.0, -0.5, 0.0, 0.5, 1.0])
DEPART, PAS_DEPART = 0.06, 0.015  # reprise 3 : les 0,06 du départ (fondu dans la mère) gardent un point tous les 0,015


# Cette méthode permet de choisir les points gardés le long d'une veine lorsque l'écart à la corde (position), à la
# largeur, au relief et à la torsion du repère reste sous la tolérance k ; bouts et effilement toujours gardés.
def points_gardes(P, W, Hh, Bv, k, lv=None):
    m = len(P)
    garde, a = [0], 0
    while a < m - 1:
        j = a + 1
        while j + 1 < m:
            jj = j + 1
            seg = P[jj] - P[a]
            L = np.linalg.norm(seg)
            if L > 0.09 * k ** 0.5:
                break
            if lv is not None and lv[jj] < DEPART and L > PAS_DEPART:  # départ enfoui dans la mère : pas serré
                break
            t = np.linspace(0, 1, jj - a + 1)[1:-1]
            mid = P[a + 1 : jj]
            proj = P[a] + np.outer(t, seg)
            if np.linalg.norm(mid - proj, axis=1).max() > 0.0035 * k:
                break
            if np.abs(W[a + 1 : jj] - (W[a] + t * (W[jj] - W[a]))).max() > 0.006 * k:
                break
            if np.abs(Hh[a + 1 : jj] - (Hh[a] + t * (Hh[jj] - Hh[a]))).max() > 0.004 * k:
                break
            if float(np.dot(Bv[a], Bv[jj])) < np.cos(np.radians(14 * k)):
                break
            j = jj
        garde.append(j)
        a = j
    return np.array(garde)


# Cette méthode permet de construire le maillage bas des veines pour une tolérance k (sommets, faces, nombre de
# triangles) ; section à 5 points en dôme comme J12, sans dessous, bouts fermés en éventail.
def veines_bas(k):
    verts, faces, fv = [], [], []
    uvf = UV_FACE
    uvf.clear()
    o = 0
    for iv, m in enumerate(C["n"]):
        P, N, W, Hh = C["P"][o : o + m], C["N"][o : o + m], C["W"][o : o + m], C["H"][o : o + m]
        o += m
        T = np.gradient(P, axis=0)
        T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-12
        B = np.cross(T, N)
        B /= np.linalg.norm(B, axis=1, keepdims=True) + 1e-12
        Nn = np.cross(B, T)
        i0 = len(verts)
        nom_v = str(C["nom"][iv])
        biais = nom_v == "biais"  # elles enveloppent la tranche de la lame : pas serré, section fine
        gros = nom_v in ("tresse", "tresse_face", "grosse")  # reprise 3 : section à 7 points
        # dessous fermé comme J12 là où il se voit : biais (tranche) et brins de tresse / grosses veines (passent les uns
        # par-dessus les autres)
        ferme = biais or gros
        g = points_gardes(P, W, Hh, B, k * (0.5 if biais else (0.6 if gros else 1.0)), C["l"][o - m : o])
        # filles (fines, 38) : 3 points (crête et flancs), l'arrondi passe dans la carte de normales
        s_top = np.linspace(-1, 1, 7) if (biais or gros) else (np.array([-1.0, 0.0, 1.0]) if nom_v == "fille" else S_TOP)
        ring = len(s_top) + (2 if ferme else 0)
        for kk in g:
            w2, hk = max(W[kk], 0.002) / 2, Hh[kk]
            for s in s_top:
                prof = hk * (0.5 * (1 - abs(s)) ** 1.1 + 0.5 * (1 - s * s))
                verts.append(P[kk] + B[kk] * s * w2 + Nn[kk] * (prof - BURY))
            if ferme:
                for s in (1.0, -1.0):
                    verts.append(P[kk] + B[kk] * s * w2 * 0.9 - Nn[kk] * BURY * 1.5)
        mg = len(g)
        n_cote = ring if ferme else ring - 1
        # UV en bande (étape 2) : u = distance parcourue autour de l'anneau (fermé : le tour complet, couture au dessous),
        # v = abscisse le long de la veine ; à l'échelle du monde, une bande par veine
        U = []
        for q in range(mg):
            pts_ = np.array(verts[i0 + q * ring : i0 + (q + 1) * ring] + ([verts[i0 + q * ring]] if ferme else []))
            U.append(np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts_, axis=0), axis=1))])
        Vv = C["l"][o - m : o][g]
        uv_ = lambda q, j, wrap=False: (float(U[q][ring] if wrap else U[q][j]), float(Vv[q]))  # noqa: E731
        for q in range(mg - 1):
            a, b = i0 + q * ring, i0 + (q + 1) * ring
            for j in range(n_cote):
                j2 = (j + 1) % ring
                w_ = j2 == 0
                faces.append((a + j, a + j2, b + j2))
                faces.append((a + j, b + j2, b + j))
                uvf.append((uv_(q, j), uv_(q, j2, w_), uv_(q + 1, j2, w_)))
                uvf.append((uv_(q, j), uv_(q + 1, j2, w_), uv_(q + 1, j)))
        for a, q, kk, rev in ((i0, 0, g[0], True), (i0 + (mg - 1) * ring, mg - 1, g[-1], False)):
            c = len(verts)
            ctr = np.mean([verts[a + j] for j in range(ring)], axis=0)
            dl = 0.35 * max(W[kk], 0.002)
            verts.append(ctr + (-T[kk] if rev else T[kk]) * dl)
            uc = (float(U[q][-1]) / 2, float(Vv[q]) + (-dl if rev else dl))
            for j0 in range(n_cote):
                j, j1 = j0, (j0 + 1) % ring
                w_ = j1 == 0
                faces.append((c, a + j1, a + j) if rev else (c, a + j, a + j1))
                uvf.append((uc, uv_(q, j1, w_), uv_(q, j)) if rev else (uc, uv_(q, j), uv_(q, j1, w_)))
        fv += [iv] * (len(faces) - len(fv))
    VEINE_FACE[:] = fv
    return np.array(verts), np.array(faces)


VEINE_FACE = []
UV_FACE = []  # UV par coin de triangle, dans l'ordre des faces


# recherche de la tolérance qui tient le budget
lo_k, hi_k = 0.3, 6.0
for _ in range(18):
    mk = (lo_k * hi_k) ** 0.5
    if len(veines_bas(mk)[1]) > CIBLE_VEINES:
        lo_k = mk
    else:
        hi_k = mk
K_VEINES = hi_k
vv, ff = veines_bas(K_VEINES)
me = bpy.data.meshes.new("VeinesManche")
me.from_pydata(vv.tolist(), [], ff.tolist())
me.attributes.new("veine", "INT", "FACE").data.foreach_set("value", VEINE_FACE)
me.uv_layers.new(name="UVRoblox").data.foreach_set("uv", np.array(UV_FACE, float).ravel())
me.validate()
for p in me.polygons:
    p.use_smooth = True
ve = bpy.data.objects.new("VeinesManche", me)
BAS.objects.link(ve)
ve.parent = H["VeinesManche"].parent
ve.matrix_world = H["VeinesManche"].matrix_world.copy()
me.materials.append(H["VeinesManche"].data.materials[0])
bas["VeinesManche"] = ve

info = {"k_veines": round(K_VEINES, 3), "triangles": {}, "triangles_haut": {n: ntri(h) for n, h in H.items()}}
for nom, ob in bas.items():
    info["triangles"][nom] = ntri(ob)
info["total_bas"] = sum(info["triangles"].values())
info["total_haut"] = sum(info["triangles_haut"].values())
HAUT.hide_render = True
(R / "bas.json").write_text(json.dumps(info, indent=1), encoding="utf-8")
bpy.ops.wm.save_as_mainfile(filepath=str(R / "miasma_roblox.blend"))
print("BAS", json.dumps(info))
