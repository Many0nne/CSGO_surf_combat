"""Karambit CGTrader (#695, étape C1) : import, mise à l'échelle dans le repère du R12, planche de comparaison.

  blender -b --factory-startup --python assets/karambit_knife/cgtrader_import.py -- <dossier_source> <dossier_sortie> [samples]

<dossier_source> : Format.fbx + tex/*.png (cartes « Export-01_07 - Default_<Carte>.1001.png »), extraits hors du dépôt.
Le modèle n'est pas retouché : rotation, échelle uniforme et translation seulement.
Repère du R12 (build_karambit.py) : 1 unité = 1 pouce, pointe vers +Y, dos vers +Z, épaisseur sur X. Le FBX a la pointe
vers -X et le dos vers +Z : rotation de -90° autour de Z. Échelle : même longueur hors tout que le R12. Translation : le
centre du trou de l'anneau sur celui du R12 (RING_C), l'épaisseur centrée sur X = 0 : même place de l'index.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
argv = sys.argv[sys.argv.index("--") + 1 :]
SRC, OUT = argv[0], argv[1]
SAMPLES = int(argv[2]) if len(argv) > 2 else 32
TEX = "Export-01_07 - Default_{}.1001.png"
os.makedirs(OUT, exist_ok=True)


def world_bbox(obs):
	"""Cette méthode permet de lire la boîte englobante monde (min, max) d'une liste d'objets maillés, depuis les sommets
	(bound_box reste périmé tant que le depsgraph n'est pas réévalué)."""
	los, his = [], []
	for ob in obs:
		co = np.empty(len(ob.data.vertices) * 3)
		ob.data.vertices.foreach_get("co", co)
		m = np.array(ob.matrix_world)
		pts = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
		los.append(pts.min(axis=0))
		his.append(pts.max(axis=0))
	return Vector(np.min(los, axis=0)), Vector(np.max(his, axis=0))


def build_r12():
	"""Cette méthode permet de construire le R12 (build_karambit.py, puis ses cartes si with_tex) et de suffixer ses objets « _R12 »."""
	ns = {"__name__": "__main__", "TEX_DIR": os.path.join(OUT, "tex_r12"), "MARKING_PATH": os.path.join(HERE, "marking.png")}
	for script in ("build_karambit.py", "make_textures.py"):
		with open(os.path.join(HERE, script), encoding="utf-8") as fh:
			exec(compile(fh.read(), script, "exec"), ns)
	obs = []
	for name in ("Karambit_Blade", "Karambit_Frame", "Karambit_Scales"):
		ob = bpy.data.objects[name]
		ob.name = f"{name}_R12"
		obs.append(ob)
	return obs, ns["RING_C"], ns["RING_R"]


def import_cg():
	"""Cette méthode permet d'importer le FBX, d'appliquer sa transformation (mètres) et de le tourner pointe vers +Y."""
	bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, "Format.fbx"))
	ob = next(o for o in bpy.context.selected_objects if o.type == "MESH")
	bpy.context.view_layer.update()
	ob.data.transform(ob.matrix_world)
	ob.matrix_world = Matrix.Identity(4)
	ob.data.transform(Matrix.Rotation(-math.pi / 2, 4, "Z"))
	ob.name = "Karambit_CG"
	return ob


def hook_textures(ob):
	"""Cette méthode permet de brancher les cartes CGTrader (couleur, métal, rugosité, normales) sur le matériau du modèle."""
	mat = ob.data.materials[0]
	mat.use_nodes = True
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

	def tex(kind, srgb):
		node = nt.nodes.new("ShaderNodeTexImage")
		node.image = bpy.data.images.load(os.path.join(SRC, "tex", TEX.format(kind)))
		node.image.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
		return node

	nt.links.new(tex("BaseColor", True).outputs["Color"], bsdf.inputs["Base Color"])
	nt.links.new(tex("Metallic", False).outputs["Color"], bsdf.inputs["Metallic"])
	nt.links.new(tex("Roughness", False).outputs["Color"], bsdf.inputs["Roughness"])
	nm = nt.nodes.new("ShaderNodeNormalMap")
	nt.links.new(tex("Normal", False).outputs["Color"], nm.inputs["Color"])
	nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])


