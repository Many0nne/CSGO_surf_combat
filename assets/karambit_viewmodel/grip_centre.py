# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg", "matplotlib"]
# ///
"""Prise « E centrée » du Karambit (#695, reprise R2) : avancée du repos E (avant-bras avancé de 0,30 stud vers
l'horizon), et centre du manche ramené sur l'axe de l'avant-bras (manche qui traverse le bras par son milieu, comme tenu
dans un poing). Le couteau garde sa place, l'avant-bras se recale par une translation dans son plan de section.

  uv run assets/karambit_viewmodel/grip_centre.py poses <tenue_A_ref.json> <sortie frames.json> <sortie mesures.json>
  uv run assets/karambit_viewmodel/grip_centre.py section <knife_tris.npz> <frames.json> <sortie.jpg> <pose:titre> ...
  (RIG et KNIFE_POINTS en variables d'environnement, comme export_anims.py)
"""

import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
	"""Cette méthode permet de charger un module voisin sans paquet Python."""
	spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


gv = _load("grip_variants")
ea, af, pf, bp = gv.ea, gv.af, gv.pf, gv.bp


# Centre du manche visé dans la section (fractions de la demi-section, X puis Z de l'avant-bras). Le manche traverse le
# bras presque selon X, anneau côté +X : centré à -0,15 sur X (bord de la tolérance), l'anneau dépasse de 0,38 stud au
# lieu de 0,44 (seuil 0,40) ; la garde reste à 0,21 stud du bras.
CENTRE = (-0.15, 0.0)


def centred(knife, lower, target=CENTRE):
	"""Cette méthode permet de recaler l'avant-bras pour que le centre du manche soit au point visé de sa section :
	translation dans le plan de la section (axes X et Z de l'avant-bras), sans changer la distance au bout ni
	l'orientation."""
	c = (np.linalg.inv(lower) @ np.r_[knife[:3, 3], 1.0])[:3]
	dx, dz = c[0] - target[0] * af.HALF[0], c[2] - target[1] * af.HALF[2]
	out = lower.copy()
	out[:3, 3] = lower[:3, 3] + lower[:3, 0] * dx + lower[:3, 2] * dz
	return out


def grip_ec(rig):
	"""Cette méthode permet de donner la prise E centrée (couteau = avant-bras · prise) et l'avant-bras du repos."""
	ge, lo_e = gv.grip_e(rig)
	k0, _ = gv.rest(rig)
	lo = centred(k0, lo_e)
	return np.linalg.inv(lo) @ k0, lo


def cut_in_frame(lower):
	"""Cette méthode permet de mesurer de combien la coupe du bras (bout opposé) entre dans le cadre 16:9."""
	return max(af.inside_frame(p, 16 / 9) for p in af.far_points(lower))


def clear_cut(knife, lower, step=2.5, limit=60.0):
	"""Cette méthode permet de trouver la plus petite rotation de l'avant-bras autour de l'axe du manche (le centre du
	manche reste au même point de la section) qui sort la coupe du bras du cadre 16:9 ; 0 si elle n'y est pas."""
	if cut_in_frame(lower) <= 0:
		return 0.0
	for a in np.arange(step, limit + 1e-9, step):
		for s in (-1, 1):
			if cut_in_frame(gv.arm_about_handle(knife, lower, s * a)) <= 0:
				return float(s * a)
	raise ValueError("coupe du bras dans le cadre quelle que soit la rotation autour du manche")


def measure(g, knife, lower):
	"""Cette méthode permet de mesurer une prise : manche dans la section, au bout, anneau, lame, coupe du bras dans le
	cadre, axe du manche dans le bras, et l'aspect du bras à l'écran."""
	m = g.measure(knife, lower)
	m.update(gv.in_arm(g, knife, lower))
	m["bras_largeur_ecran"], m["bras_angle_rayon_deg"] = gv.arm_look(lower)
	m["manche_ecran_deg"] = round(gv.arm_dir(lower), 1)
	return m


