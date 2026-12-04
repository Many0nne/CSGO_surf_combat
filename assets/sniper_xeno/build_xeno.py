"""Sniper légendaire « créature » (#658) : modèle procédural, Blender sans interface.

  blender -b --factory-startup --python assets/sniper_xeno/build_xeno.py -- <sortie.blend> [--blocs]

--blocs : maquette en blocs (formes brutes, sans fusion ni détail) pour juger silhouette, axe, gaine et spirale.
Sans : modèle détaillé (coques fondues par remaillage voxel, dents, bave, vertèbres), une pièce par matière et par
partie mobile, et assets/sniper_xeno/parts.json (centre, taille, parent et pivot de chaque pièce, repère Roblox de
l'arme) pour build.luau. Lit contract.json (repères) et poses.json (avant-bras droit résolu par build.luau, pose de
construction) : la gaine et la queue sont modelées autour du vrai avant-bras des bras fins.

Repère : X à droite, +Y vers la gueule, +Z en haut, origine = centre du corps (Handle), 1 unité = 1 stud.
Les coques de la créature sont dessinées dans un repère « mince » puis épaissies de THICK en X et Z (thick()) ; la
gaine, la queue, l'œil et tout ce qui s'accroche à l'avant-bras sont dessinés directement dans le repère final.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import xeno_geo as g  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ARGS = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(HERE, "Xeno.blend")
BLOCS = "--blocs" in ARGS

CONTRACT = json.load(open(os.path.join(HERE, "contract.json"), encoding="utf-8"))
POSES = json.load(open(os.path.join(HERE, "poses.json"), encoding="utf-8"))
BUILD_POSE = next(name for name, p in POSES.items() if p.get("buildPose"))

MUZZLE = g.rbx_to_bl(CONTRACT["muzzle"])
SIGHT = g.rbx_to_bl(CONTRACT["sight_eye"])
GRIP_LEFT = g.rbx_to_bl(CONTRACT["grip_left"])

THICK = 1.35  # épaississement des coques (X, Z) : la créature doit tenir face aux bras fins de 0,85
SEG = 14 if BLOCS else 48  # segments d'une section de coque
STEP = 0.12 if BLOCS else 0.02  # pas des coques le long de leur axe
VOXEL = 0.011  # taille du voxel de fusion
ARM_HALF = 0.425  # demi-section des bras fins (ThinArms.SPEC.WIDTH / 2)


def S(p):
	"""Cette méthode permet de passer un point du repère mince au repère final (épaississement X, Z)."""
	return Vector((p[0] * THICK, p[1], p[2] * THICK))


def thick(bm):
	"""Cette méthode permet d'épaissir un bmesh dessiné dans le repère mince."""
	bm.transform(Matrix.Diagonal((THICK, 1, THICK, 1)))


# --- Avant-bras droit dans le repère de l'arme (Blender) -----------------------------------------------------------
_parts = POSES[BUILD_POSE]["parts"]
_gun = g.cframe(_parts["Joint"])
_rot, _ = g.relative(_gun, g.cframe(_parts["RightLowerArm"]))
WRIST = g.P @ (_gun[0].transposed() @ (Vector(_parts["RightWrist"][:3]) - _gun[1]))
ARM_DIR = (g.P @ _rot.col[1]).normalized()  # poignet → coude
ARM_X = (g.P @ _rot.col[0]).normalized()  # axes de la section carrée
ARM_Z = (g.P @ _rot.col[2]).normalized()
CAMERA = g.P @ (_gun[0].transposed() @ (-_gun[1]))  # caméra du joueur dans le repère de l'arme


def arm_point(s, u=0.0, v=0.0):
	"""Cette méthode permet de donner un point de l'avant-bras droit : à `s` du poignet vers le coude, écarté de (u, v)
	suivant les axes de sa section."""
	return WRIST + ARM_DIR * s + ARM_X * u + ARM_Z * v


def section_angle(direction):
	"""Cette méthode permet de trouver l'angle, dans la section de l'avant-bras, de la face tournée vers `direction`."""
	return math.atan2(direction.dot(ARM_Z), direction.dot(ARM_X))


def face_normal(angle):
	"""Cette méthode permet de donner la direction (repère de l'arme) d'un angle de la section de l'avant-bras."""
	return (ARM_X * math.cos(angle) + ARM_Z * math.sin(angle)).normalized()


UP_ANGLE = section_angle(Vector((0, 0, 1)))  # face de l'avant-bras tournée vers le corps de l'arme
CAM_ANGLE = section_angle(CAMERA - arm_point(0.9))  # face tournée vers le joueur