def silhouette_hole(ob, cam):
	"""Cette méthode permet de trouver le trou de l'anneau sur une silhouette de profil (pixels vides fermés) lorsque le
	modèle est vu de -X ; renvoie son centre (y, z) et son rayon équivalent en unités monde."""
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sc.render.film_transparent = True
	w, h = 2400, 1200
	sc.render.resolution_x, sc.render.resolution_y = w, h
	lo, hi = world_bbox([ob])
	c = (lo + hi) / 2
	scale = (hi.y - lo.y) * 1.1
	cam.data.type, cam.data.ortho_scale = "ORTHO", scale
	cam.location = Vector((c.x - 40, c.y, c.z))
	cam.rotation_euler = Vector((1, 0, 0)).to_track_quat("-Z", "Y").to_euler()
	only([ob])
	path = os.path.join(OUT, "_silhouette.png")
	sc.render.filepath = path
	bpy.ops.render.render(write_still=True)
	img = bpy.data.images.load(path)
	alpha = np.array(img.pixels[:]).reshape(h, w, 4)[..., 3]
	bpy.data.images.remove(img)
	os.remove(path)
	empty = alpha < 0.5
	out = np.zeros_like(empty)
	out[0, :], out[-1, :], out[:, 0], out[:, -1] = empty[0, :], empty[-1, :], empty[:, 0], empty[:, -1]
	while True:  # remplissage depuis le bord : les pixels vides non atteints sont dans un trou
		grown = out.copy()
		grown[1:] |= out[:-1]
		grown[:-1] |= out[1:]
		grown[:, 1:] |= out[:, :-1]
		grown[:, :-1] |= out[:, 1:]
		grown &= empty
		if (grown == out).all():
			break
		out = grown
	py, px = np.nonzero(empty & ~out)
	s = scale / w
	y = c.y - (px.mean() - w / 2 + 0.5) * s  # vu de -X, +Y est à gauche de l'image
	z = c.z + (py.mean() - h / 2 + 0.5) * s  # pixels de Blender : ligne 0 en bas
	return Vector((y, z)), math.sqrt(len(px) / math.pi) * s


GRIP_Y = 0.7  # au-delà (vers la pointe) commence la lame : l'ajustement d'inclinaison ne regarde que le manche


def profile_mask(obs, cam, w=480, h=270):
	"""Cette méthode permet de rendre la silhouette de profil gauche (cadrage de la planche) des objets donnés, limitée au
	manche (y < GRIP_Y), en tableau booléen."""
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sc.render.film_transparent = True
	sc.render.resolution_x, sc.render.resolution_y = w, h
	cam.data.type, cam.data.ortho_scale = "ORTHO", 8.4
	cam.location = Vector((-40, 0, 0))
	cam.rotation_euler = Vector((1, 0, 0)).to_track_quat("-Z", "Y").to_euler()
	only(obs)
	path = os.path.join(OUT, "_mask.png")
	sc.render.filepath = path
	bpy.ops.render.render(write_still=True)
	img = bpy.data.images.load(path)
	mask = np.array(img.pixels[:]).reshape(h, w, 4)[..., 3] > 0.5
	bpy.data.images.remove(img)
	os.remove(path)
	ys = -(np.arange(w) - w / 2 + 0.5) * 8.4 / w
	mask[:, ys >= GRIP_Y] = False
	return mask


def fit_tilt(cg, r12, ring_c, length, cam):
	"""Cette méthode permet de chercher l'inclinaison (rotation autour de X, centrée sur le trou de l'anneau, longueur
	hors tout gardée) qui superpose le mieux le manche CGTrader à celui du R12 ; renvoie l'angle en degrés et l'IoU."""
	ref = profile_mask(r12, cam)
	co0 = np.empty(len(cg.data.vertices) * 3)
	cg.data.vertices.foreach_get("co", co0)
	best = (0.0, -1.0)
	for deg in range(-30, 11):
		apply_tilt(cg, co0, deg, ring_c, length)
		m = profile_mask([cg], cam)
		iou = (m & ref).sum() / max((m | ref).sum(), 1)
		if iou > best[1]:
			best = (float(deg), iou)
	cg.data.vertices.foreach_set("co", co0)
	cg.data.update()
	return best


