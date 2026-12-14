"""Balisong (#725, étape 1) : rendus Workbench des planches de relecture (assemblées ensuite par balisong_compose.py).

  blender -b --factory-startup --python assets/balisong_knife/balisong_boards.py -- <nox_balisong.glb> <tex_propres> <tex_brutes> <karambit.fbx> <dossier_sortie> [<otf.fbx>]

<tex_propres>, <tex_brutes> : sorties de balisong_maps.py (sans / avec --brut). <karambit.fbx> : export de
assets/karambit_knife/export_cgtrader.py (studs, tourné de 180° autour de Z), remis ici en pouces dans le repère du
karambit pour être à la même échelle que le balisong ; ses cartes sont celles de assets/karambit_knife/textures_cgtrader/.
Workbench seulement (secondes) : couleur de base + lumière studio, sans métal, rugosité ni normal map.
Rendus : comp_<vue>_<BAL|KAR>.png, tireur_<BAL|KAR>[_masque].png (+ mesures), pieces_*.png, marque_*.png.
Variables : BAL_PLANCHES (comparaison,tireur,marque,pieces) pour refaire une partie seulement.
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
NS = {"__name__": "balisong_import", "__file__": os.path.join(HERE, "balisong_import.py")}
with open(NS["__file__"], encoding="utf-8") as fh:
	exec(compile(fh.read(), NS["__file__"], "exec"), NS)
argv = sys.argv[sys.argv.index("--") + 1 :]
GLB, TEX_CLEAN, TEX_RAW, KAR_FBX, OUT = argv[:5]
OTF_FBX = argv[5] if len(argv) > 5 else ""  # optionnel : OTF rejeté (#722), vue du tireur seulement, sans ses cartes
KAR_TEX = os.path.join(ROOT, "assets", "karambit_knife", "textures_cgtrader")
STUD_PER_INCH = 0.3125
VIEWMODEL_SCALE = 1.3  # échelle du couteau dans le viewmodel (docs/assets.md, karambit)
MM = 25.4
os.makedirs(OUT, exist_ok=True)
bbox, tri_count = NS["world_bbox"], NS["tri_count"]


def import_fbx_knife(path, prefix):
	"""Cette méthode permet d'importer le FBX d'un couteau exporté pour Roblox (karambit, OTF) et de le remettre dans son
	repère d'origine en pouces (rotation de 180° autour de Z annulée, studs -> pouces) ; renvoie ses pièces."""
	before = set(bpy.data.objects)
	bpy.ops.import_scene.fbx(filepath=path)
	bpy.context.view_layer.update()
	obs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
	back = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(1 / STUD_PER_INCH, 4)
	for ob in obs:
		mw = ob.matrix_world.copy()
		ob.parent = None
		ob.data.transform(back @ mw)
		ob.matrix_world = Matrix.Identity(4)
		ob.name = prefix + ob.name.split(".")[0]
	for o in [o for o in bpy.data.objects if o not in before and o.type != "MESH"]:
		bpy.data.objects.remove(o, do_unlink=True)
	return obs


def setup_workbench(w, h):
	"""Cette méthode permet de régler Workbench pour juger les textures : couleur de la carte, lumière studio, reflets."""
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sc.render.film_transparent = True
	sc.render.resolution_x, sc.render.resolution_y = w, h
	sc.render.resolution_percentage = 100
	sc.view_settings.view_transform = "Standard"
	sh = sc.display.shading
	sh.light, sh.color_type = "STUDIO", "TEXTURE"
	sh.show_specular_highlight = True
	sh.show_cavity = False
	sh.show_xray = False


def only(obs):
	"""Cette méthode permet de ne rendre que les objets donnés."""
	names = {o.name for o in obs}
	for o in bpy.data.objects:
		if o.type == "MESH":
			o.hide_render = o.name not in names


