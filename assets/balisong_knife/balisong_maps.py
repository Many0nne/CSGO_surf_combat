# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy", "scipy"]
# ///
"""Cartes du balisong (#725) prêtes à envoyer : marquages effacés, 1024², 8 bits, convention de SurfaceAppearance.

Usage : uv run assets/balisong_knife/balisong_maps.py <nox_balisong.glb> <dossier_sortie> [--brut] [--gros-plans <dossier>]

Deux matériaux dans le GLB, deux jeux de cartes (une SurfaceAppearance par jeu) :
- `03___Default` (acier : lame et goupilles) -> Balisong_Blade_{Color,Metal,Rough,Normal}.png ;
- `07___Default` (manches, clip, loquet) -> Balisong_Handle_{Color,Metal,Rough,Normal}.png.
Pas d'atlas commun : chaque matériau remplit déjà son image 2048 ; les deux dans une 1024 diviseraient par deux la
résolution de chacun (lame comprise, qui se voit en gros plan en 1P), pour économiser 4 images à publier.
Images lues dans le GLB (rôle donné par le matériau glTF, pas par le nom) :
- baseColor (JPEG, sRGB) -> Color ; metallicRoughness (G = rugosité, B = métal ; R = occlusion, non reprise) -> Rough,
  Metal ; normal (convention OpenGL, celle de Roblox) -> Normal. Facteurs du matériau : non déclarés (1).

Marquages (MARKS, lame seulement ; les manches et le clip n'en ont pas) : la gravure est dans la couleur, la rugosité et
surtout le métal (lettres en acier nu sur le revêtement noir), pas dans la normal map. Chaque zone est recouverte, sur
les trois images à la fois, par un morceau de revêtement pris ailleurs sur la même face (décalage dx, dy en pixels 2048),
fondu au bord, niveau moyen recalé sur le pourtour (méthode de l'OTF, #722). Les zones sont traitées dans l'ordre :
« НОКС » reprend la face opposée au même endroit, une fois « СТАЛЬ 440 » effacé.
--brut : sans effacement (rendus « avant »). --gros-plans : recadrages 2048 avant / après de chaque zone.
"""

import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

SIZE = 1024
SETS = {"03___Default": "Balisong_Blade", "07___Default": "Balisong_Handle"}

# Zones en pixels de l'image 2048 du matériau `03___Default` (x vers la droite, y vers le bas), relevées sur la carte de
# métal (lettres claires sur fond noir). Face A de la lame (UV miroir) : « СТАЛЬ 440 » sur le talon (x 134..240,
# y 260..281), signature « A.Biryukov design » sur le plat (x 155..203, y 429..610). Face B : chauve-souris + « НОКС »
# sur le talon (x 466..557, y 225..275), « БАЛИСОНГ » sur le plat (x 499..520, y 437..624).
# Le cercle concentrique vu près du talon n'est pas un logo : c'est la tête de la goupille d'arrêt (géométrie).
MARKS = [
	{"nom": "stal_440", "formes": [("rect", 128, 255, 246, 286)], "fondu": 6, "source": (0, -30), "lissage": 20},
	{"nom": "noks_logo", "formes": [("rect", 460, 219, 563, 280)], "fondu": 6, "source": (-335, 0), "lissage": 25},
	{"nom": "signature", "formes": [("rect", 149, 423, 209, 616)], "fondu": 8, "source": (0, 260), "lissage": 25},
	{"nom": "balisong", "formes": [("rect", 493, 431, 526, 630)], "fondu": 6, "source": (0, 260), "lissage": 20},
]
CROP_MARGIN = 30


def read_glb(path):
	"""Cette méthode permet de lire le JSON et le bloc binaire d'un GLB."""
	data = Path(path).read_bytes()
	n = struct.unpack("<I", data[12:16])[0]
	gltf = json.loads(data[20 : 20 + n])
	off = 20 + n
	bin_len = struct.unpack("<I", data[off : off + 4])[0]
	return gltf, data[off + 8 : off + 8 + bin_len]


def image_for(gltf, blob, tex_ref):
	"""Cette méthode permet de décoder l'image désignée par une référence de texture du matériau glTF, en flottants 0..1."""
	img = gltf["images"][gltf["textures"][tex_ref["index"]]["source"]]
	view = gltf["bufferViews"][img["bufferView"]]
	start = view.get("byteOffset", 0)
	im = Image.open(io.BytesIO(blob[start : start + view["byteLength"]])).convert("RGB")
	return np.asarray(im, dtype=np.float32) / 255.0


def mark_mask(shape, mark):
	"""Cette méthode permet de calculer le masque fondu (0..1) d'une zone de marquage sur une image de taille shape."""
	h, w = shape
	yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
	dist = np.full((h, w), np.inf, dtype=np.float32)  # distance signée au bord de l'union des formes (< 0 dedans)
	for f in mark["formes"]:
		_, x0, y0, x1, y1 = f
		dist = np.minimum(dist, np.maximum.reduce([x0 - xx, xx - x1, y0 - yy, yy - y1]))
	return np.clip(0.5 - dist / mark["fondu"], 0.0, 1.0)