SHEATH_END = 0.6  # lèvre arrière de la gaine, à SHEATH_END du poignet
COIL_START, COIL_END = SHEATH_END + 0.05, 1.12  # spirale de la queue (distance au poignet)
LIP_TOP = arm_point(SHEATH_END, *(face_normal(UP_ANGLE).dot(a) * (ARM_HALF + 0.05) for a in (ARM_X, ARM_Z)))

# --- Profils (repère mince) : (y, centre z, demi-largeur, demi-hauteur dessus, dessous) ---------------------------
# stylua: ignore
SNOUT = [
	(3.55, 0.07, 0.04, 0.03, 0.03),
	(3.48, 0.085, 0.085, 0.06, 0.04),
	(3.30, 0.11, 0.12, 0.09, 0.055),
	(3.00, 0.14, 0.14, 0.12, 0.08),
	(2.60, 0.16, 0.16, 0.15, 0.11),
	(2.20, 0.16, 0.17, 0.17, 0.14),
]
DOME = [
	(3.25, 0.16, 0.07, 0.05, 0.06),
	(2.95, 0.22, 0.13, 0.09, 0.10),
	(2.55, 0.27, 0.175, 0.12, 0.13),
	(2.05, 0.30, 0.19, 0.12, 0.13),
	(1.55, 0.33, 0.175, 0.105, 0.10),
	(1.15, 0.345, 0.15, 0.09, 0.08),
	(0.85, 0.33, 0.15, 0.08, 0.08),
	(0.55, 0.32, 0.16, 0.09, 0.09),
]
NECK = [
	(2.40, 0.02, 0.15, 0.17, 0.14),
	(1.90, 0.0, 0.14, 0.235, 0.17),
	(1.50, -0.01, 0.13, 0.25, 0.18),
	(1.10, 0.0, 0.14, 0.26, 0.18),
	(0.60, 0.02, 0.18, 0.24, 0.2),
]
JAW = [
	(3.50, -0.075, 0.035, 0.02, 0.025),
	(3.42, -0.085, 0.075, 0.035, 0.045),
	(3.20, -0.105, 0.11, 0.055, 0.065),
	(2.90, -0.11, 0.12, 0.065, 0.07),
	(2.65, -0.095, 0.11, 0.06, 0.06),
	(2.50, -0.07, 0.09, 0.05, 0.05),
]
THORAX = [
	(1.00, 0.20, 0.13, 0.06, 0.07),
	(0.70, 0.24, 0.19, 0.09, 0.09),
	(0.40, 0.29, 0.235, 0.16, 0.11),
	(0.10, 0.32, 0.245, 0.21, 0.12),
	(-0.25, 0.32, 0.235, 0.215, 0.12),
	(-0.50, 0.27, 0.20, 0.16, 0.11),
	(-0.72, 0.16, 0.12, 0.07, 0.10),
]
EYE_Z = SIGHT.z / THICK  # axe de l'organe de visée, repère mince
CORE = [
	(0.95, 0.02, 0.10, 0.10, 0.10),
	(0.70, 0.02, 0.15, 0.15, 0.14),
	(0.00, 0.02, 0.17, 0.17, 0.15),
	(-0.45, 0.04, 0.14, 0.14, 0.13),
	(-0.62, 0.06, 0.07, 0.07, 0.07),
]
MOUTH_BACK, MOUTH_FRONT = 2.85, 3.45  # coins de la gueule et bord avant des lèvres (y)
JAW_HINGE = Vector((0, 2.62, -0.06))  # charnière, repère mince
JAW_OPEN = math.radians(9)
EYE = Vector((0, 0.33, SIGHT.z - 0.01))  # œil avant, repère final


def crest_point(y, lift=0.0):
	"""Cette méthode permet de donner le point haut du thorax (repère mince) à l'ordonnée y."""
	zc, a, bu, bd = g.keyed(THORAX, y)
	return (0, y, zc + bu + lift)


def ocular_y():
	"""Cette méthode permet de trouver, sur la pente arrière de la bosse, l'ordonnée où le dessus du thorax passe à la
	hauteur de visée : la pupille de l'oculaire (repère de visée du contrat) y est posée."""
	y = -0.25
	while y > -0.72 and crest_point(y)[2] > EYE_Z:
		y -= 0.005
	return y


OCULAR = Vector((0, ocular_y(), SIGHT.z))
EYE_R = 0.078