def shoot(cam, path, center, direction, ortho=0.0, lens=50.0, dist=40.0, up=(0, 0, 1)):
	"""Cette méthode permet de rendre une vue : caméra à dist de center selon direction, orthographique si ortho > 0."""
	d = Vector(direction).normalized()
	upv = Vector(up)
	if abs(d.dot(upv)) > 0.99:
		upv = Vector((0, 1, 0))
	x = upv.cross(d).normalized()
	y = d.cross(x)
	cam.matrix_world = Matrix((x, y, d)).transposed().to_4x4()
	cam.location = Vector(center) + d * dist
	cam.data.type = "ORTHO" if ortho else "PERSP"
	cam.data.sensor_fit = "AUTO"  # la vue tireur passe en VERTICAL : l'échelle ortho redevient la largeur
	cam.data.ortho_scale = ortho or 1
	cam.data.lens = lens
	cam.data.clip_start, cam.data.clip_end = 0.05, 500
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	print("RENDU", path)


def center_of(obs):
	"""Cette méthode permet de lire le centre de la boîte englobante d'une liste d'objets."""
	lo, hi = bbox(obs)
	return (lo + hi) / 2


# Vues de comparaison (nom, direction de la caméra, échelle ortho en pouces, 0 = perspective). Même cadrage pour les deux.
COMP_VIEWS = [
	("profil_gauche", (-1, 0, 0), 9.8),
	("profil_droit", (1, 0, 0), 9.8),
	("trois_quarts", (-1.0, 0.9, 0.55), 0),
	("dessus", (0, 0, 1), 9.8),
]


def comparison(cam, bal, kar):
	"""Cette méthode permet de rendre le balisong et le karambit sous les mêmes vues, à la même échelle (caméra centrée sur
	chaque couteau, même échelle orthographique ou même distance et focale), plus un gros plan du manche de chacun."""
	setup_workbench(1600, 560)
	for tag, obs in (("BAL", bal), ("KAR", kar)):
		only(obs)
		c = center_of(obs)
		for name, d, s in COMP_VIEWS:
			up = (1, 0, 0) if name == "dessus" else (0, 0, 1)  # dessus : pointe à gauche comme le profil gauche
			shoot(cam, os.path.join(OUT, f"comp_{name}_{tag}.png"), c, d, ortho=s, lens=105, dist=45, up=up)
	setup_workbench(1200, 800)  # gros plan : 3,2 po de large, même grossissement pour les deux
	for tag, obs in (("BAL", bal), ("KAR", kar)):
		only(obs)
		hs = [o for o in obs if "Handle" in o.name]
		hc = center_of(hs)
		_, hhi = bbox(hs)
		hc.y = hhi.y - 1.3  # haut du manche, côté pivot / garde
		shoot(cam, os.path.join(OUT, f"comp_manche_{tag}.png"), hc, (-1, 0.35, 0.45), ortho=3.2)


# Vue du tireur : poing approximatif (boîte) dont l'avant affleure l'avant du manche (côté lame), puis l'avant-bras.
# Dimensions en pouces réels du couteau, passées au x1,3 avec lui : poing 4,0 long (≈ 10 cm, 4 doigts), section
# 1,3 (épaisseur, X) x 1,6 (hauteur, Z) ; avant-bras 9 po, section 1,2 x 1,2, dans le prolongement du manche.
FIST = (1.3, 4.0, 1.6)
FOREARM = (1.2, 9.0, 1.2)
TIREUR_TIP = (-0.5, 1.0, 0.3)  # pointe vers l'avant, un peu à gauche et vers le haut (repère caméra : +Y devant, +Z haut)
TIREUR_ROLL = 40.0  # roulis autour de la lame (degrés), celui de la planche de l'OTF
TIREUR_DEPTH = 3.0  # studs, profondeur du poing devant l'œil
GRIP_SCREEN = (0.45, -0.6)  # centre du poing à l'écran (x, y de -1 à 1), là où le poing tient la M9 / le karambit


def knife_frame(tip, roll):
	"""Cette méthode permet de construire l'orientation du couteau (X épaisseur, Y pointe, Z dos) pour une pointe dirigée
	vers tip, dos vers le haut puis tourné de roll degrés autour de la lame."""
	t = Vector(tip).normalized()
	s = (Vector((0, 0, 1)) - t * t.z).normalized()
	x = t.cross(s)
	rot = Matrix.Rotation(math.radians(roll), 3, t)
	x, s = rot @ x, rot @ s
	return Matrix((x, t, s)).transposed().to_4x4()