def mark_box(mark, margin=CROP_MARGIN):
	"""Cette méthode permet de lire la boîte (x0, y0, x1, y1) d'une zone, fondu et marge compris."""
	xs = [v for f in mark["formes"] for v in (f[1], f[3])]
	ys = [v for f in mark["formes"] for v in (f[2], f[4])]
	m = mark["fondu"] + margin
	return int(min(xs) - m), int(min(ys) - m), int(max(xs) + m), int(max(ys) + m)


def level_offset(dst, src, a, sigma):
	"""Cette méthode permet de calculer la correction lisse (dst - src) à ajouter au morceau recopié lorsque sa teinte ou
	sa rugosité moyenne diffère de celle de la zone : écart relevé sur une couronne autour de la zone, étendu vers
	l'intérieur par convolution normalisée (seul le grain du morceau reste, le niveau est celui du voisinage)."""
	outside = a[..., 0] == 0
	ring = (outside & (gaussian_filter(a[..., 0], 4) > 1e-3)).astype(np.float32)
	ring_w = gaussian_filter(ring, 6) * outside
	diff = gaussian_filter(dst - src, (3, 3, 0))
	num = gaussian_filter(diff * ring_w[..., None], (sigma, sigma, 0))
	den = gaussian_filter(ring_w, sigma)[..., None]
	return num / np.maximum(den, 1e-6)


def shift(f, ox, oy):
	"""Cette méthode permet de décaler une forme de zone de (ox, oy) pixels."""
	return (f[0], f[1] + ox, f[2] + oy, f[3] + ox, f[4] + oy)


def erase(maps):
	"""Cette méthode permet de recouvrir chaque zone de MARKS par le morceau de revêtement désigné, sur toutes les images à
	la fois, niveau moyen recalé sur le pourtour de la zone."""
	for mark in MARKS:
		x0, y0, x1, y1 = mark_box(mark)
		dx, dy = mark["source"]
		a = mark_mask((y1 - y0, x1 - x0), {**mark, "formes": [shift(f, -x0, -y0) for f in mark["formes"]]})[..., None]
		for key, img in maps.items():
			src = img[y0 + dy : y1 + dy, x0 + dx : x1 + dx].copy()
			dst = img[y0:y1, x0:x1]
			src = src + level_offset(dst, src, a, mark["lissage"])
			img[y0:y1, x0:x1] = dst * (1 - a) + src * a
			if key == "normal":
				n = img[y0:y1, x0:x1] * 2 - 1
				n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6)
				img[y0:y1, x0:x1] = n * 0.5 + 0.5


def shrink(a):
	"""Cette méthode permet de réduire un tableau flottant à SIZE² par moyenne de blocs."""
	k = a.shape[0] // SIZE
	return a.reshape(SIZE, k, SIZE, k, a.shape[2]).mean(axis=(1, 3))


def save(a, path, mode):
	"""Cette méthode permet d'écrire un tableau flottant 0..1 en PNG 8 bits (L ou RGB)."""
	b = np.clip(np.round(a * 255), 0, 255).astype(np.uint8)
	Image.fromarray(b[..., 0] if mode == "L" else b, mode).save(path)
	print(path, mode, b.shape, "min", int(b.min()), "max", int(b.max()), "moyenne", round(float(b.mean()), 1))


def save_crops(maps, out, tag):
	"""Cette méthode permet d'écrire le recadrage 2048 de chaque zone de marquage pour chaque image (gros plans)."""
	out.mkdir(parents=True, exist_ok=True)
	for mark in MARKS:
		x0, y0, x1, y1 = mark_box(mark)
		for key, img in maps.items():
			crop = np.clip(np.round(img[y0:y1, x0:x1] * 255), 0, 255).astype(np.uint8)
			Image.fromarray(crop, "RGB").save(out / f"{mark['nom']}_{key}_{tag}.png")


def main():
	"""Cette méthode permet de lire les cartes des deux matériaux, d'effacer les marquages de la lame (sauf --brut) et
	d'écrire les huit cartes."""
	args = sys.argv[1:]
	glb, out = Path(args[0]), Path(args[1])
	brut = "--brut" in args
	crops = Path(args[args.index("--gros-plans") + 1]) if "--gros-plans" in args else None
	out.mkdir(parents=True, exist_ok=True)
	gltf, blob = read_glb(glb)
	for mat in gltf["materials"]:
		prefix = SETS[mat["name"]]
		pbr = mat["pbrMetallicRoughness"]
		for key in ("metallicFactor", "roughnessFactor", "baseColorFactor"):
			if key in pbr:
				print("attention : facteur", key, pbr[key], "non appliqué")
		maps = {
			"color": image_for(gltf, blob, pbr["baseColorTexture"]),
			"orm": image_for(gltf, blob, pbr["metallicRoughnessTexture"]),
			"normal": image_for(gltf, blob, mat["normalTexture"]),
		}
		if prefix == "Balisong_Blade":
			if crops:
				save_crops(maps, crops, "avant")
			if not brut:
				erase(maps)
				if crops:
					save_crops(maps, crops, "apres")
		save(shrink(maps["color"]), out / f"{prefix}_Color.png", "RGB")
		orm = shrink(maps["orm"])
		save(orm[..., 1:2], out / f"{prefix}_Rough.png", "L")
		save(orm[..., 2:3], out / f"{prefix}_Metal.png", "L")
		n = shrink(maps["normal"]) * 2 - 1
		n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6)
		save(n * 0.5 + 0.5, out / f"{prefix}_Normal.png", "RGB")


main()