MATS = {
	"Carapace": g.material("Carapace", (0.018, 0.018, 0.024), roughness=0.12),
	"Bone": g.material("Bone", (0.42, 0.36, 0.26), roughness=0.45),
	"Metal": g.material("Metal", (0.055, 0.06, 0.066), roughness=0.35, metallic=1.0),
	"Gum": g.material("Gum", (0.2, 0.03, 0.04), roughness=0.25),
	"Glow": g.material("Glow", (0.3, 1.0, 0.35), emission=(0.3, 1.0, 0.35)),
	"Eye": g.material("Eye", (0.55, 1.0, 0.4), emission=(0.55, 1.0, 0.4)),
	"Membrane": g.material("Membrane", (0.05, 0.08, 0.06), roughness=0.08),
	"Drool": g.material("Drool", (0.6, 0.85, 0.5), roughness=0.05, alpha=0.65),
}

PIECES = []  # (objet, matière, parent, pivot Blender)

# scène vide : la scène d'usine contient un cube, une lampe et une caméra
for _obj in list(bpy.data.objects):
	bpy.data.objects.remove(_obj, do_unlink=True)


def piece(name, look, parent, pivot, bm, fuse=None, target=None):
	"""Cette méthode permet de créer une pièce du modèle (une MeshPart en jeu) depuis un bmesh : fondue et réduite si
	demandé, rangée avec sa matière, son parent et son pivot pour parts.json."""
	obj = g.mesh_object(name, bm, MATS[look])
	if fuse and not BLOCS:
		g.fuse(obj, fuse, target=target)
	elif target and not BLOCS:
		g.reduce(obj, target)
	PIECES.append((obj, look, parent, Vector(pivot) if pivot is not None else None))
	return obj


def open_jaw(p):
	"""Cette méthode permet de placer un point de la mâchoire inférieure, modelée fermée dans le repère mince, dans sa
	position ouverte (rotation de JAW_OPEN autour de la charnière, axe X)."""
	return JAW_HINGE + Matrix.Rotation(-JAW_OPEN, 3, "X") @ (Vector(p) - JAW_HINGE)


JAW_MATRIX = Matrix.Translation(JAW_HINGE) @ Matrix.Rotation(-JAW_OPEN, 4, "X") @ Matrix.Translation(-JAW_HINGE)


def lip_path(keys, top, inset=1.0, dz=0.0, front_depth=0.06, back=MOUTH_BACK, front=MOUTH_FRONT):
	"""Cette méthode permet de tracer le U du bord d'une mâchoire (côté droit d'arrière en avant, arc avant, côté
	gauche) à la hauteur de la lèvre : bas de la coque supérieure (`top` faux) ou haut de la mâchoire (`top` vrai)."""

	def edge(y):
		zc, a, bu, bd = g.keyed(keys, y)
		return a * inset * 0.94, (zc + bu if top else zc - bd) + dz

	right = []
	for i in range(7):
		y = back + (front - back) * i / 6
		a, z = edge(y)
		right.append((a, y, z))
	a, z = edge(front)
	for i in range(1, 7):
		phi = math.pi / 2 * i / 7
		right.append((a * math.cos(phi), front + front_depth * math.sin(phi), z))
	right.append((0, front + front_depth, z))
	left = [(-x, y, z) for (x, y, z) in reversed(right[:-1])]
	return g.catmull(right + left, 70)


def teeth(bm, path, down, scale=1.0):
	"""Cette méthode permet de planter des dents coniques et recourbées le long d'un bord de mâchoire (repère mince),
	crocs plus longs aux coins avant, pointe vers le bas (`down`) ou le haut."""
	pts = g.resample(path, 0.038)
	n = len(pts)
	for i, p in enumerate(pts):
		t = i / (n - 1)
		if t < 0.04 or t > 0.96:
			continue
		corner = math.exp(-(((abs(t - 0.5) - 0.2) / 0.06) ** 2))
		length = (0.05 + 0.05 * corner) * scale
		radius = (0.012 + 0.005 * corner) * scale
		d = Vector((0, 0, -1 if down else 1))
		inward = Vector((-p.x, 0.0, 0.0))
		inward = inward.normalized() * 0.35 if inward.length > 1e-3 else Vector((0, -0.35, 0))
		tip = p + (d + inward).normalized() * length
		mid = p + d * length * 0.55
		if BLOCS:
			g.tube(bm, [p, tip], lambda s, r=radius: r * (1 - s) + 0.002, segments=5, step=length / 2)
		else:
			g.tube(bm, [p - d * 0.012, mid, tip], lambda s, r=radius: r * (1 - s) ** 0.85 + 0.0015, segments=8, step=0.01)


# --- Tête : crâne allongé, mâchoire supérieure, cou, prise gauche -------------------------------------------------
def dome_mod(y, th, u, v):
	"""Cette méthode permet de sculpter le crâne : carène centrale, deux sillons latéraux et segments transverses, pour
	ne pas recopier le dôme lisse du film."""
	if v > 0:
		keel = 0.016 * math.exp(-((u / 0.025) ** 2))
		groove = 0.025 * (math.exp(-(((th - 1.0) / 0.13) ** 2)) + math.exp(-(((th - 2.14) / 0.13) ** 2)))
		seg = 0.014 * abs(math.sin(math.pi * y / 0.19)) ** 6
		scale = 1 - groove - seg
		return u * scale, v * scale + keel
	return u, v


