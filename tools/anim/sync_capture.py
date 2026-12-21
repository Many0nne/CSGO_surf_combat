# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Capture de secours sans HTTP, quand le port 34990 est tenu par une autre tâche (#714).

Studio tient chaque pose ~0,45 s et affiche un repère (cadre CoreGui) dont la couleur code l'index de l'image :
R = 20 + 3 * (i % 72), G = 0, B = 60 + 6 * (i // 72). Ce script capture la fenêtre en continu et enregistre
l'image i quand le même index est lu deux fois de suite.

Usage : uv run tools/anim/sync_capture.py <dossier> <nombre_images> [x,y]   (x,y : pixel du repère dans la fenêtre,
à mesurer sur une capture ; défaut 1574,890 = cadre bas droit du viewport, fenêtre 1938 x 1038 ; délai maximal 60 s + 0,7 s par image). Les fonctions find_window/grab viennent de capture_server.py (copiées ici pour ne pas
démarrer son serveur à l'import).
"""

import ctypes
import ctypes.wintypes as W
import os
import sys
import time

from PIL import Image

u32, g32 = ctypes.windll.user32, ctypes.windll.gdi32
u32.SetProcessDPIAware()
SECONDS_PER_POSE = 0.7  # 0,45 s de pose tenue + marge de capture


# Cette fonction permet de trouver la plus grande fenêtre visible de Studio, lorsqu'on veut la capturer.
def find_window():
	found = []

	def on_window(handle, _):
		size = u32.GetWindowTextLengthW(handle)
		title = ctypes.create_unicode_buffer(size + 1)
		u32.GetWindowTextW(handle, title, size + 1)
		if u32.IsWindowVisible(handle) and "Roblox Studio" in title.value:
			rect = W.RECT()
			u32.GetWindowRect(handle, ctypes.byref(rect))
			found.append(((rect.right - rect.left) * (rect.bottom - rect.top), handle))
		return True

	u32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, W.HWND, W.LPARAM)(on_window), 0)
	return [h for _, h in sorted(found, reverse=True)]


# Cette fonction permet de copier le contenu de la fenêtre Studio dans une image, même partiellement couverte.
def grab(handle):
	rect = W.RECT()
	u32.GetWindowRect(handle, ctypes.byref(rect))
	width, height = rect.right - rect.left, rect.bottom - rect.top
	dc = u32.GetWindowDC(handle)
	mem = g32.CreateCompatibleDC(dc)
	bitmap = g32.CreateCompatibleBitmap(dc, width, height)
	g32.SelectObject(mem, bitmap)
	u32.PrintWindow(handle, mem, 2)

	class BitmapInfo(ctypes.Structure):
		_fields_ = [(n, t) for n, t in [("size", W.DWORD), ("width", W.LONG), ("height", W.LONG), ("planes", W.WORD),
			("bits", W.WORD), ("compression", W.DWORD), ("image_size", W.DWORD), ("x_ppm", W.LONG),
			("y_ppm", W.LONG), ("used", W.DWORD), ("important", W.DWORD)]]

	info = BitmapInfo(ctypes.sizeof(BitmapInfo), width, -height, 1, 32, 0, 0, 0, 0, 0, 0)
	buffer = ctypes.create_string_buffer(width * height * 4)
	g32.GetDIBits(mem, bitmap, 0, height, buffer, ctypes.byref(info), 0)
	g32.DeleteObject(bitmap)
	g32.DeleteDC(mem)
	u32.ReleaseDC(handle, dc)
	return Image.frombuffer("RGB", (width, height), buffer, "raw", "BGRX", 0, 1)


# Cette fonction permet de lire l'index d'image codé par la couleur d'un pixel, ou None si ce n'est pas un repère
# (G différent de 0, ou R/B hors du codage).
def decode(pixel):
	r, g, b = pixel
	if g != 0 or r < 20 or (r - 20) % 3 != 0 or b < 60 or (b - 60) % 6 != 0:
		return None
	return (r - 20) // 3 + 72 * ((b - 60) // 6)


if __name__ == "__main__":
	out, total = sys.argv[1], int(sys.argv[2])
	spot = tuple(int(v) for v in sys.argv[3].split(",")) if len(sys.argv) > 3 else (1574, 890)
	os.makedirs(out, exist_ok=True)
	saved, last, grabs = set(), None, 0
	seen = warned = False
	start = time.time()
	limit = 60 + SECONDS_PER_POSE * total
	while len(saved) < total and time.time() - start < limit:
		windows = find_window()
		if not windows:
			time.sleep(0.1)
			continue
		image = grab(windows[0])
		grabs += 1
		if image.width <= spot[0] or image.height <= spot[1]:
			time.sleep(0.1)
			continue
		index = decode(image.getpixel(spot))
		if index is not None:
			seen = True
		elif not seen and not warned and time.time() - start > 15:
			warned = True
			print("aucun repère lu après 15 s : vérifier x,y sur une capture (ou repère masqué par la notification Rojo)")
		if index is not None and index == last and index not in saved and index < total:
			image.save(os.path.join(out, f"{index:04d}.png"))
			saved.add(index)
		last = index
	manquantes = sorted(set(range(total)) - saved)
	print(f"{len(saved)}/{total} images, manquantes {manquantes}, {grabs} captures de fenêtre en {time.time() - start:.1f} s")
	sys.exit(0 if len(saved) == total else 1)