def apply_tilt(cg, co0, deg, ring_c, length):
	"""Cette méthode permet de poser les sommets d'origine co0 tournés de deg autour de X (centre : trou de l'anneau) puis
	remis à la longueur hors tout donnée (échelle centrée sur l'anneau)."""
	pivot = Matrix.Translation(Vector((0, ring_c[0], ring_c[1])))
	rot = pivot @ Matrix.Rotation(math.radians(deg), 4, "X") @ pivot.inverted()
	cg.data.vertices.foreach_set("co", co0)
	cg.data.transform(rot)
	lo, hi = world_bbox([cg])
	cg.data.transform(pivot @ Matrix.Scale(length / (hi.y - lo.y), 4) @ pivot.inverted())
	cg.data.update()


def only(obs):
	"""Cette méthode permet de ne rendre que les objets donnés."""
	names = {o.name for o in obs}
	for o in bpy.data.objects:
		if o.type == "MESH":
			o.hide_render = o.name not in names


VIEWS = [  # mêmes cadrages que render_materials.py (planche R12) : nom, direction, centre visé, échelle ortho (0 = perspective)
	("profil_gauche", (-1, 0, 0), (0, 0, 0), 8.4),
	("trois_quarts", (-1.0, 0.7, 0.55), (0, 0.2, -0.1), 0),
	("dessus", (0, 0, 1), (0, 0, 0), 8.4),
]


def shoot(cam, path, direction, center, scale, lens=120):
	"""Cette méthode permet de placer la caméra (cadrage de render_materials.py) et de rendre une vue dans path."""
	d = Vector(direction).normalized()
	cam.location = Vector(center) + d * 40
	cam.rotation_euler = (0.0, 0.0, -math.pi / 2) if abs(d.z) > 0.9 else (-d).to_track_quat("-Z", "Y").to_euler()
	cam.data.type = "ORTHO" if scale else "PERSP"
	cam.data.ortho_scale = scale or 1
	cam.data.lens = lens
	cam.data.clip_end = 200
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	print("RENDU", path)


def workbench():
	"""Cette méthode permet de régler Workbench (gris uniforme, cavités) pour juger les formes."""
	sc = bpy.context.scene
	sc.render.engine = "BLENDER_WORKBENCH"
	sc.render.film_transparent = True
	sc.render.resolution_x, sc.render.resolution_y = 1600, 900
	sh = sc.display.shading
	sh.light, sh.color_type = "STUDIO", "SINGLE"
	sh.single_color = (0.6, 0.6, 0.6)
	sh.show_cavity, sh.cavity_type = True, "BOTH"


def cycles():
	"""Cette méthode permet de régler Cycles comme render_materials.py (HDRI interior désaturé, lumière principale)."""
	sc = bpy.context.scene
	sc.render.engine = "CYCLES"
	sc.cycles.device, sc.cycles.samples, sc.cycles.use_denoising = "CPU", SAMPLES, True
	sc.view_settings.view_transform = "Standard"
	world = bpy.data.worlds.new("W")
	sc.world = world
	world.use_nodes = True
	nt = world.node_tree
	bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
	env = nt.nodes.new("ShaderNodeTexEnvironment")
	env.image = bpy.data.images.load(os.path.join(bpy.utils.system_resource("DATAFILES"), "studiolights", "world", "interior.exr"))
	mapping, coord = nt.nodes.new("ShaderNodeMapping"), nt.nodes.new("ShaderNodeTexCoord")
	hsv = nt.nodes.new("ShaderNodeHueSaturation")
	hsv.inputs["Saturation"].default_value = 0.0
	nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
	nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
	nt.links.new(env.outputs["Color"], hsv.inputs["Color"])
	nt.links.new(hsv.outputs["Color"], bg.inputs["Color"])
	mapping.inputs["Rotation"].default_value = (0, 0, math.radians(40))
	key = bpy.data.objects.new("Key", bpy.data.lights.new("Key", "AREA"))
	key.data.energy, key.data.size = 400, 6
	key.location = (-8, 2, 8)
	key.rotation_euler = (Vector((0, 0, -2)) - key.location).to_track_quat("-Z", "Y").to_euler()
	sc.collection.objects.link(key)