def neck_mod(y, th, u, v):
	"""Cette méthode permet de strier le dessous du cou en plaques ventrales et ses flancs en tuyaux fondus."""
	if v < 0:
		return u, v * (1 + 0.09 * abs(math.sin(math.pi * y / 0.1)) ** 4)
	return u * (1 + 0.04 * abs(math.sin(th * 5)) ** 8), v


bm = bmesh.new()
g.hull(bm, SNOUT, 2.15, 3.55, int(1.4 / STEP), SEG)
g.hull(bm, DOME, 0.5, 3.25, int(2.75 / STEP), SEG, mod=None if BLOCS else dome_mod)
g.hull(bm, NECK, 0.6, 2.4, int(1.8 / STEP), SEG, mod=None if BLOCS else neck_mod)
if not BLOCS:
	# tuyaux fondus dans la chitine le long des joues
	for side in (-1, 1):
		g.tube(
			bm,
			[(side * 0.15, 0.7, -0.02), (side * 0.16, 1.4, 0.03), (side * 0.165, 2.1, 0.06), (side * 0.14, 2.7, 0.09), (side * 0.1, 3.1, 0.11)],
			lambda t: 0.024 * (1 - 0.4 * t),
			segments=12,
			bump=g.rings_bump(40, 0.2),
		)
	# lèvre supérieure retroussée : bourrelet ridé relevé au-dessus des gencives
	g.tube(bm, lip_path(SNOUT, False, inset=1.02, dz=0.03), lambda t: 0.022, segments=10, bump=g.wrinkle(70, 0.4))
