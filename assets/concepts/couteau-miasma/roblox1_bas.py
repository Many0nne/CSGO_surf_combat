# Préparation Roblox (#694), étape 1 : version basse de MIASMA en gris, depuis la scène haute validée
# (bandage/B/miasma_jonction.blend, ouverte en lecture seule). Les objets hauts sont gardés, renommés « <nom>_H », dans
# la collection « Haut » ; les pièces basses portent les noms Roblox :
#   Lame (telle quelle, PierreA + PierreCasse en une seule matière), Chair (Bourrelet décimé), VeinesManche (refaites
#   depuis les axes des veines J12, pas adaptatif, section à 5 points ouverte dessous : le dessous est enfoui),
#   Bande (Bande + Poignee), Pommeau, OeilGlobe / OeilIris / OeilCornee (tels quels, pivot au centre de la sphère).
#   blender -b --factory-startup --python roblox1_bas.py -- <dossier> [cible_veines] [cible_chair]
#   → roblox/miasma_roblox.blend, roblox/bas.json
import json
import sys
from pathlib import Path

import bpy
import numpy as np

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
lame = bas["Lame"]
for p in lame.data.polygons:
    p.material_index = 0  # une seule matière (les deux pierres seront cuites dans une carte)
while len(lame.data.materials) > 1:
    lame.data.materials.pop(index=1)

# ── Bande : bande de cuir + âme ──
bande = copie_bas("Bande_H", "Bande")
ame = copie_bas("Poignee_H", "BandeAme")
bpy.ops.object.select_all(action="DESELECT")
bande.select_set(True)
ame.select_set(True)
bpy.context.view_layer.objects.active = bande
bpy.ops.object.join()
bas["Bande"] = bande

# ── Chair : Bourrelet décimé (effondrement d'arêtes) ──
chair = copie_bas("Bourrelet_H", "Chair")
dec = chair.modifiers.new("Dec", "DECIMATE")
dec.decimate_type = "COLLAPSE"
dec.use_collapse_triangulate = True
dec.ratio = CIBLE_CHAIR / ntri(chair)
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


# Cette méthode permet de choisir les points gardés le long d'une veine lorsque l'écart à la corde (position), à la
# largeur, au relief et à la torsion du repère reste sous la tolérance k ; bouts et effilement toujours gardés.
def points_gardes(P, W, Hh, Bv, k):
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
        # veines « biais » : elles enveloppent la tranche de la lame, leur dessous se voit → section fermée comme J12
        ferme = str(C["nom"][iv]) == "biais"
        g = points_gardes(P, W, Hh, B, k * (0.3 if ferme else 1.0))  # biais : pas serré, elles tiennent la tranche
        s_top = np.linspace(-1, 1, 9) if ferme else S_TOP  # section plus fine sur la tranche (couverture)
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
        for q in range(mg - 1):
            a, b = i0 + q * ring, i0 + (q + 1) * ring
            for j in range(n_cote):
                j2 = (j + 1) % ring
                faces.append((a + j, a + j2, b + j2))
                faces.append((a + j, b + j2, b + j))
        for a, kk, rev in ((i0, g[0], True), (i0 + (mg - 1) * ring, g[-1], False)):
            c = len(verts)
            ctr = np.mean([verts[a + j] for j in range(ring)], axis=0)
            verts.append(ctr + (-T[kk] if rev else T[kk]) * 0.35 * max(W[kk], 0.002))
            for j0 in range(n_cote):
                j, j1 = j0, (j0 + 1) % ring
                faces.append((c, a + j1, a + j) if rev else (c, a + j, a + j1))
        fv += [iv] * (len(faces) - len(fv))
    VEINE_FACE[:] = fv
    return np.array(verts), np.array(faces)


VEINE_FACE = []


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