def box(name, center, size, color):
	"""Cette méthode permet de créer une boîte (poing, avant-bras) de centre et de taille données, couleur d'objet."""
	bpy.ops.mesh.primitive_cube_add(size=1, location=center)
	ob = bpy.context.active_object
	ob.name = name
	ob.scale = size
	bpy.ops.object.transform_apply(location=True, rotation=False, scale=True)
	ob.location = Vector()
	mat = bpy.data.materials.new(name + "_Mat")
	mat.diffuse_color = color
	ob.data.materials.append(mat)
	ob.color = color
	return ob


def handle_axis(obs):
	"""Cette méthode permet de lire l'avant du manche (y max des pièces de manche) et la hauteur de son axe (centre en z)."""
	hs = [o for o in obs if "Handle" in o.name and "Studs" not in o.name]
	lo, hi = bbox(hs)
	return hi.y, (lo.z + hi.z) / 2, hi.y - lo.y


def blade_obj(obs):
	"""Cette méthode permet de trouver la pièce lame d'un couteau."""
	return next(o for o in obs if o.name.endswith("Blade"))


def project_px(cam, p, w, h):
	"""Cette méthode permet de projeter un point monde en pixels de l'image (x vers la droite, y vers le bas)."""
	v = world_to_camera_view(bpy.context.scene, cam, p)
	return Vector((v.x * w, (1 - v.y) * h))


def red_pixels(path):
	"""Cette méthode permet de compter les pixels rouges (lame visible) d'un rendu en couleurs d'objet."""
	img = bpy.data.images.load(path)
	px = np.array(img.pixels[:]).reshape(img.size[1], img.size[0], 4)
	bpy.data.images.remove(img)
	mask = (px[..., 0] > 0.6) & (px[..., 1] < 0.3) & (px[..., 2] < 0.3) & (px[..., 3] > 0.5)
	return int(mask.sum())


def viewer(cam, knives):
	"""Cette méthode permet d'approcher la vue du tireur (FOV vertical 90°, 16:9) avec un poing approximatif : couteau au
	x1,3 du viewmodel, poing centré en GRIP_SCREEN, avant du poing sur l'avant du manche ; mesure la lame visible.
	knives : liste (étiquette, pièces)."""
	w, h = 1920, 1080
	setup_workbench(w, h)
	sc = bpy.context.scene
	cam.data.type = "PERSP"
	cam.data.sensor_fit = "VERTICAL"
	cam.data.angle_y = math.radians(90)
	cam.matrix_world = Matrix.Rotation(math.radians(90), 4, "X")  # regard vers +Y, haut +Z
	depth = TIREUR_DEPTH / STUD_PER_INCH
	grip = Vector((GRIP_SCREEN[0] * depth * 16 / 9, depth, GRIP_SCREEN[1] * depth))
	results = {}
	for tag, obs in knives:
		front, axis_z, hlen = handle_axis(obs)
		anchor = Vector((0, front - FIST[1] / 2, axis_z))  # centre du poing dans le repère du couteau
		fist = box("Fist", anchor, FIST, (0.42, 0.40, 0.38, 1))
		arm = box("Forearm", anchor - Vector((0, FIST[1] / 2 + FOREARM[1] / 2, 0)), FOREARM, (0.42, 0.40, 0.38, 1))
		pose = Matrix.Translation(grip) @ knife_frame(TIREUR_TIP, TIREUR_ROLL) @ Matrix.Scale(VIEWMODEL_SCALE, 4) @ Matrix.Translation(-anchor)
		group = obs + [fist, arm]
		saved = [o.matrix_world.copy() for o in group]
		for o in group:
			o.matrix_world = pose @ o.matrix_world
		bpy.context.view_layer.update()
		only(group)
		sh = sc.display.shading
		sh.color_type = "TEXTURE"
		sc.render.filepath = os.path.join(OUT, f"tireur_{tag}.png")
		bpy.ops.render.render(write_still=True)
		# masque : lame rouge, le reste gris (couleur d'objet), pour compter ce qui dépasse du poing
		blade = blade_obj(obs)
		for o in group:
			o.color = (1, 0, 0, 1) if o == blade else (0.5, 0.5, 0.5, 1)
		sh.color_type, sh.light = "OBJECT", "FLAT"
		mask_path = os.path.join(OUT, f"tireur_{tag}_masque.png")
		sc.render.filepath = mask_path
		bpy.ops.render.render(write_still=True)
		sh.color_type, sh.light = "TEXTURE", "STUDIO"
		n_red = red_pixels(mask_path)
		bw = blade.matrix_world
		tip = max((bw @ v.co for v in blade.data.vertices), key=lambda p: (pose.inverted() @ p).y)
		fist_front = pose @ Vector((0, front, axis_z))
		d_px = (project_px(cam, tip, w, h) - project_px(cam, fist_front, w, h)).length
		blo, bhi = bbox([blade])
		results[tag] = {
			"lame_hors_poing_mm": ((pose.inverted() @ tip).y - front) * MM,
			"manche_mm": hlen * MM,
			"px_pointe_avant_poing": d_px,
			"px_lame_visible": n_red,
		}
		print(f"[tireur] {tag} : lame hors du poing {results[tag]['lame_hors_poing_mm']:.1f} mm (taille réelle), manche {hlen * MM:.1f} mm ; à l'écran : avant du poing -> pointe {d_px:.0f} px, {n_red} px de lame visibles (image {w} x {h})")
		for o, m in zip(group, saved):
			o.matrix_world = m
		for o in (fist, arm):
			bpy.data.objects.remove(o, do_unlink=True)
	with open(os.path.join(OUT, "tireur_mesures.txt"), "w", encoding="utf-8") as fh:
		for tag, r in results.items():
			fh.write(f"{tag} " + " ".join(f"{k}={v:.1f}" for k, v in r.items()) + "\n")


