# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Compare la visionneuse à Studio, aux mêmes instants (captures et relevé de studio_check.luau).

  1. CFrames : pièces posées par l'Animator de Studio contre celles de la visionneuse, en studs, degrés, et pixels en
     1920 x 1080 (coins de chaque pièce visible, projetés au FOV du jeu ; coins à l'écran seulement).
  2. Images : silhouette arme + bras de la capture Studio contre celle de la visionneuse, même cadrage 16:9 ; distance
     entre les deux contours (px en 1920 x 1080).

Usage : uv run tools/anim/viewer/fidelity.py <dossier Studio (captures, studio.json)> <dossier visionneuse
        (capture.mjs shots --fond=#00ff00)> <x0,y0,x1,y1 du viewport Studio dans la capture> <planche.png> [Nom=Id ...]
  Nom=Id : nom de la piste dans Studio = id dans la visionneuse (Bal_Equip=Equip).
"""

import json
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

W, H = 1920, 1080
VISIBLE = ["SafeHandle", "Blade", "BiteHandle", "Latch", "RightUpperArm", "RightLowerArm"]


def matrix(c):
	return np.array(c[3:]).reshape(3, 3), np.array(c[:3])


# Cette fonction permet de projeter des points de l'espace caméra au FOV vertical de 90° (NaN derrière le plan proche).
def project(p):
	z = np.where(p[:, 2] < -0.1, -p[:, 2], np.nan)
	return np.stack([W / 2 + H / 2 * p[:, 0] / z, H / 2 - H / 2 * p[:, 1] / z], 1)


# Cette fonction permet d'isoler l'arme et le bras d'une capture Studio : écart à un fond lisse ajusté sur les bords.
def studio_mask(im):
	a = np.asarray(im, np.float64)
	h, w, _ = a.shape
	y, x = np.mgrid[0:h, 0:w]
	x, y = x / w * 2 - 1, y / h * 2 - 1
	basis = np.stack([x**i * y**j for i in range(5) for j in range(5 - i)], -1).reshape(h * w, -1)
	flat = a.reshape(-1, 3)
	# départ sans le bras (peau : bien plus de rouge que de bleu) ni l'arme (plus sombre que le fond), sinon le fond
	# ajusté passe entre les deux et une bande de dégradé est prise pour l'arme
	keep = (flat[:, 0] - flat[:, 2] < 25) & (flat.min(1) > 0.8 * np.median(flat.min(1)))
	for _ in range(8):
		index = np.flatnonzero(keep)[::23]
		coef = np.linalg.lstsq(basis[index], flat[index], rcond=None)[0]
		error = np.abs(flat - basis @ coef).max(1)
		keep = error < max(5, 2.5 * np.median(error[keep]))
	return clean((error > 9).reshape(h, w))


def viewer_mask(im):
	a = np.asarray(im, np.int32)
	return clean(~((a[..., 1] > 200) & (a[..., 0] < 60) & (a[..., 2] < 60)))


# Cette fonction permet d'enlever les points isolés et de boucher les trous d'un masque (vis, perçages, reflets).
def clean(mask):
	mask = ndimage.binary_opening(mask, iterations=1)
	labels, n = ndimage.label(mask)
	if n:
		sizes = ndimage.sum(mask, labels, range(1, n + 1))
		mask = np.isin(labels, 1 + np.flatnonzero(sizes > 150))
	return ndimage.binary_fill_holes(mask)


def contour(mask):
	edge = mask & ~ndimage.binary_erosion(mask)
	edge[:2], edge[-2:], edge[:, :2], edge[:, -2:] = False, False, False, False
	return edge


def main():
	studio_dir, viewer_dir, box, board = sys.argv[1:5]
	names = dict(a.split("=") for a in sys.argv[5:])
	x0, y0, x1, y1 = (int(v) for v in box.split(","))
	shots = json.load(open(os.path.join(studio_dir, "studio.json"), encoding="utf-8"))["shots"]
	frames = json.load(open(os.path.join(viewer_dir, "cframes.json"), encoding="utf-8"))
	sizes = json.load(open(os.path.join(viewer_dir, "sizes.json"), encoding="utf-8"))
	height = y1 - y0
	width = round(height * 16 / 9)
	left = round((x0 + x1 - width) / 2)
	k = H / height
	corners = np.array([[a, b, c] for a in (-0.5, 0.5) for b in (-0.5, 0.5) for c in (-0.5, 0.5)])
	tiles = []
	print("| Piste, instant | pièces : écart max | angle max | px max (coins) | contours : médiane | 95e centile | recouvrement |")
	print("|---|---|---|---|---|---|---|")
	for key in sorted(shots):
		name, t = re.match(r"(.+)_([\d.]+)$", key).groups()
		mine = f"{names.get(name, name)}_{float(t):.3f}"
		dist = angle = px = 0.0
		for part in VISIBLE:
			(ra, pa), (rb, pb) = matrix(shots[key]["parts"][part]), matrix(frames[mine][part])
			dist = max(dist, float(np.linalg.norm(pa - pb)))
			angle = max(angle, float(np.degrees(2 * np.arcsin(min(1, np.linalg.norm(ra - rb) / np.sqrt(8))))))
			box3 = corners * np.array(sizes[part])
			a, b = project(box3 @ ra.T + pa), project(box3 @ rb.T + pb)
			inside = (a[:, 0] >= 0) & (a[:, 0] <= W) & (a[:, 1] >= 0) & (a[:, 1] <= H)
			if inside.any():
				px = max(px, float(np.nanmax(np.linalg.norm(a - b, axis=1)[inside])))
		shot = Image.open(os.path.join(studio_dir, key + ".png")).convert("RGB").crop((left, y0, left + width, y1))
		view = Image.open(os.path.join(viewer_dir, mine + ".png")).convert("RGB").resize((width, height), Image.LANCZOS)
		a, b = studio_mask(shot), viewer_mask(view)
		ca, cb = contour(a), contour(b)
		d = np.concatenate([ndimage.distance_transform_edt(~cb)[ca], ndimage.distance_transform_edt(~ca)[cb]]) * k
		iou = (a & b).sum() / (a | b).sum()
		print(f"| {names.get(name, name)} {float(t):.4f} s | {dist:.4f} stud | {angle:.3f}° | {px:.2f} | {np.median(d):.1f} px | {np.percentile(d, 95):.1f} px | {iou * 100:.1f} % |")
		over = np.asarray(shot).copy()
		over[ca] = (255, 220, 0)
		over[cb] = (0, 230, 255)
		tile = Image.new("RGB", (width * 3, height))
		for i, im in enumerate((shot, view, Image.fromarray(over))):
			tile.paste(im, (i * width, 0))
		ImageDraw.Draw(tile).text((8, 6), f"{mine} : Studio | visionneuse | contours (jaune Studio, cyan visionneuse)", fill="white", font_size=26)
		tiles.append(tile.resize((width * 3 // 2, height // 2), Image.LANCZOS))
	sheet = Image.new("RGB", (tiles[0].width, sum(t.height + 4 for t in tiles)))
	y = 0
	for tile in tiles:
		sheet.paste(tile, (0, y))
		y += tile.height + 4
	sheet.save(board)


if __name__ == "__main__":
	sys.stdout.reconfigure(encoding="utf-8")
	main()
