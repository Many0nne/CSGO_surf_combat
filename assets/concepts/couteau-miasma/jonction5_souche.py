# Jonction (#694), étape 2 reprise 5 : la SOUCHE au pied du manche, en squelette + modificateur Skin, construite à vue
# (une retouche, un rendu au cadrage du recadrage ×3). Les quatre cordons du tronc (chair J5) y entrent, s'écartent
# autour de la grande fenêtre F1, se rejoignent, passent l'arête de la lame en la recouvrant (centre sur l'arête, rayon
# plus grand que la demi-épaisseur : pas de voile mince) et gainent le bas du manche ; F2 (gauche, basse, petite) et F3
# (droite, plus haute, en fente) sont des boucles ; deux griffes épaisses en crochet à gauche, l'empattement à droite ;
# trois cordons au dos ; lanières plates sur la bande (relief ≤ 0,02). Rien d'aléatoire.
#   blender -b --factory-startup --python jonction5_souche.py -- <dossier> [rendu]
# Sorties : jonction/J5/souche.npz, jonction/J5/souche.blend ; avec « rendu » : controle/jonction5_it_34.png (Workbench,
# 3/4 en double résolution) et controle/jonction5_it_face.png.
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGS = sys.argv[sys.argv.index("--") + 1 :]
ICI = Path(ARGS[0])
RENDU = len(ARGS) > 1 and ARGS[1] == "rendu"
D = ICI / "jonction" / "J5"
bpy.ops.wm.open_mainfile(filepath=str(D / "miasma_jonction.blend"))
sc = bpy.context.scene
dg = bpy.context.evaluated_depsgraph_get()
lame = sc.objects["Lame"]
bvh = BVHTree.FromObject(lame, dg)
OC = (-0.066, -0.1, -1.365)
R_B = 0.168


# Cette méthode permet de donner Y de la face de la lame en (X, Z) (côté œil : dos = False), None hors de la lame.
def y_face(x, z, dos=False):
    o = Vector((x, 1.0 if dos else -1.0, z))
    hit = bvh.ray_cast(o, Vector((0, -1 if dos else 1, 0)), 3.0)
    return hit[0].y if hit[0] is not None else None


# Cette méthode permet de donner le haut de la lame à l'abscisse X (lancer de rayon vers le bas).
def z_haut(x):
    hit = bvh.ray_cast(Vector((x, 0.0, 1.5)), Vector((0, 0, -1)), 3.0)
    return hit[0].z if hit[0] is not None else -9.0


# Cette méthode permet de poser un point sur la face (côté œil ou dos), relevé de « lev » au-dessus de la pierre.
def F(x, z, lev=0.0, dos=False):
    y = y_face(x, z, dos)
    if y is None:  # au-dessus de la lame : sur le manche
        return M(math.degrees(math.atan2(x, 1.0 if dos else -1.0)), z)
    return (x, y + (lev if dos else -lev), z)


# Cette méthode permet de poser un point sur la bande du manche (θ en degrés, 0 = face de l'œil, + vers +X).
def M(th, z, e=0.0):
    a = math.radians(th)
    r = R_B - e
    return (r * math.sin(a), -r * math.cos(a), z)


# Cette méthode permet de poser un point sur l'arête du haut de la lame (centre dans la lame : la souche l'enveloppe).
def A(x, dz=0.0):
    return (x, 0.0, z_haut(x) + dz)


V, R, E = [], [], []
NOMS = {}


# Cette méthode permet d'ajouter un nœud nommé (ou de le retrouver).
def nd(nom, p, r):
    if nom not in NOMS:
        V.append(p)
        R.append(r)
        NOMS[nom] = len(V) - 1
    return NOMS[nom]


# Cette méthode permet d'ajouter une branche (points ou noms de nœuds, rayons), rééchantillonnée tous les 0,015 et adoucie.
def br(pts, rs):
    P = np.array([V[NOMS[p]] if isinstance(p, str) else p for p in pts], float)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    n = max(2, int(math.ceil(s[-1] / 0.015)) + 1)
    u = np.linspace(0, s[-1], n)
    Q = np.c_[[np.interp(u, s, P[:, j]) for j in range(3)]].T
    rr = np.interp(u, s, rs)
    for _ in range(2):
        Q[1:-1] = (Q[:-2] + 2 * Q[1:-1] + Q[2:]) / 4
    idx = []
    for i in range(n):
        if i == 0 and isinstance(pts[0], str):
            idx.append(NOMS[pts[0]])
        elif i == n - 1 and isinstance(pts[-1], str):
            idx.append(NOMS[pts[-1]])
        else:
            V.append(tuple(Q[i]))
            R.append(float(rr[i]))
            idx.append(len(V) - 1)
    E.extend([a, b] for a, b in zip(idx[:-1], idx[1:]))
    return idx