def poses(a_json, frames_out, measures_out):
	"""Cette méthode permet d'écrire les poses fixes de R2 : repos publié, E, E centrée ; tenue A (R1b, prise E) et tenue
	A avec la prise E centrée ; avec leurs mesures et la prise E centrée en clair."""
	rig = ea.KnifeRig(os.path.join(HERE, "rig_knife.json"))
	g = gv.Grip(os.environ["KNIFE_POINTS"])
	k0, lo0 = gv.rest(rig)
	ge, lo_e = gv.grip_e(rig)
	gc, lo_c = grip_ec(rig)
	k_a = bp.cf_matrix(json.load(open(a_json, encoding="utf-8"))["cf"])
	out = {
		"repos_publie": (k0, lo0),
		"repos_E": (k0, lo_e),
		"repos_Ec": (k0, lo_c),
		"tenue_A_E": (k_a, k_a @ np.linalg.inv(ge)),
		"tenue_A_Ec": (k_a, k_a @ np.linalg.inv(gc)),
	}
	rot = clear_cut(k_a, out["tenue_A_Ec"][1])
	out["tenue_A_Ec_rot"] = (k_a, gv.arm_about_handle(k_a, out["tenue_A_Ec"][1], rot))
	frames, meas = {}, {}
	for name, (k, lo) in out.items():
		placed = rig.placed(k, lo)
		frames[name] = {p: bp.cf_list(placed[p]) for p in ("Handle", "RightLowerArm", "RightUpperArm", "RightHand")}
		meas[name] = measure(g, k, lo)
	meas["tenue_A_Ec_rot"]["rotation_autour_du_manche_deg"] = rot
	meas["_prise_Ec"] = {
		"decalage_avant_bras_depuis_E_repere_camera_stud": [round(float(v), 4) for v in lo_c[:3, 3] - lo_e[:3, 3]],
		"decalage_avant_bras_depuis_publie_repere_camera_stud": [round(float(v), 4) for v in lo_c[:3, 3] - lo0[:3, 3]],
		"rotation": "aucune (translations pures)",
		"couteau_dans_repere_avant_bras": bp.cf_list(gc),
	}
	json.dump(frames, open(frames_out, "w", encoding="utf-8"))
	json.dump(meas, open(measures_out, "w", encoding="utf-8"), indent=1, default=float)
	for name, m in meas.items():
		print(name, json.dumps(m, default=float, ensure_ascii=False))


def section(tris_path, frames_json, out, specs):
	"""Cette méthode permet de dessiner la vue de contrôle : couteau projeté dans l'axe de l'avant-bras (vue depuis le
	coude vers le bout), section de l'avant-bras (carré de 0,85 aux coins arrondis), centre du manche et axe du manche."""
	tris = {k: v for k, v in np.load(tris_path).items()}
	frames = json.load(open(frames_json, encoding="utf-8"))
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
	small = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 18)
	S, scale = 620, 230  # vignette (px) et px par stud
	tiles = []
	colors = {"Handle": (90, 90, 100), "Frame": (60, 60, 70), "Blade": (30, 30, 36)}
	for spec in specs:
		name, title = spec.split(":", 1)
		f = frames[name]
		k, lo = bp.cf_matrix(f["Handle"]), bp.cf_matrix(f["RightLowerArm"])
		inv = np.linalg.inv(lo)
		im = Image.new("RGB", (S, S), (235, 235, 238))
		dr = ImageDraw.Draw(im)

		def to_px(p_local):
			"""Cette méthode permet de placer un point du repère de l'avant-bras (X, Z) sur la vignette."""
			return (S / 2 + p_local[0] * scale, S / 2 - p_local[2] * scale)

		half, rnd = 0.425, 0.08
		x0, y0 = to_px([-half, 0, half])
		x1, y1 = to_px([half, 0, -half])
		dr.rounded_rectangle((x0, y0, x1, y1), radius=rnd * scale, fill=(204, 142, 105), outline=(120, 80, 60), width=3)
		# parties du couteau dans la tranche du bras (de son bout jusqu'à 0,9 stud), les autres en clair
		for part in ("Handle", "Frame", "Blade"):
			t = tris[part]
			pts = (inv @ np.c_[(k[:3, :3] @ t.reshape(-1, 3).T).T + k[:3, 3], np.ones(t.shape[0] * 3)].T).T[:, :3].reshape(-1, 3, 3)
			near = pts[:, :, 1].mean(axis=1) < -af.HALF[1] + 0.9
			for tri, n in zip(pts, near):
				col = colors[part] if n else tuple(min(255, c + 110) for c in colors[part])
				dr.polygon([to_px(p) for p in tri], fill=col)
		c = (inv @ np.r_[k[:3, 3], 1.0])[:3]
		ax = inv[:3, :3] @ k[:3, 2]
		a, b = to_px(c - ax * 0.9), to_px(c + ax * 0.9)
		dr.line((a, b), fill=(0, 140, 255), width=3)
		cx, cy = to_px(c)
		dr.ellipse((cx - 8, cy - 8, cx + 8, cy + 8), outline=(0, 140, 255), width=4)
		mx, my = S / 2, S / 2
		dr.line((mx - 12, my, mx + 12, my), fill=(200, 0, 0), width=3)
		dr.line((mx, my - 12, mx, my + 12), fill=(200, 0, 0), width=3)
		dr.rectangle((0, 0, S, 34), fill=(30, 30, 30))
		dr.text((8, 5), title, fill="white", font=font)
		dr.text((8, S - 54), f"centre du manche (bleu) : X {c[0] / half:+.2f}, Z {c[2] / half:+.2f} de la demi-section", fill=(20, 20, 20), font=small)
		dr.text((8, S - 30), f"à {c[1] + af.HALF[1]:.2f} stud du bout du bras ; croix rouge = axe du bras", fill=(20, 20, 20), font=small)
		tiles.append(im)
	sheet = Image.new("RGB", (len(tiles) * (S + 8), S), (20, 20, 20))
	for i, t in enumerate(tiles):
		sheet.paste(t, (i * (S + 8), 0))
	sheet.save(out, quality=90)
	print(out, sheet.size)


if __name__ == "__main__":
	if sys.argv[1] == "poses":
		poses(sys.argv[2], sys.argv[3], sys.argv[4])
	elif sys.argv[1] == "section":
		section(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