def main():
	"""Cette méthode permet d'importer et caler le modèle CGTrader sur le R12, d'en donner les mesures et de rendre la planche."""
	for o in list(bpy.data.objects):
		bpy.data.objects.remove(o, do_unlink=True)
	cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
	bpy.context.scene.collection.objects.link(cam)
	bpy.context.scene.camera = cam
	r12, ring_c, ring_r = build_r12()
	cg = import_cg()
	lo, hi = world_bbox([cg])
	print(f"[CG] brut (cm) : {(hi - lo).x * 100:.2f} x {(hi - lo).y * 100:.2f} x {(hi - lo).z * 100:.2f} (épaisseur x longueur x hauteur)")
	rlo, rhi = world_bbox(r12)
	k = (rhi.y - rlo.y) / (hi.y - lo.y)
	cg.data.transform(Matrix.Scale(k, 4))
	hole, hole_r = silhouette_hole(cg, cam)
	lo, hi = world_bbox([cg])
	cg.data.transform(Matrix.Translation(Vector((-(lo.x + hi.x) / 2, ring_c[0] - hole.x, ring_c[1] - hole.y))))
	cga = cg  # variante A : échelle + anneau calé, sans rotation
	cg = cga.copy()  # variante B : A inclinée autour de l'anneau pour superposer le manche du R12
	cg.data = cga.data.copy()
	cg.name = "Karambit_CG_B"
	bpy.context.scene.collection.objects.link(cg)
	length = rhi.y - rlo.y
	co0 = np.empty(len(cga.data.vertices) * 3)
	cga.data.vertices.foreach_get("co", co0)
	ref = profile_mask(r12, cam)
	m = profile_mask([cga], cam)
	iou_a = (m & ref).sum() / max((m | ref).sum(), 1)
	tilt, iou_b = fit_tilt(cg, r12, ring_c, length, cam)
	apply_tilt(cg, co0, tilt, ring_c, length)
	lo_a, hi_a = world_bbox([cga])
	lo, hi = world_bbox([cg])
	ext = (hi.x - lo.x) / (hi_a.x - lo_a.x)  # échelle de B par rapport à A (la rotation autour de X ne change pas l'épaisseur)
	me = cg.data
	me.calc_loop_triangles()
	inch = 2.54
	print(f"[CG A] échelle : {k * 0.0254:.4f} (taille réelle -> {k * 0.0254 * 100:.1f} %), IoU du manche avec le R12 {iou_a:.3f}")
	print(f"[CG B] inclinaison {tilt:+.0f} deg autour de X (centre : anneau), échelle {k * 0.0254 * ext:.4f} ({k * 0.0254 * ext * 100:.1f} %), IoU du manche {iou_b:.3f}")
	print(f"[CG] triangles {len(me.loop_triangles)}  sommets {len(me.vertices)}  UV {[u.name for u in me.uv_layers]}")
	for tag, (a, b) in (("CG A", (lo_a, hi_a)), ("CG B", (lo, hi)), ("R12", (rlo, rhi))):
		d = b - a
		print(f"[{tag}] boîte (po) Y {a.y:.3f}..{b.y:.3f}  Z {a.z:.3f}..{b.z:.3f}  X {a.x:.3f}..{b.x:.3f}")
		print(f"[{tag}] taille (cm) longueur {d.y * inch:.2f}  hauteur {d.z * inch:.2f}  épaisseur {d.x * inch:.2f}")
	print(f"[CG] trou de l'anneau : diamètre A {2 * hole_r * inch:.2f} cm, B {2 * hole_r * ext * inch:.2f} cm (brut {2 * hole_r / k * 100:.2f} cm ; R12 {2 * ring_r * inch:.2f} cm), centre calé sur {ring_c}")
	pairs = (("CG", [cg]), ("R12", r12))
	workbench()
	for name, d, c, s in VIEWS:
		for tag, obs in pairs:
			only(obs)
			shoot(cam, os.path.join(OUT, f"wb_{name}_{tag}.png"), d, c, s)
	only([cga])
	shoot(cam, os.path.join(OUT, "wb_profil_gauche_CG_A.png"), (-1, 0, 0), (0, 0, 0), 8.4)
	sh = bpy.context.scene.display.shading  # superposition de profil : R12 en rouge, CG en bleu, semi-transparents
	sh.color_type, sh.show_xray, sh.xray_alpha = "OBJECT", True, 0.5
	for o in (cg, cga):
		o.color = (0.25, 0.55, 1.0, 1.0)
	for o in r12:
		o.color = (1.0, 0.35, 0.2, 1.0)
	for tag, ob in (("A", cga), ("B", cg)):
		only([ob] + r12)
		shoot(cam, os.path.join(OUT, f"wb_superposition_{tag}.png"), (-1, 0, 0), (0, 0, 0), 8.4)
	sh.color_type, sh.show_xray = "SINGLE", False
	dec = cg.copy()
	dec.data = cg.data.copy()
	dec.name = "Karambit_CG_dec"
	bpy.context.scene.collection.objects.link(dec)
	mod = dec.modifiers.new("Dec", "DECIMATE")
	mod.ratio = 18000 / len(me.loop_triangles)
	bpy.context.view_layer.update()
	dg = bpy.context.evaluated_depsgraph_get()
	em = dec.evaluated_get(dg).to_mesh()
	em.calc_loop_triangles()
	print(f"[CG] essai Decimate (non appliqué) : ratio {mod.ratio:.3f} -> {len(em.loop_triangles)} triangles")
	dec.evaluated_get(dg).to_mesh_clear()
	only([dec])
	shoot(cam, os.path.join(OUT, "wb_profil_gauche_decimate.png"), (-1, 0, 0), (0, 0, 0), 8.4)
	shoot(cam, os.path.join(OUT, "wb_manche_decimate.png"), (-1.0, 0.25, 0.35), (0, -0.9, 0.8), 0, lens=260)
	only([cg])
	shoot(cam, os.path.join(OUT, "wb_manche_CG.png"), (-1.0, 0.25, 0.35), (0, -0.9, 0.8), 0, lens=260)
	hook_textures(cg)
	cycles()
	for name, d, c, s in VIEWS:
		for tag, obs in pairs:
			only(obs)
			shoot(cam, os.path.join(OUT, f"mat_{name}_{tag}.png"), d, c, s)
	only([cg])
	shoot(cam, os.path.join(OUT, "mat_manche_CG.png"), (-1.0, 0.25, 0.35), (0, -0.9, 0.8), 0, lens=260)