# ── tronc : départs = bouts des quatre cordons de la chair J5 (Z −0,27), relevés au-dessus de la pierre ──
X_TR = [-0.121, -0.061, 0.002, 0.064]
Z0 = -0.285
LEV = 0.03  # centre relevé : relief = rayon + 0,03
nd("Fb", F(0.030, -0.285, LEV), 0.050)  # bas de F1 (les deux cordons du centre s'y rejoignent)
nd("Ft", F(0.030, 0.060, LEV), 0.055)  # haut de F1 (pied du manche, sur l'arête)
nd("Gn", F(-0.185, -0.090, LEV), 0.060)  # cordon gauche : départ des griffes
nd("Dn", F(0.190, -0.090, LEV), 0.060)  # cordon droit : départ de l'empattement
# extérieurs : du tronc à l'arête, puis gaine sur le flanc du manche, puis lanière plate
br([F(X_TR[0], Z0, LEV), F(-0.160, -0.190, LEV), "Gn", F(-0.205, 0.010, LEV), A(-0.205, -0.01), M(-82, 0.150),
    M(-88, 0.240, 0.028)], [0.052, 0.058, 0.062, 0.064, 0.080, 0.060, 0.045])
br([F(X_TR[3], Z0, LEV), F(0.150, -0.190, LEV), "Dn", F(0.205, -0.030, LEV), A(0.205, -0.01), M(80, 0.130),
    M(86, 0.230, 0.028)], [0.052, 0.058, 0.062, 0.064, 0.080, 0.060, 0.045])
# centre : se rejoignent au bas de F1, s'écartent autour de F1 (intérieur ≈ 0,13 × 0,17), se rejoignent au haut
br([F(X_TR[1], Z0, LEV), "Fb"], [0.050, 0.050])
br([F(X_TR[2], Z0, LEV), "Fb"], [0.050, 0.050])
br(["Fb", F(-0.050, -0.215, LEV), F(-0.080, -0.110, LEV), F(-0.060, -0.010, LEV), "Ft"], [0.050, 0.046, 0.044, 0.046, 0.055])
br(["Fb", F(0.110, -0.215, LEV), F(0.140, -0.110, LEV), F(0.120, -0.010, LEV), "Ft"], [0.050, 0.046, 0.044, 0.046, 0.055])
# soudures F1 / extérieurs (le tronc reste d'un seul tenant : sillons, pas de jour)
br(["Gn", F(-0.135, -0.100, LEV)], [0.060, 0.048])
br(["Dn", F(0.195 - 0.05, -0.100, LEV)], [0.060, 0.048])
# au-dessus de F1 : deux cordons montent sur la face du manche ; F2 (gauche, petite, basse) fermée par un pont,
# F3 (droite, plus haute, en fente)
nd("Pg", M(-48, 0.135), 0.042)
br(["Ft", M(-22, 0.090), "Pg"], [0.055, 0.048, 0.042])
br(["Pg", M(-75, 0.110)], [0.042, 0.050])  # pont sous/à droite de F2 vers le flanc gauche
br(["Pg", M(-40, 0.230, 0.030), M(-25, 0.330, 0.034)], [0.042, 0.040, 0.036])  # monte en lanière (enfoncée)
br(["Ft", M(18, 0.110), M(30, 0.220, 0.030), M(42, 0.320, 0.036)], [0.055, 0.048, 0.042, 0.038])
br([M(30, 0.220, 0.020), M(62, 0.205, 0.015)], [0.036, 0.040])  # haut de F3 (fente entre ce cordon et le flanc droit)
# griffes : deux crochets épais recourbés vers le bas (pointe fine au bout seulement), couchés sur la face
br(["Gn", F(-0.280, -0.115, 0.012), F(-0.360, -0.140, 0.010), F(-0.405, -0.185, 0.008), F(-0.420, -0.240, 0.006),
    F(-0.418, -0.275, 0.004)], [0.060, 0.050, 0.042, 0.030, 0.018, 0.009])
br([F(-0.205, 0.010, LEV), F(-0.300, 0.040, 0.012), F(-0.395, 0.050, 0.010), F(-0.465, 0.025, 0.008),
    F(-0.495, -0.025, 0.006), F(-0.500, -0.065, 0.004)], [0.060, 0.050, 0.040, 0.030, 0.018, 0.009])
br(["Dn", F(0.285, -0.150, 0.012), F(0.350, -0.195, 0.010), F(0.390, -0.240, 0.006), F(0.405, -0.280, 0.004)],
   [0.060, 0.046, 0.032, 0.018, 0.009])