thick(bm)
# berceau de l'avant-bras gauche : poche ventrale sous le cou où l'avant-bras s'enfonce
g.ellipsoid(bm, GRIP_LEFT + Vector((0, 0.04, 0.14)), (0.21, 0.34, 0.15), segments=SEG, rings=SEG // 2)
piece("Head", "Carapace", "Handle", None, bm, fuse=VOXEL, target=12000)

# gencives et palais (chair sombre), gorge lumineuse
upper_lip = lip_path(SNOUT, False, inset=0.86, dz=-0.004)
bm = bmesh.new()
g.tube(bm, upper_lip, lambda t: 0.026, segments=10, bump=None if BLOCS else g.wrinkle(40, 0.25, 3.0))
g.ellipsoid(bm, (0, 3.12, 0.03), (0.1, 0.36, 0.035), segments=SEG // 2, rings=10)
thick(bm)
piece("Gums", "Gum", "Head", None, bm, target=1800)

bm = bmesh.new()
g.ellipsoid(bm, (0, 2.95, -0.01), (0.07, 0.06, 0.06), segments=16, rings=10)
piece("Throat", "Glow", "Head", None, bm)

bm = bmesh.new()
teeth(bm, upper_lip, down=True)
thick(bm)
piece("Teeth", "Bone", "Head", None, bm, target=3500)

# --- Mâchoire inférieure (pièce mobile, charnière JAW_HINGE), modelée fermée puis ouverte de JAW_OPEN ---------------
bm = bmesh.new()
g.hull(bm, JAW, 2.5, 3.5, int(1.0 / STEP), SEG)
if not BLOCS:
	g.tube(bm, lip_path(JAW, True, inset=1.02, dz=-0.025, front_depth=0.05, front=3.42), lambda t: 0.019, segments=10, bump=g.wrinkle(70, 0.4, 7.0))
	for side in (-1, 1):
		g.tube(bm, [(side * 0.08, 2.75, -0.15), (side * 0.07, 3.0, -0.17), (side * 0.03, 3.35, -0.12)], lambda t: 0.018 * (1 - 0.5 * t), segments=10, bump=g.rings_bump(18, 0.2))
bm.transform(JAW_MATRIX)
thick(bm)
piece("Jaw", "Carapace", "Head", S(JAW_HINGE), bm, fuse=VOXEL, target=5000)

lower_lip = lip_path(JAW, True, inset=0.84, dz=0.004, front_depth=0.05, front=3.4)
bm = bmesh.new()
g.tube(bm, lower_lip, lambda t: 0.024, segments=10, bump=None if BLOCS else g.wrinkle(40, 0.25, 5.0))
g.ellipsoid(bm, (0, 3.05, -0.09), (0.085, 0.36, 0.035), segments=SEG // 2, rings=10)
bm.transform(JAW_MATRIX)
thick(bm)
piece("JawGums", "Gum", "Jaw", S(JAW_HINGE), bm, target=1600)

bm = bmesh.new()
teeth(bm, lower_lip, down=False, scale=0.85)
bm.transform(JAW_MATRIX)
thick(bm)
piece("JawTeeth", "Bone", "Jaw", S(JAW_HINGE), bm, target=2800)

# --- Bave : filets entre les mâchoires (tête) et gouttes pendues à la lèvre inférieure (mâchoire) -----------------
if not BLOCS:
	bm = bmesh.new()
	for x, y, sag in ((0.07, 3.3, 0.05), (-0.09, 3.15, 0.07), (0.11, 3.0, 0.08), (-0.04, 3.38, 0.04), (0.03, 3.08, 0.09), (-0.11, 2.95, 0.06)):
		zc, a, bu, bd = g.keyed(SNOUT, y)
		top = S((x, y, zc - bd - 0.005))
		zc, a, bu, bd = g.keyed(JAW, y - 0.02)
		bottom = S(open_jaw((x * 0.95, y - 0.02, zc + bu + 0.004)))
		mid = (top + bottom) / 2 + Vector((x * 0.3, 0.01, -sag))
		g.tube(bm, [top, mid, bottom], lambda t: 0.005 + 0.006 * math.sin(math.pi * t) ** 2, segments=8, step=0.008)
	piece("Drool", "Drool", "Head", None, bm, target=2000)

	bm = bmesh.new()
	for x, y, length in ((0.06, 3.3, 0.24), (-0.08, 3.18, 0.34), (0.1, 3.0, 0.16)):
		zc, a, bu, bd = g.keyed(JAW, y)
		p0 = S(open_jaw((math.copysign(a * 0.85, x), y, zc - bd * 0.2)))
		pts = [p0, p0 + Vector((math.copysign(0.02, x), 0.01, -length * 0.5)), p0 + Vector((math.copysign(0.025, x), 0.012, -length))]
		g.tube(bm, pts, lambda t: 0.006 + 0.004 * t, segments=8, step=0.01)
		g.ellipsoid(bm, pts[-1] + Vector((0, 0, -0.012)), (0.018, 0.018, 0.026), segments=10, rings=8)
	piece("JawDrool", "Drool", "Jaw", S(JAW_HINGE), bm, target=1200)

# --- Corps : thorax bossu (organe de visée fondu dedans), croupe qui plonge dans la gaine, gaine -------------------
def sheath_ring(s, th):
	"""Cette méthode permet de donner le rayon relatif de la gaine en un point : anneaux réguliers et lèvre arrière
	évasée en quatre lobes."""
	if BLOCS:
		return 1.0
	bands = 0.025 * abs(math.sin(math.pi * (s + 0.03 * math.sin(th * 3)) / 0.17)) ** 3
	flare = 0.09 * g.smoothstep(SHEATH_END - 0.2, SHEATH_END, s)
	lobes = 0.07 * max(0.0, math.cos(4 * (th - UP_ANGLE - math.pi / 4))) * g.smoothstep(SHEATH_END - 0.14, SHEATH_END, s)
	return 1 + bands + flare + lobes


def sheath(bm):
	"""Cette méthode permet de construire la gaine : coque creuse autour de l'avant-bras droit, fermée et arrondie
	devant le poignet (fondue dans le thorax), ouverte à l'arrière (lèvre épaisse qui rentre de 0,25)."""
	steps = int((SHEATH_END + 0.17) / (STEP / 1.5))
	outer_s = [-0.17 + (SHEATH_END + 0.17) * i / (steps - 1) for i in range(steps)]
	inner_s = [SHEATH_END - 0.25 * i / 6 for i in range(7)]

	def ring_pts(s, half, mult):
		out = []
		for j in range(SEG):
			th = 2 * math.pi * j / SEG
			u, v = g.superellipse(half, half, half, 3.2)(th)
			m = mult(s, th)
			out.append(arm_point(s, u * m, v * m))
		return out

	def outer_mult(s, th):
		# avant arrondi : la section se resserre sur 0,17 devant le poignet
		front = math.sqrt(max(0.0, 1 - (min(s, 0.0) / 0.175) ** 2))
		return sheath_ring(s, th) * max(front, 0.05)

	outer = [ring_pts(s, ARM_HALF + 0.075, outer_mult) for s in outer_s]
	inner = [ring_pts(s, ARM_HALF + 0.02, lambda s_, th: 1 + 0.07 * g.smoothstep(SHEATH_END - 0.2, SHEATH_END, s_)) for s in inner_s]
	rings = [[bm.verts.new(p) for p in r] for r in outer + inner]
	for a, b in zip(rings, rings[1:]):
		for j in range(SEG):
			k = (j + 1) % SEG
			bm.faces.new((a[j], a[k], b[k], b[j]))
	for ring_, center in ((rings[0], arm_point(-0.175)), (rings[-1], arm_point(inner_s[-1]))):
		c = bm.verts.new(center)
		for j in range(SEG):
			bm.faces.new((ring_[j], ring_[(j + 1) % SEG], c))


bm = bmesh.new()
g.hull(bm, THORAX, -0.72, 1.0, int(1.7 / STEP), SEG)
# sternum : relie le bas du thorax au dessus de la gaine
g.hull(bm, [(0.75, -0.2, 0.09, 0.06, 0.08), (0.1, -0.24, 0.12, 0.07, 0.1), (-0.4, -0.2, 0.1, 0.06, 0.08)], -0.4, 0.75, int(1.2 / STEP), SEG // 2)
if not BLOCS:
	# arcade sourcilière au-dessus de l'œil, bourrelet de l'oculaire arrière
	g.tube(bm, [(-0.1, 0.12, EYE_Z + 0.05), (-0.075, 0.27, EYE_Z + 0.075), (0, 0.33, EYE_Z + 0.085), (0.075, 0.27, EYE_Z + 0.075), (0.1, 0.12, EYE_Z + 0.05)], lambda t: 0.028, segments=12)
	# carène dorsale de la bosse, entre l'œil et l'oculaire
	g.tube(bm, [crest_point(y) for y in (0.15, -0.05, -0.25, -0.42)], lambda t: 0.03, segments=12, bump=g.rings_bump(6, 0.3))
	# bourrelet autour de la pupille de l'oculaire arrière (à fleur de la pente de la croupe)
	g.tube(bm, g.catmull([(0.035 * math.cos(a), OCULAR.y, EYE_Z + 0.05 * math.sin(a)) for a in [k * math.pi / 8 for k in range(17)]], 40), lambda t: 0.012, segments=10)
thick(bm)
# croupe : le dos plonge dans le haut de la gaine
g.tube(
	bm,
	[S((0, -0.45, 0.24)), S((0.01, -0.68, 0.12)), Vector((0.05, -0.62, -0.18)), LIP_TOP + Vector((0, 0.1, 0.05))],
	lambda t: 0.2 - 0.06 * t,
	segments=SEG,
	step=STEP / 2 if not BLOCS else 0.1,
)
sheath(bm)
if not BLOCS:
	# tendons qui accrochent la gaine aux flancs, tuyaux le long de la gaine
	for side in (-1, 1):
		g.tube(
			bm,
			[S((side * 0.2, 0.4, -0.05)), S((side * 0.23, 0.2, -0.2)), arm_point(0.25, *(face_normal(UP_ANGLE + side * 0.9).dot(a) * (ARM_HALF + 0.07) for a in (ARM_X, ARM_Z)))],
			lambda t: 0.04,
			segments=12,
			bump=g.rings_bump(10, 0.2),
		)
	for k in range(-2, 3):
		ang = UP_ANGLE + k * 0.55
		pts = [arm_point(s, *(face_normal(ang).dot(a) * (ARM_HALF + 0.085) for a in (ARM_X, ARM_Z))) for s in (-0.05, 0.2, 0.42)]
		g.tube(bm, pts, lambda t: 0.022, segments=10, bump=g.rings_bump(14, 0.3))
piece("Body", "Carapace", "Handle", None, bm, fuse=VOXEL, target=13000)

# œil de visée (pièce Eye : œil avant tourné vers la cible + pupille fendue de l'oculaire arrière) et sa paupière
bm = bmesh.new()
g.ellipsoid(bm, EYE, (EYE_R, EYE_R, EYE_R * 0.95), segments=24, rings=14)
g.ellipsoid(bm, OCULAR + Vector((0, 0.004, 0)), (0.02, 0.014, 0.05), segments=16, rings=10)
piece("Eye", "Eye", "Body", EYE, bm)

bm = bmesh.new()
bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=14, radius=EYE_R + 0.012)
# paupière : calotte supérieure de l'œil, mi-close (sommets au-dessus du tiers de la hauteur)
bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < (EYE_R + 0.012) * 0.3], context="VERTS")
bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.012)
bm.transform(Matrix.Translation(EYE) @ Matrix.Rotation(math.radians(-15), 4, "X"))
piece("EyeLid", "Membrane", "Body", EYE, bm)