TILT_B = -14.0  # inclinaison retenue à la relecture de C1 (variante B), trouvée par fit_tilt


def place_b(cam):
	"""Cette méthode permet de construire le R12 et de poser le modèle CGTrader en variante B (échelle, anneau calé,
	inclinaison TILT_B, longueur du R12) sans planche ; renvoie (objet CGTrader, objets du R12)."""
	for o in list(bpy.data.objects):
		if o is not cam:
			bpy.data.objects.remove(o, do_unlink=True)
	r12, ring_c, _ = build_r12()
	cg = import_cg()
	lo, hi = world_bbox([cg])
	rlo, rhi = world_bbox(r12)
	cg.data.transform(Matrix.Scale((rhi.y - rlo.y) / (hi.y - lo.y), 4))
	hole, _ = silhouette_hole(cg, cam)
	lo, hi = world_bbox([cg])
	cg.data.transform(Matrix.Translation(Vector((-(lo.x + hi.x) / 2, ring_c[0] - hole.x, ring_c[1] - hole.y))))
	co0 = np.empty(len(cg.data.vertices) * 3)
	cg.data.vertices.foreach_get("co", co0)
	apply_tilt(cg, co0, TILT_B, ring_c, rhi.y - rlo.y)
	return cg, r12


if __name__ == "__main__":
	main()