# dos : trois cordons qui montent de la face arrière, passent l'arête et gainent le dos du manche
for th, xb in ((-145, -0.120), (180, 0.000), (145, 0.120)):
    br([F(xb, -0.200, 0.025, dos=True), F(xb, -0.060, 0.030, dos=True), A(xb * 1.1, -0.005), M(th, 0.120),
        M(th + 10, 0.220, 0.025)], [0.045, 0.055, 0.075, 0.055, 0.040])
# lanières plates sur la bande : prolongent les gaines, axe enfoncé (relief ≈ 0,015), longueurs et angles inégaux
LAN = [(-88, 0.240, 0.30, 25, 0.030), (-25, 0.330, 0.22, 18, 0.026), (42, 0.320, 0.26, 32, 0.028), (86, 0.230, 0.18, 40, 0.026),
       (190, 0.220, 0.16, 28, 0.024)]
for th0, z0, lg, al, r0 in LAN:
    pts, rs = [], []
    for k in range(9):
        t = k / 8
        th = th0 + math.degrees(lg * t * math.sin(math.radians(al)) / R_B)
        rk = r0 * (1 - 0.25 * t)
        # lanière large et plate qui se fond dans le cuir : elle ne s'effile pas, elle s'enfonce (relief 0,012 → 0)
        pts.append(M(th, z0 + lg * t * math.cos(math.radians(al)), rk - 0.012 * (1 - t) ** 1.5))
        rs.append(rk)
    br(pts, rs)

# ── maillage : Skin (rayons ÷ 0,72 : la subdivision rétrécit la coque), subdivision, remaillage voxel, lissage ──
me = bpy.data.meshes.new("Souche")
me.from_pydata(V, E, [])
ob = bpy.data.objects.new("Racines", me)
sc.collection.objects.link(ob)
for o in sc.objects:
    o.select_set(o == ob)
bpy.context.view_layer.objects.active = ob
ob.modifiers.new("Skin", "SKIN")
sv = me.skin_vertices[0].data
for i, r in enumerate(R):
    sv[i].radius = (r / 0.72, r / 0.72)
import bmesh  # noqa: E402

bm = bmesh.new()
bm.from_mesh(me)
bm.verts.ensure_lookup_table()
vu = set()
for v in bm.verts:
    if v.index in vu:
        continue
    pile, comp = [v], []
    while pile:
        x = pile.pop()
        if x.index in vu:
            continue
        vu.add(x.index)
        comp.append(x.index)
        pile += [e.other_vert(x) for e in x.link_edges]
    sv[max(comp, key=lambda i: R[i])].use_root = True
bm.free()
ob.modifiers.new("Sub", "SUBSURF").levels = 2
bpy.ops.object.modifier_apply(modifier="Skin")
bpy.ops.object.modifier_apply(modifier="Sub")
rm = ob.modifiers.new("Voxel", "REMESH")
rm.mode, rm.voxel_size, rm.adaptivity = "VOXEL", 0.010, 0.0
bpy.ops.object.modifier_apply(modifier="Voxel")
ls = ob.modifiers.new("Lisse", "LAPLACIANSMOOTH")
ls.lambda_factor, ls.iterations, ls.use_volume_preserve = 0.6, 8, True  # fond les voiles minces du Skin
bpy.ops.object.modifier_apply(modifier="Lisse")
for p in ob.data.polygons:
    p.use_smooth = True
ob.data.calc_loop_triangles()
np.savez_compressed(D / "souche.npz", v=np.array([x.co[:] for x in ob.data.vertices], np.float32),
                    f=np.array([t.vertices[:] for t in ob.data.loop_triangles], np.int32))
print("SOUCHE", len(ob.data.loop_triangles), "triangles")
if RENDU:
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.single_color = "STUDIO", "SINGLE", (0.62, 0.60, 0.58)
    sh.show_cavity, sh.cavity_type, sh.show_shadows = True, "BOTH", True
    sc.render.film_transparent = True
    sc.render.resolution_x, sc.render.resolution_y = 1500, 2000
    sc.render.filepath = str(ICI / "controle" / "jonction5_it_34.png")
    bpy.ops.render.render(write_still=True)
    cam = sc.camera
    cam.data.type, cam.data.ortho_scale = "ORTHO", 1.6
    cam.location = Vector((0, -30, -0.12))
    cam.rotation_euler = (math.radians(90), 0, 0)
    sc.render.resolution_x, sc.render.resolution_y = 900, 1200
    sc.render.filepath = str(ICI / "controle" / "jonction5_it_face.png")
    bpy.ops.render.render(write_still=True)
    print("RENDU")
bpy.ops.wm.save_as_mainfile(filepath=str(D / "souche.blend"))