# --- Cœur mécanique et côtes ajourées -----------------------------------------------------------------------------
def core_mod(y, th, u, v):
	"""Cette méthode permet d'annoter le cœur d'anneaux réguliers (colonne mécanique)."""
	k = 1 + 0.06 * abs(math.sin(math.pi * y / 0.08)) ** 6
	return u * k, v * k


bm = bmesh.new()
g.hull(bm, CORE, -0.62, 0.95, int(1.6 / STEP), SEG, mod=None if BLOCS else core_mod)
if not BLOCS:
	for k in range(5):
		a = math.radians(-150 + k * 75)
		g.tube(
			bm,
			[(0.12 * math.cos(a), -0.55, 0.04 + 0.12 * math.sin(a)), (0.17 * math.cos(a), 0.2, 0.03 + 0.17 * math.sin(a)), (0.15 * math.cos(a), 0.85, 0.02 + 0.14 * math.sin(a)), (0.1 * math.cos(a), 1.3, 0.02 + 0.1 * math.sin(a))],
			lambda t: 0.022,
			segments=10,
			bump=g.rings_bump(60, 0.25),
		)
thick(bm)
piece("Core", "Metal", "Body", None, bm, target=5000)

bm = bmesh.new()
for i in range(6):
	y = 0.6 - i * 0.18
	for side in (-1, 1):
		w = 0.285 - 0.01 * abs(i - 2.5)
		top = g.keyed(THORAX, y)
		sweep = 0.1 + 0.03 * i
		pts = [(side * 0.05, y + 0.04, top[0] + top[2] * 0.55), (side * 0.2, y, top[0] + top[2] * 0.1), (side * w, y - sweep * 0.45, 0.06), (side * (w - 0.03), y - sweep * 0.85, -0.14), (side * 0.12, y - sweep, -0.25)]
		g.tube(bm, pts, lambda t: 0.042 * (1 - 0.5 * t), segments=10 if not BLOCS else 6, step=STEP / 1.5 if not BLOCS else 0.08, flat=0.7)