def marker(name, p, color, radius=0.07, length=1.4):
	"""Cette méthode permet de poser un repère d'axe (cylindre fin selon X) sur un axe de pivot."""
	bpy.ops.mesh.primitive_cylinder_add(radius=radius, depth=length, location=p, rotation=(0, math.pi / 2, 0))
	ob = bpy.context.active_object
	ob.name = name
	ob.color = color
	mat = bpy.data.materials.new(name + "_Mat")
	mat.diffuse_color = color
	ob.data.materials.append(mat)
	return ob


PIECE_COLORS = {"Blade": (1.0, 0.45, 0.15, 1), "SafeHandle": (0.3, 0.55, 1.0, 1), "BiteHandle": (0.35, 0.8, 0.35, 1), "Latch": (0.95, 0.85, 0.2, 1)}


def pieces_board(cam, pieces, info):
	"""Cette méthode permet de rendre la vue éclatée des pièces, puis les positions ouvert / mi-course / fermé, en texture et
	en couleurs de pièce (transparence), axes de pivot marqués."""
	obs = list(pieces.values())
	setup_workbench(1600, 900)
	sh = bpy.context.scene.display.shading
	marks = [marker(f"Axe_{n}", info["axes"][n], (1, 0, 1, 1)) for n in ("BiteHandle", "SafeHandle")]
	latch_mark = marker("Axe_Latch", Vector(), (1, 0, 1, 1), radius=0.045, length=0.9)
	latch_mark.parent = pieces["Latch"]
	latch_mark.matrix_parent_inverse = Matrix.Identity(4)
	zens = []
	for i, zp in enumerate(info["zen_pins"]):  # butées des manches, en cyan, tournent avec leur manche
		z = marker(f"Zen_{i}", zp, (0, 0.9, 0.9, 1), radius=0.05, length=1.2)
		holder_z = pieces["BiteHandle"] if zp.z < 0 else pieces["SafeHandle"]
		z.parent = holder_z
		z.matrix_parent_inverse = holder_z.matrix_world.inverted()
		zens.append(z)
	view = obs + marks + [latch_mark] + zens
	c = Vector((0, 0.2, 0))
	# éclaté : manches écartés en Z, loquet sorti du bout
	offsets = {"SafeHandle": Vector((0, 0, 1.6)), "BiteHandle": Vector((0, 0, -1.6)), "Latch": Vector((0, -0.9, -1.2))}
	latch, holder = pieces["Latch"], pieces[info["latch_holder"]]
	latch_world = latch.matrix_world.copy()  # repos : rotation nulle, origine sur l'axe du loquet
	latch.parent = None
	latch.matrix_world = latch_world
	base = {n: pieces[n].location.copy() for n in pieces}
	for n in ("SafeHandle", "BiteHandle", "Latch"):
		pieces[n].location = base[n] + offsets[n]
	marks[0].location, marks[1].location = info["axes"]["BiteHandle"] + offsets["BiteHandle"], info["axes"]["SafeHandle"] + offsets["SafeHandle"]
	bpy.context.view_layer.update()
	only(view)
	shoot(cam, os.path.join(OUT, "pieces_eclate_profil.png"), c, (-1, 0, 0), ortho=11.5)
	sh.color_type = "OBJECT"
	for n, o in pieces.items():
		o.color = PIECE_COLORS[n]
	shoot(cam, os.path.join(OUT, "pieces_eclate_couleurs.png"), c, (-1, 0, 0), ortho=11.5)
	sh.color_type = "TEXTURE"
	for n in pieces:
		pieces[n].location = base[n]
	marks[0].location, marks[1].location = info["axes"]["BiteHandle"], info["axes"]["SafeHandle"]
	bpy.context.view_layer.update()
	latch.parent = holder  # le loquet suit de nouveau son manche
	latch.matrix_parent_inverse = holder.matrix_world.inverted()
	bpy.context.view_layer.update()
	for t, tag in ((0.0, "ouvert"), (0.5, "mi"), (1.0, "ferme")):
		NS["set_pose"](pieces, t)
		shoot(cam, os.path.join(OUT, f"pieces_{tag}_profil.png"), c, (-1, 0, 0), ortho=11.5)
		shoot(cam, os.path.join(OUT, f"pieces_{tag}_34.png"), c + Vector((0, 0, 0)), (-1, 0.6, 0.7), ortho=11.5)
		sh.color_type, sh.show_xray, sh.xray_alpha = "OBJECT", True, 0.45
		shoot(cam, os.path.join(OUT, f"pieces_{tag}_xray.png"), c, (-1, 0, 0), ortho=11.5)
		sh.color_type, sh.show_xray = "TEXTURE", False
	NS["set_pose"](pieces, 1.0)  # coupes de la position fermée, dessinées par balisong_compose.py
	cuts = [{"y_mm": y * MM, "segs": {n: NS["section_segments"](o, y) for n, o in pieces.items()}} for y in SECTION_Y]
	with open(os.path.join(OUT, "coupes_ferme.json"), "w", encoding="utf-8") as fh:
		json.dump(cuts, fh)
	NS["set_pose"](pieces, 0)
	for o in marks + [latch_mark] + zens:
		bpy.data.objects.remove(o, do_unlink=True)


