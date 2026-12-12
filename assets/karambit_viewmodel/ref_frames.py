# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "scipy", "pillow", "imageio-ffmpeg"]
# ///
"""Images de la référence pour une piste, image par image (#695, A1c) : extraction à 30 i/s, masque de la main et du
couteau par différence avec une image de fond prise quand la main est hors champ, planche de relevé.

Usage : uv run assets/karambit_viewmodel/ref_frames.py <video> <dossier> <debut> <nb_images> <instant_fond>
  écrit <dossier>/ref_XXXX.png (1280×720), mask_XXXX.png (main, manche, couteau ; blanc), plate.png (fond) et
  board.jpg (images avec contour du masque et grille au 1/20, pour relever pointe, anneau, pied de lame, manche).
"""

import io
import os
import subprocess
import sys

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

W, H = 1280, 720
FF = imageio_ffmpeg.get_ffmpeg_exe()
THRESHOLD = 38  # écart de couleur (somme des trois canaux, 0..765) au-delà duquel un pixel n'est plus le fond


def frame_at(video, t):
	"""Cette méthode permet d'extraire l'image de la vidéo à l'instant t, en 1280×720."""
	cmd = [FF, "-v", "error", "-ss", f"{t:.4f}", "-i", video, "-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "-"]
	return Image.open(io.BytesIO(subprocess.run(cmd, capture_output=True, check=True).stdout)).convert("RGB").resize((W, H))


def mask_of(img, plate):
	"""Cette méthode permet d'isoler ce qui n'est pas le fond (main, manche, couteau) : écart à l'image de fond, puis
	ouverture et fermeture morphologiques et suppression des petites taches."""
	d = np.abs(np.asarray(img, dtype=int) - np.asarray(plate, dtype=int)).sum(axis=2)
	m = d > THRESHOLD
	m = ndimage.binary_opening(m, iterations=1)
	m = ndimage.binary_closing(m, iterations=2)
	lab, n = ndimage.label(m)
	if n:
		sizes = ndimage.sum(m, lab, range(1, n + 1))
		keep = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 400])
		m = keep
	return m


def main():
	"""Cette méthode permet d'extraire les images d'une piste, leurs masques et la planche de relevé."""
	video, out, start, count, plate_t = sys.argv[1], sys.argv[2], float(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5])
	os.makedirs(out, exist_ok=True)
	plate = frame_at(video, plate_t)
	plate.save(os.path.join(out, "plate.png"))
	font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 22)
	tiles = []
	for i in range(count):
		img = frame_at(video, start + i / 30)
		img.save(os.path.join(out, f"ref_{i:04d}.png"))
		m = mask_of(img, plate)
		Image.fromarray((m * 255).astype(np.uint8)).save(os.path.join(out, f"mask_{i:04d}.png"))
		tile = img.copy()
		edge = m ^ ndimage.binary_erosion(m, iterations=2)
		arr = np.asarray(tile).copy()
		arr[edge] = [255, 0, 255]
		tile = Image.fromarray(arr)
		d = ImageDraw.Draw(tile)
		for k in range(1, 20):
			col = (255, 255, 0) if k % 2 == 0 else (120, 120, 120)
			d.line([(k * W / 20, 0), (k * W / 20, H)], fill=col, width=1)
			d.line([(0, k * H / 20), (W, k * H / 20)], fill=col, width=1)
			if k % 2 == 0:
				d.text((k * W / 20 + 2, 2), f".{k // 2}", fill=(255, 255, 0), font=font)
				d.text((2, k * H / 20 + 2), f".{k // 2}", fill=(255, 255, 0), font=font)
		d.rectangle([W - 190, H - 34, W, H], fill=(0, 0, 0))
		d.text((W - 185, H - 30), f"{i}  {start + i / 30:.3f}", fill=(255, 120, 120), font=font)
		tiles.append(tile)
	cols = 3
	rows = (len(tiles) + cols - 1) // cols
	tw, th = W // 2, H // 2
	board = Image.new("RGB", (tw * cols, th * rows))
	for i, t in enumerate(tiles):
		board.paste(t.resize((tw, th)), ((i % cols) * tw, (i // cols) * th))
	board.save(os.path.join(out, "board.jpg"), quality=85)
	print("ok", count)


if __name__ == "__main__":
	main()