thick(bm)
piece("Ribs", "Carapace", "Body", S((0, 0.1, 0.33)), bm, fuse=VOXEL * 0.8, target=6000)


# --- Colonne : vertèbres en crête (cou, puis croupe jusqu'à la lèvre de la gaine) -----------------------------------
def vertebrae(bm, path, spike, size=1.0, every=0.08):
	"""Cette méthode permet d'aligner des vertèbres (corps, épine dorsale, apophyses) le long d'une courbe (repère
	final), épine de hauteur `spike(t)` vers le haut et l'arrière."""
	pts = g.resample(path, every)
	fr = g.frames(pts)
	for i, (p, (t, side, nrm)) in enumerate(zip(pts, fr)):
		u = i / max(1, len(pts) - 1)
		rot = Matrix((side, t, nrm)).transposed()
		g.ellipsoid(bm, p, (0.065 * size, 0.035 * size, 0.045 * size), segments=12 if not BLOCS else 6, rings=8 if not BLOCS else 4, rot=rot)
		h = spike(u)
		if h > 0.005:
			tip = p + nrm * (h + 0.03) - t * h * 1.1
			g.tube(bm, [p, tip], lambda s, r=0.028 * size: r * (1 - s) + 0.003, segments=8 if not BLOCS else 5, step=0.01 if not BLOCS else h)
		if not BLOCS:
			for sgn in (-1, 1):
				g.tube(bm, [p, p + side * sgn * 0.09 * size - nrm * 0.02 - t * 0.025], lambda s: 0.015 * size * (1 - 0.6 * s), segments=6, step=0.012)


def crest_top(keys, y, lift=0.0):
	"""Cette méthode permet de donner le point haut (repère final) d'une coque à l'ordonnée y."""
	zc, a, bu, bd = g.keyed(keys, y)
	return S((0, y, zc + bu + lift))


bm = bmesh.new()
neck_crest = g.catmull([crest_top(DOME, y, -0.01) for y in (2.7, 2.3, 1.9, 1.5, 1.1, 0.8)], 40)
vertebrae(bm, neck_crest, lambda u: 0.015 + 0.03 * u, size=1.15, every=0.14)
rear_crest = g.catmull([crest_top(THORAX, -0.5, 0.0), crest_top(THORAX, -0.66, -0.03), Vector((0.03, -0.82, 0.1)), Vector((0.07, -0.72, -0.2)), LIP_TOP + Vector((0, 0.03, 0.03))], 40)
vertebrae(bm, rear_crest, lambda u: 0.085 * (1 - u) + 0.015, size=1.1)
piece("Spine", "Bone", "Body", None, bm, target=7000)


# --- Queue : sort de la lèvre de la gaine, s'enroule deux fois autour de l'avant-bras, dard couché sur les spires ---
def tail_radius(t):
	"""Cette méthode permet de donner le rayon de la queue le long de son tracé (épaisse à la base, fine au bout)."""
	return 0.085 - 0.04 * t