SECTION_Y = (0.3, 1.0, 2.0, 3.0, 3.9, 4.15)  # pouces, du talon à la pointe (pointe à 4,2 po une fois fermé)


def rejected_pivots(cam):
	"""Cette méthode permet de rendre la variante rejetée (axes sur les zen pins) à mi-course et fermée, pour montrer
	pourquoi les pivots sont les vis : pointe qui dépasse, manches qui se croisent."""
	pieces, info = NS["place"](GLB, pivots="goupilles")
	NS["hook_textures"](pieces, TEX_CLEAN)
	setup_workbench(1600, 900)
	marks = [marker(f"AxeR_{n}", info["axes"][n], (1, 0, 1, 1)) for n in ("BiteHandle", "SafeHandle")]
	only(list(pieces.values()) + marks)
	c = Vector((0, 0.2, 0))
	for t, tag in ((0.5, "mi"), (1.0, "ferme")):
		NS["set_pose"](pieces, t)
		shoot(cam, os.path.join(OUT, f"rejete_{tag}_profil.png"), c, (-1, 0, 0), ortho=11.5)
	for o in list(pieces.values()) + marks:
		bpy.data.objects.remove(o, do_unlink=True)


def uv_point(ob, u, v):
	"""Cette méthode permet de trouver le point 3D (et la normale de la face) d'un maillage qui porte la coordonnée UV
	(u, v) lorsqu'on veut viser une zone de la texture ; renvoie (point, normale) ou None."""
	me = ob.data
	me.calc_loop_triangles()
	uvl = me.uv_layers.active.data
	for tri in me.loop_triangles:
		a, b, c = (Vector((*uvl[i].uv, 0)) for i in tri.loops)
		p = Vector((u, v, 0))
		den = (b - a).cross(c - a).z
		if abs(den) < 1e-12:
			continue
		w1 = (p - a).cross(c - a).z / den
		w2 = (b - a).cross(p - a).z / den
		w0 = 1 - w1 - w2
		if min(w0, w1, w2) >= -1e-6:
			va, vb, vc = (me.vertices[i].co for i in tri.vertices)
			return ob.matrix_world @ (va * w0 + vb * w1 + vc * w2), (ob.matrix_world.to_3x3() @ tri.normal).normalized()
	return None


