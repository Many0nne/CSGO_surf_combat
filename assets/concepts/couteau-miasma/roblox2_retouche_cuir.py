# Préparation Roblox (#694), étape 2 reprise : retouche des artefacts d'occlusion de la carte de couleur du cuir.
# La matière multiplie la couleur par (0,5 + 0,5 × occlusion). On lit, face par face, ce facteur cuit en divisant la carte
# normale (Bande_Couleur.png) par la carte cuite sans occlusion (Bande_Couleur_sansAO.png, facteur fixe 0,5). Une face
# nettement plus sombre que ses voisines (facteur médian < 0,72 et au moins 0,15 sous la médiane de ses voisines) est un
# artefact (dessous de rabat vu par l'envers, pli) : son facteur est remplacé par celui de ses voisines. La carte brute est
# gardée (Bande_Couleur_brute.png).
#   blender -b --factory-startup --python roblox2_retouche_cuir.py -- <dossier>   → roblox/cartes/Bande_Couleur.png
import json
import shutil
import sys
from pathlib import Path

import bpy
import numpy as np

R = Path(sys.argv[sys.argv.index("--") + 1]) / "roblox"
C = R / "cartes"
bpy.ops.wm.open_mainfile(filepath=str(R / "miasma_roblox_uv.blend"))
if not (C / "Bande_Couleur_brute.png").exists():
    shutil.copy(C / "Bande_Couleur.png", C / "Bande_Couleur_brute.png")


# Cette méthode permet de lire une carte PNG en tableau (hauteur, largeur, 3), valeurs brutes 0-1, origine en bas.
def lire(nom):
    img = bpy.data.images.load(str(C / nom))
    img.colorspace_settings.name = "Non-Color"
    return np.array(img.pixels[:], dtype=np.float32).reshape(img.size[1], img.size[0], 4)[..., :3]


avec, sans = lire("Bande_Couleur_brute.png"), lire("Bande_Couleur_sansAO.png")
lum = lambda a: a.mean(-1)  # noqa: E731
F = np.clip(0.5 * lum(avec) / np.maximum(lum(sans), 1e-4), 0.3, 1.2)  # facteur d'occlusion cuit, par texel
me = bpy.data.objects["Bande"].data
uvl = me.uv_layers["UVRoblox"].data
N = avec.shape[0]


# Cette méthode permet de lister les texels couverts par une face (rastérisation de ses triangles UV).
def texels(p):
    pts = np.array([tuple(uvl[li].uv) for li in p.loop_indices]) * N
    out = []
    for i in range(1, len(pts) - 1):
        tri = np.array([pts[0], pts[i], pts[i + 1]])
        x0, y0 = np.floor(tri.min(0)).astype(int)
        x1, y1 = np.ceil(tri.max(0)).astype(int)
        xs, ys = np.meshgrid(np.arange(max(x0, 0), min(x1, N - 1) + 1) + 0.5, np.arange(max(y0, 0), min(y1, N - 1) + 1) + 0.5)
        (ax, ay), (bx, by), (cx, cy) = tri
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if xs.size == 0 or abs(d) < 1e-12:
            continue
        l1 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / d
        l2 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / d
        m = (l1 >= -0.02) & (l2 >= -0.02) & (1 - l1 - l2 >= -0.02)
        out.append((ys[m].astype(int), xs[m].astype(int)))
    if not out:
        return np.zeros(0, int), np.zeros(0, int)
    return np.concatenate([o[0] for o in out]), np.concatenate([o[1] for o in out])


tx = [texels(p) for p in me.polygons]
fmed = np.array([float(np.median(F[y, x])) if len(y) else 1.0 for y, x in tx])
# voisines : faces qui partagent un sommet, à moins de 0,06 (le voisinage géométrique, pas l'îlot d'UV)
co = np.array([tuple(p.center) for p in me.polygons])
from mathutils.kdtree import KDTree  # noqa: E402

kd = KDTree(len(co))
for i, c in enumerate(co):
    kd.insert(c, i)
kd.balance()
out = avec.copy()
corrigees = []
for i, p in enumerate(me.polygons):
    vois = [j for (_, j, _) in kd.find_range(co[i], 0.06) if j != i]
    if not vois or not len(tx[i][0]):
        continue
    fv = float(np.median(fmed[vois]))
    if fmed[i] < 0.72 and fv - fmed[i] > 0.15:
        y, x = tx[i]
        out[y, x] = sans[y, x] * (fv / 0.5)  # couleur sans occlusion × facteur des voisines
        corrigees.append((i, round(fmed[i], 2), round(fv, 2), [round(float(v), 3) for v in co[i]]))
for i_ in [int(x) for x in __import__("os").environ.get("ROBLOX_SONDE", "").split(",") if x]:
    v_ = [j for (_, j, _) in kd.find_range(co[i_], 0.06) if j != i_]
    v2 = [j for (_, j, _) in kd.find_range(co[i_], 0.15) if j != i_]
    print("SONDE", i_, round(fmed[i_], 2), "voisines 0,06", round(float(np.median(fmed[v_])), 2), "0,15", round(float(np.median(fmed[v2])), 2), round(float(np.percentile(fmed[v2], 75)), 2))
# marge : les texels hors des faces gardent la carte brute (déjà étendue par la cuisson)
img = bpy.data.images.new("Bande_Couleur_retouche", N, N, alpha=False)
img.colorspace_settings.name = "Non-Color"  # valeurs déjà encodées sRVB : écrites telles quelles
img.pixels.foreach_set(np.dstack([np.clip(out, 0, 1), np.ones((N, N))]).astype(np.float32).ravel())
img.filepath_raw = str(C / "Bande_Couleur.png")
img.file_format = "PNG"
img.save()
info = {"faces_corrigees": len(corrigees), "aire": round(sum(me.polygons[i].area for i, *_ in corrigees), 5),
        "exemples": corrigees[:20]}
(R / "retouche_cuir.json").write_text(json.dumps(info, indent=1), encoding="utf-8")
print("RETOUCHE", json.dumps({k: info[k] for k in ("faces_corrigees", "aire")}))