def coil_path():
	"""Cette méthode permet de tracer la queue : spirale au ras de l'avant-bras (section carrée arrondie, écart du rayon
	de la queue) de la lèvre de la gaine vers le coude, finissant sur la face tournée vers le joueur, puis retour
	au-dessus des spires vers la gaine (le dard s'y couche, visible en vue du tireur)."""
	turns = 2 + ((CAM_ANGLE - UP_ANGLE) % (2 * math.pi)) / (2 * math.pi)
	pts = [LIP_TOP - ARM_DIR * 0.06]
	n = 200
	for i in range(n):
		t = i / (n - 1)
		th = UP_ANGLE + 2 * math.pi * turns * t
		r = tail_radius(0.8 * t)
		half = ARM_HALF + r + 0.006
		u, v = g.superellipse(half, half, half, 6)(th)
		pts.append(arm_point(COIL_START + (COIL_END - COIL_START) * t, u, v))
	# retour : la queue se relève au-dessus de la dernière spire et revient vers la gaine sur la face du joueur
	n_cam = face_normal(CAM_ANGLE)
	lift = ARM_HALF + 2 * tail_radius(0.8) + 0.06
	for s, h in ((COIL_END + 0.06, lift * 0.75), (COIL_END - 0.02, lift), (COIL_END - 0.14, lift - 0.02)):
		pts.append(arm_point(s) + n_cam * h)
	return pts


bm = bmesh.new()
path = coil_path()
g.tube(bm, path, lambda t: tail_radius(t), segments=14 if not BLOCS else 6, step=0.012 if not BLOCS else 0.05, bump=None if BLOCS else g.rings_bump(len(g.resample(path, 0.075)), 0.3, 0.8), up=ARM_DIR)
piece("Tail", "Bone", "RightLowerArm", LIP_TOP, bm, target=8000)

# dard : lame courbe couchée sur les spires, pointe vers la gaine
base = path[-1]
toward = (path[-1] - path[-2]).normalized()
n_cam = face_normal(CAM_ANGLE)
bm = bmesh.new()
g.tube(
	bm,
	[base - toward * 0.03, base + toward * 0.1 + n_cam * 0.025, base + toward * 0.22 + n_cam * 0.005],
	lambda t: 0.06 * (1 - t) ** 0.9 + 0.002,
	segments=12 if not BLOCS else 6,
	step=0.01 if not BLOCS else 0.08,
	flat=0.45,
	up=n_cam,
)
piece("Stinger", "Carapace", "Tail", base, bm)

# --- Sortie : parts.json (repère Roblox de l'arme) et .blend -------------------------------------------------------
bpy.context.view_layer.update()
out_parts = []
for obj, look, parent, pivot in PIECES:
	vs = [v.co for v in obj.data.vertices]
	lo = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
	hi = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
	center = (lo + hi) / 2
	size = hi - lo
	out_parts.append(
		{
			"name": obj.name,
			"look": look,
			"parent": parent,
			"center": [round(c, 5) for c in g.bl_to_rbx(center)],
			"size": [round(size.x, 5), round(size.z, 5), round(size.y, 5)],
			"pivot": [round(c, 5) for c in g.bl_to_rbx(pivot if pivot is not None else center)],
			"triangles": g.triangles(obj),
		}
	)
total = sum(p["triangles"] for p in out_parts)
print("\n".join(f"{p['name']:<10} {p['look']:<9} {p['triangles']:>6} tris" for p in out_parts))
print(f"total {total} triangles, {len(out_parts)} pièces")
landmarks = {
	"muzzle": CONTRACT["muzzle"],
	"sight_eye": CONTRACT["sight_eye"],
	"grip_left": CONTRACT["grip_left"],
	"grip_right": CONTRACT["grip_right"],
	"forearm_entry": [round(c, 4) for c in g.bl_to_rbx(arm_point(SHEATH_END))],
	"jaw_hinge": [round(c, 4) for c in g.bl_to_rbx(S(JAW_HINGE))],
	"eye": [round(c, 4) for c in g.bl_to_rbx(EYE)],
	"tail_base": [round(c, 4) for c in g.bl_to_rbx(LIP_TOP)],
}
print("repères (Roblox, repère de l'arme) :", json.dumps(landmarks))
if not BLOCS:
	with open(os.path.join(HERE, "parts.json"), "w", encoding="utf-8") as f:
		json.dump({"pose": BUILD_POSE, "landmarks": landmarks, "parts": out_parts, "triangles": total}, f, indent=1, ensure_ascii=False)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(OUT))
print("écrit", OUT)