# Zones de marquage (balisong_maps.MARKS) : centre en pixels 2048 de la carte de la lame, largeur cadrée (pouces).
MARK_VIEWS = [("stal_440", 187, 270, 0.9), ("noks_logo", 511, 249, 0.9), ("signature", 179, 519, 1.4), ("balisong", 509, 530, 1.4)]


def mark_board(cam, pieces):
	"""Cette méthode permet de rendre chaque zone de marquage de face, en gros plan, avec les cartes brutes puis propres,
	plus une vue en biais (comme en jeu)."""
	setup_workbench(1000, 1000)
	obs = list(pieces.values())
	only(obs)
	for name, px, py, width in MARK_VIEWS:
		hit = uv_point(pieces["Blade"], px / 2048, 1 - py / 2048)
		if hit is None:
			print("[marque] zone introuvable", name)
			continue
		p, n = hit
		print(f"[marque] {name} : point {tuple(round(c, 3) for c in p)} normale {tuple(round(c, 2) for c in n)}")
		for tag, tex in (("avant", TEX_RAW), ("apres", TEX_CLEAN)):
			NS["hook_textures"](pieces, tex)
			shoot(cam, os.path.join(OUT, f"marque_{name}_{tag}.png"), p, n, ortho=width, up=(0, 0, 1))
			d = (n + Vector((0, -0.5, 0.45))).normalized()
			shoot(cam, os.path.join(OUT, f"marque_{name}_{tag}_biais.png"), p, d, lens=120, dist=width * 3.4, up=(0, 0, 1))
	NS["hook_textures"](pieces, TEX_CLEAN)


def main():
	"""Cette méthode permet de poser le balisong et le karambit, de compter leurs triangles et de rendre toutes les vues."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	pieces, info = NS["place"](GLB)
	bal = list(pieces.values())
	NS["hook_textures"](pieces, TEX_CLEAN)
	kar = import_fbx_knife(KAR_FBX, "K_")
	kmat = NS["make_material"](KAR_TEX, "Karambit_CG")
	for o in kar:
		o.data.materials.clear()
		o.data.materials.append(kmat)
	otf = import_fbx_knife(OTF_FBX, "O_") if OTF_FBX else []
	for tag, obs in (("BAL", bal), ("KAR", kar), ("OTF", otf)):
		if not obs:
			continue
		lo, hi = bbox(obs)
		print(f"[{tag}] hors tout {(hi.y - lo.y) * MM:.1f} mm ; " + ", ".join(f"{o.name} {tri_count(o)}" for o in obs) + f" ; total {sum(tri_count(o) for o in obs)} tri")
	parts = os.environ.get("BAL_PLANCHES", "comparaison,tireur,marque,pieces").split(",")
	if "comparaison" in parts:
		comparison(cam, bal, kar)
	if "tireur" in parts:
		viewer(cam, [("BAL", bal), ("KAR", kar)] + ([("OTF", otf)] if otf else []))
	if "marque" in parts:
		mark_board(cam, pieces)
	if "pieces" in parts:
		pieces_board(cam, pieces, info)
		for o in bal:
			bpy.data.objects.remove(o, do_unlink=True)
		rejected_pivots(cam)


main()
